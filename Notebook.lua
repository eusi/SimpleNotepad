local _, app = ...
local L = app.L
-- Undo is session-local; notes, deletion snapshots and options are persisted.
-- Player limits and pacing live here; the sharing wire format stays unchanged.
app.limits = {
    notes=50, titleBytes=128, noteBytes=32768, totalBytes=2097152,
    undoSteps=20, undoNoteBytes=1048576, undoTotalBytes=8388608,
    undoGroupGap=0.75, undoGroupMax=5,
    inbox=5, transfers=2, estimateLines=20, estimateBytes=2048,
    sendBytesPerSecond=1600, sendBurstBytes=1000, sendPacketsPerTick=2,
    packetOverhead=40, retryMin=0.25, retryMax=1,
}
local limits=app.limits
local journal, snapshots = {noteLimit = limits.notes}, {}
local historyClock=0
app.journal = journal

local function TrimHistory()
    local total=0
    for page,track in pairs(snapshots) do
        local bytes=0
        for _,body in ipairs(track.values) do bytes=bytes+#body end
        while #track.values>limits.undoSteps+1 or (bytes>limits.undoNoteBytes and #track.values>1) do
            -- Never discard the current state while retaining unrelated redo states.
            local index=track.cursor>1 and 1 or #track.values
            bytes=bytes-#table.remove(track.values,index)
            if index==1 then track.cursor=track.cursor-1 end
        end
        track.bytes=bytes
        if bytes>limits.undoNoteBytes then snapshots[page]=nil else total=total+bytes end
    end
    while total>limits.undoTotalBytes do
        local oldest,at
        for page,track in pairs(snapshots) do
            if not at or track.used<at then oldest,at=page,track.used end
        end
        local track=snapshots[oldest]
        local index=track.cursor>1 and 1 or #track.values
        local bytes=#table.remove(track.values,index)
        track.bytes=track.bytes-bytes; total=total-bytes
        if index==1 then track.cursor=track.cursor-1 end
        if #track.values==0 then snapshots[oldest]=nil end
    end
end

function journal:TextBytes()
    local bytes=0
    for _,page in ipairs(self.data.pages) do bytes=bytes+#(page.body or "") end
    return bytes
end

function journal:CheckBody(body,previous)
    local growth=#body-#(previous or "")
    if growth>0 and #body>limits.noteBytes then return false,"Text limit: %d KiB per note.",limits.noteBytes/1024 end
    if growth>0 and self:TextBytes()+growth>limits.totalBytes then return false,"Notebook limit: %d MiB of text.",limits.totalBytes/1048576 end
    return true
end

function journal:CheckTitle(name,previous)
    if #name>limits.titleBytes and #name>#(previous or "") then return false,"Title limit: %d bytes.",limits.titleBytes end
    return true
end

function journal:BreakUndoGroup()
    local track=self.data and snapshots[self:Current()]
    if track then track.group=nil end
end

local function Copy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local result = {}
    seen[value] = result
    for key, item in pairs(value) do result[key] = Copy(item, seen) end
    return result
end

function journal:LoadCharacter(account, character)
    if type(account.options) ~= "table" then account.options = {} end
    if type(account.sharedNotes) ~= "table" then account.sharedNotes = {} end
    if character.storageVersion == nil then
        -- Preserve the old shared notebook as a migration source for other alts.
        if character.pages == nil and type(account.pages) == "table" then
            character.pages = Copy(account.pages)
            character.selected = account.selected
            character.tabOrder = Copy(account.tabOrder)
        end
    end
    character.storageVersion = 2
    if type(character.pages) ~= "table" or #character.pages == 0 then
        character.pages = {{name = L["Notes"], body = "", open = true}}
    end
    local pages, references, mapping, present = {}, {}, {}, {}
    local function Attach(reference)
        local shared = account.sharedNotes[reference.sharedId]
        local page = setmetatable({}, {
            __index = function(_, key)
                if key == "name" or key == "body" or key=="readOnly" then return shared[key] end
                return reference[key]
            end,
            __newindex = function(_, key, value)
                if key == "name" or key == "body" or key=="readOnly" then shared[key] = value
                else reference[key] = value end
            end,
        })
        references[page] = reference
        return page
    end
    self.attachShared = Attach
    for index, stored in ipairs(character.pages) do
        if not stored.sharedId or type(account.sharedNotes[stored.sharedId]) == "table" then
            pages[#pages + 1] = stored.sharedId and Attach(stored) or stored
            mapping[index] = #pages
            if stored.sharedId then present[stored.sharedId] = true end
        end
    end
    local order = {}
    for _, index in ipairs(type(character.tabOrder) == "table" and character.tabOrder or {}) do
        if mapping[index] then order[#order + 1] = mapping[index] end
    end
    character.selected = mapping[character.selected or 1] or 1
    character.tabOrder = order
    local ids = {}
    for id, note in pairs(account.sharedNotes) do
        if type(id) == "number" and id > 0 and id % 1 == 0 and type(note) == "table" and not present[id] then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do pages[#pages + 1] = Attach({sharedId = id, open = false}) end
    -- This view is not persisted; character pages reference account-wide shared notes.
    local view = setmetatable({}, {
        __index = function(_, key)
            if key == "options" then return account.options end
            if key == "pages" then return pages end
            return character[key]
        end,
        __newindex = function(_, key, value)
            if key == "options" then account.options = value
            elseif key == "pages" then pages = value
            else character[key] = value end
        end,
    })
    self:Load(view, account, character, references)
end

function journal:SyncPages()
    if not self.character then return end
    local stored = {}
    for index, page in ipairs(self.data.pages) do stored[index] = self.sharedRefs[page] or page end
    self.character.pages = stored
end

function journal:IsShared(index)
    return self.sharedRefs and self.sharedRefs[self.data.pages[index]] ~= nil or false
end

local function NextSharedId(account)
    local id=tonumber(account.lastSharedId) or 0
    if id<0 or id~=id or id==math.huge then id=0 end
    repeat id=math.floor(id)+1 until account.sharedNotes[id]==nil
    account.lastSharedId=id
    return id
end

function journal:SetShared(index, enabled)
    if not self.account or not self.data.pages[index] then return false end
    enabled = not not enabled
    if self:IsShared(index) == enabled then return true end
    local old = self.data.pages[index]
    local page
    if enabled then
        local id=NextSharedId(self.account)
        self.account.sharedNotes[id] = {name = old.name, body = old.body,readOnly=old.readOnly}
        page = self.attachShared({sharedId = id, open = old.open})
    else
        local reference = self.sharedRefs[old]
        page = {name = old.name, body = old.body, open = old.open,readOnly=old.readOnly}
        self.account.sharedNotes[reference.sharedId] = nil
        self.sharedRefs[old] = nil
    end
    snapshots[page], snapshots[old] = snapshots[old], nil
    self.data.pages[index] = page
    self:SyncPages()
    return true
end

function journal:StyleColors()
    local options=self.data.options
    return options.styleColors[options.style]
end

-- Deleted notes stay outside the active notebook and keep their original ownership.
function journal:DeletedStores()
    local owner=self.character or self.data
    if type(owner.deletedNotes)~="table" then owner.deletedNotes={} end
    local stores={{owner=owner,shared=false}}
    if self.account then
        if type(self.account.deletedNotes)~="table" then self.account.deletedNotes={} end
        stores[#stores+1]={owner=self.account,shared=true}
    end
    return stores
end

function journal:RetentionDays()
    local days=self.data.options.deletedNoteDays
    return (days==0 or days==7 or days==30) and days or 7
end

function journal:PurgeDeleted()
    local now,days=GetServerTime(),self:RetentionDays()
    for _,store in ipairs(self:DeletedStores()) do
        local notes=store.owner.deletedNotes
        local total,kept=#notes,0
        for index=1,total do
            local note=notes[index]
            local expired=days==0 or (type(note)=="table" and type(note.deletedAt)=="number" and now>=note.deletedAt+days*86400)
            if not expired then
                kept=kept+1;notes[kept]=note
            end
        end
        for index=total,kept+1,-1 do notes[index]=nil end
    end
end

function journal:SetRetentionDays(days)
    if days~=0 and days~=7 and days~=30 then return false end
    self.data.options.deletedNoteDays=days
    self:PurgeDeleted()
    return true
end

local function Recoverable(note)
    return type(note)=="table" and type(note.name)=="string" and type(note.body)=="string" and type(note.deletedAt)=="number"
end

function journal:DeletedCount()
    self:PurgeDeleted()
    local count=0
    for _,store in ipairs(self:DeletedStores()) do
        for _,note in ipairs(store.owner.deletedNotes) do if Recoverable(note) then count=count+1 end end
    end
    return count
end

function journal:ArchiveDeleted(index)
    self:PurgeDeleted()
    if self:RetentionDays()==0 then return end
    local page=self.data.pages[index]
    local owner=self:IsShared(index) and self.account or (self.character or self.data)
    owner.deletedNotes[#owner.deletedNotes+1]={name=page.name,body=page.body,deletedAt=GetServerTime(),readOnly=page.readOnly}
end

-- Recovery preserves existing content; limits apply to new notes and growing text.
function journal:RestoreDeleted()
    self:PurgeDeleted()
    local stores=self:DeletedStores()
    local count=0
    self:BreakUndoGroup()
    for _,store in ipairs(stores) do
        local remaining={}
        for _,note in ipairs(store.owner.deletedNotes) do
            if Recoverable(note) then
                count=count+1
                local page={name=note.name,body=note.body,open=false,readOnly=note.readOnly}
                if store.shared then
                    local id=NextSharedId(self.account)
                    self.account.sharedNotes[id]={name=note.name,body=note.body,readOnly=note.readOnly}
                    page=self.attachShared({sharedId=id,open=false})
                end
                self.data.pages[#self.data.pages+1]=page
            else remaining[#remaining+1]=note end
        end
        store.owner.deletedNotes=remaining
    end
    self:SyncPages()
    return true,count
end

function journal:Load(database, account, character, references)
    if database ~= self.data then
        snapshots={}
        self.account, self.character, self.sharedRefs = account, character, references or {}
    end
    self.data = database
    database.pages = database.pages or {{name = L["Notes"], body = ""}}
    if #database.pages == 0 then database.pages[1] = {name = L["Notes"], body = ""} end
    database.options = database.options or {}
    local defaults = {opacity = 0.9, scale = 1, minimap = true, autoHide = false, style = "flat", locked = false, minimizedIcon = true, automaticBullets = false, showNoteNavigation = false, textColor = "ffcc66", deletedNoteDays=7}
    for key, value in pairs(defaults) do
        if database.options[key] == nil then database.options[key] = value end
    end
    local options=database.options
    options.showInForeground=options.showInForeground==true
    options.openOnLogin=options.openOnLogin==true
    options.behindBags=nil
    options.automaticBullets=options.automaticBullets==true
    options.listStyle=options.listStyle=="numbered" and "numbered" or "bullet"
    if type(options.noteFont)~="string" then options.noteFont="" end
    local fontSize=tonumber(options.noteFontSize)
    options.noteFontSize=fontSize and fontSize==fontSize and fontSize>0 and math.floor(math.max(8,math.min(32,fontSize))) or 0
    options.showNoteNavigation=options.showNoteNavigation==true
    options.showNoteMetrics=options.showNoteMetrics==true
    options.deletedNoteDays=self:RetentionDays()
    if type(options.textColor)~="string" or not options.textColor:match("^%x%x%x%x%x%x$") then options.textColor="ffcc66" end
    if options.style~="wow" and options.style~="forever" then options.style="flat" end
    if type(options.styleColors)~="table" then options.styleColors={} end
    for _,style in ipairs({"flat","wow","forever"}) do
        if type(options.styleColors[style])~="table" then options.styleColors[style]={} end
    end
    -- Keep existing colors on the active style when upgrading from shared colors.
    local profile=self:StyleColors()
    for _,key in ipairs({"backgroundColor","accentColor"}) do
        if profile[key]==nil and type(options[key])=="table" then profile[key]=Copy(options[key]) end
        options[key]=nil
    end
    database.selected = math.max(1, math.min(database.selected or 1, #database.pages))
    for _, page in ipairs(database.pages) do
        if type(page.name) ~= "string" or not page.name:find("%S") then page.name = L["Notes"] end
        if page.open == nil then page.open = true end
    end
    self:Current().open = true
    -- Tab order is independent of the saved note list; closed tabs lose their slot.
    local order,seen={},{}
    for _,index in ipairs(type(database.tabOrder)=="table" and database.tabOrder or {}) do
        if database.pages[index] and database.pages[index].open and not seen[index] then
            order[#order+1]=index; seen[index]=true
        end
    end
    for index,page in ipairs(database.pages) do
        if page.open and not seen[index] then order[#order+1]=index end
    end
    database.tabOrder=order
    for _,page in ipairs(database.pages)do page.readOnly=page.readOnly==true end
    self:SyncPages()
    self:PurgeDeleted()
end

function journal:Current()
    return self.data.pages[self.data.selected]
end

function journal:Record(body,group,cursor)
    local page = self:Current()
    if page.readOnly then return false,"This note is read-only." end
    if page.body == body then return true end
    local ok,key,value=self:CheckBody(body,page.body)
    if not ok then return false,key,value end
    local now=GetTime and GetTime() or 0
    local track = snapshots[page]
    if not track then track = {values = {page.body}, cursor = 1}; snapshots[page] = track end
    local delta=#body-#page.body
    local adjacent=cursor and track.lastCursor and (track.lastCursor==cursor-delta or (group=="delete" and track.lastCursor==cursor))
    local merge=group and group==track.group and adjacent and track.cursor==#track.values
        and now-track.at<=limits.undoGroupGap and now-track.started<limits.undoGroupMax
    for index = #track.values, track.cursor + 1, -1 do track.values[index] = nil end
    if merge then track.values[#track.values]=body else track.values[#track.values+1]=body; track.started=now end
    track.cursor = #track.values
    historyClock=historyClock+1
    track.used=historyClock; track.group=group; track.at=now; track.lastCursor=cursor
    page.body = body
    TrimHistory()
    return true
end

function journal:Restore(direction)
    local page = self:Current()
    if page.readOnly then return false end
    local track = snapshots[page]
    if not track then return end
    self:BreakUndoGroup()
    local destination=math.max(1, math.min(#track.values, track.cursor + direction))
    -- Previously accepted/legacy text remains recoverable within the history budget.
    track.cursor = destination
    page.body = track.values[track.cursor]
    historyClock=historyClock+1;track.used=historyClock
    return true
end

function journal:CanAdd(body)
    if #self.data.pages>=limits.notes then return false,"Note limit reached (%d).",limits.notes end
    return self:CheckBody(body or "","")
end

function journal:Add(name,body)
    local ok,key,value=self:CanAdd(body)
    if not ok then return false,key,value end
    name=name or string.format(L["Note %d"],#self.data.pages+1)
    ok,key,value=self:CheckTitle(name)
    if not ok then return false,key,value end
    self:BreakUndoGroup()
    local pages = self.data.pages
    pages[#pages + 1] = {name = name, body = body or "", open = true}
    self.data.selected = #pages
    self.data.tabOrder[#self.data.tabOrder+1]=#pages
    self:SyncPages()
    return true
end

function journal:Select(index)
    if not self.data.pages[index] then return end
    self:BreakUndoGroup()
    self.data.selected = index
    if not self:TabPosition(index) then self.data.tabOrder[#self.data.tabOrder+1]=index end
    self:Current().open = true
end

function journal:TabPosition(index)
    for slot,pageIndex in ipairs(self.data.tabOrder) do if pageIndex==index then return slot end end
end

function journal:MoveTab(index,destination)
    local position=self:TabPosition(index)
    if not position then return false end
    destination=math.max(1,math.min(#self.data.tabOrder,destination))
    if position==destination then return false end
    table.remove(self.data.tabOrder,position)
    table.insert(self.data.tabOrder,destination,index)
    return true
end

function journal:Neighbor(direction)
    local position=self:TabPosition(self.data.selected) or 1
    return self.data.tabOrder[math.max(1,math.min(#self.data.tabOrder,position+direction))]
end

-- Closing a tab keeps the page; confirmed deletion removes it from active notes.
function journal:Close(index)
    local position=self:TabPosition(index)
    local order=self.data.tabOrder
    if not position or #order<=1 then return false end
    table.remove(order,position)
    self.data.pages[index].open = false
    if self.data.selected == index then self.data.selected = order[math.min(position,#order)] end
    return true
end

function journal:Rename(index, name)
    if self.data.pages[index] and self.data.pages[index].readOnly then return false,"This note is read-only." end
    name = name:match("^%s*(.-)%s*$")
    if name == "" or not self.data.pages[index] then return false end
    local ok,key,value=self:CheckTitle(name,self.data.pages[index].name)
    if not ok then return false,key,value end
    self.data.pages[index].name = name
    return true
end

function journal:Remove(index)
    index = index or self.data.selected
    local page = self.data.pages[index]
    if not page then return end
    self:ArchiveDeleted(index)
    snapshots[page] = nil
    local reference = self.sharedRefs and self.sharedRefs[page]
    if reference and self.account then
        self.account.sharedNotes[reference.sharedId] = nil
        self.sharedRefs[page] = nil
    end
    if #self.data.pages == 1 then
        self.data.pages[1] = {name = L["Notes"], body = "", open = true}
        self.data.selected = 1
        self.data.tabOrder={1}
        self:SyncPages()
        return
    end
    local slot=self:TabPosition(index)
    table.remove(self.data.pages, index)
    self:SyncPages()
    for position=#self.data.tabOrder,1,-1 do
        local pageIndex=self.data.tabOrder[position]
        if pageIndex==index then table.remove(self.data.tabOrder,position)
        elseif pageIndex>index then self.data.tabOrder[position]=pageIndex-1 end
    end
    if self.data.selected==index and #self.data.tabOrder>0 then
        self.data.selected=self.data.tabOrder[math.min(slot or 1,#self.data.tabOrder)]
        self:Select(self.data.selected)
        return
    end
    if index < self.data.selected then self.data.selected = self.data.selected - 1 end
    self.data.selected = math.min(self.data.selected, #self.data.pages)
    self:Select(self.data.selected)
end

function journal:Search(query)
    local results = {}
    query = app.Fold(query)
    for index, page in ipairs(self.data.pages) do
        if string.find(app.Fold(page.name .. "\n" .. page.body), query, 1, true) then
            results[#results + 1] = index
        end
    end
    return results
end

-- Byte offsets match EditBox cursor/highlight positions, including WoW markup.
local formatting={}
app.formatting=formatting
formatting.palette={"ffffff","b8b8b8","666666","333333","000000",
    "ff3333","754a2a","ff8800","ffff00","33cc33",
    "176b35","008080","00dddd","a1d2f4","0088ff",
    "173b80","4b0082","9933ff","ff00cc","ff99bb"}
local function tokens(text)
    local result,index={},1
    while index<=#text do
        local head=text:sub(index,index+9)
        local value=head:match("^|c%x%x%x%x%x%x%x%x") or head:match("^|r") or head:match("^||")
        local marker=head:sub(1,2)
        if not value and (marker=="|H" or marker=="|T" or marker=="|A") then
            local ending=marker=="|H" and "|h" or marker=="|T" and "|t" or "|a"
            local last=text:find(ending,index+2,true)
            if last and marker=="|H" then last=text:find(ending,last+2,true) end
            if last then value=text:sub(index,last+1) end
        end
        if not value then value=head:match("^[%z\1-\127\194-\244][\128-\191]*") or head:sub(1,1) end
        result[#result+1]={text=value,first=index-1,last=index-1+#value}
        index=index+#value
    end
    return result
end

local function wordCharacter(text)
    if #text==1 then return text:match("^[%w_]$") end
    local first,second,third=text:byte(1,3)
    if first<194 or first>239 then return false end
    local code=third and (first-224)*4096+(second-128)*64+third-128 or (first-192)*64+second-128
    -- Treat Unicode spaces, common punctuation and formatting as boundaries.
    return code~=0xA0 and code~=0xAD and code~=0xB7
        and not (code>=0x2000 and code<=0x206F)
        and not (code>=0x3000 and code<=0x303F)
        and code~=0xFF0C and code~=0xFF01 and code~=0xFF1F
end

-- Find the contiguous word at a zero-based EditBox cursor without splitting markup.
function formatting:WordRange(text,cursor)
    local first,last
    for _,part in ipairs(tokens(text)) do
        if wordCharacter(part.text) then
            first=first or part.first
            last=part.last
        else
            if first and cursor>=first and cursor<=last then return first,last end
            first=nil
            if part.last>cursor then return end
        end
    end
    if first and cursor>=first and cursor<=last then return first,last end
end
-- Retain active colors around a partial selection without splitting native tokens.
function formatting:Clipboard(text,first,last)
    if first>=last then return end
    local active,rich,plain=nil,{},{}
    for _,part in ipairs(tokens(text)) do
        if part.first>=last then break end
        if (first>part.first and first<part.last) or (last>part.first and last<part.last) then return end
        local color=part.text:match("^|c%x%x%x%x%x%x%x%x$")
        if part.last<=first then
            if color then active=part.text elseif part.text=="|r" then active=nil end
        else
            if #rich==0 and active then rich[#rich+1]=active end
            rich[#rich+1]=part.text
            if not color and part.text~="|r" then plain[#plain+1]=part.text end
            if color then active=part.text elseif part.text=="|r" then active=nil end
        end
    end
    if active then rich[#rich+1]="|r" end
    local body,visible=table.concat(rich),table.concat(plain)
    if visible=="" or body==visible then return end
    return {body=body,plain=visible}
end

function formatting:PasteClipboard(before,after,first,last,clip)
    local prefix,suffix=before:sub(1,first),before:sub(last+1)
    if after~=prefix..clip.plain..suffix then return end
    local active
    for _,part in ipairs(tokens(before:sub(1,last))) do
        if part.text:match("^|c%x%x%x%x%x%x%x%x$") then active=part.text
        elseif part.text=="|r" then active=nil end
    end
    -- Isolate a leading uncolored span from the destination's active color.
    local rich="|r"..clip.body.."|r"..(active or "")
    return prefix..rich..suffix,#prefix+#rich
end

local function isColorStart(text) return text:match("^|c%x%x%x%x%x%x%x%x$") end

function formatting:RestoreDeletedColorEnd(before,after,cursor)
    local last=cursor+#before-#after
    if last<=cursor or not before:sub(cursor+1,last):find("|r",1,true)
        or before:sub(1,cursor)~=after:sub(1,cursor)
        or before:sub(last+1)~=after:sub(cursor+1) then return end

    -- Keep resets for colors opened in the surviving prefix. Wrappers
    -- deleted in their entirety do not affect the remaining text.
    local active,removed,restore=0,0,0
    for _,part in ipairs(tokens(before)) do
        if part.first>=last then break end
        if part.last<=cursor then
            if isColorStart(part.text) then active=active+1
            elseif part.text=="|r" then active=math.max(0,active-1) end
        else
            if part.first<cursor or part.last>last then return end
            if isColorStart(part.text) then removed=removed+1
            elseif part.text=="|r" then
                if removed>0 then removed=removed-1
                elseif restore<active then restore=restore+1 end
            end
        end
    end
    if restore>0 then
        local resets=string.rep("|r",restore)
        return after:sub(1,cursor)..resets..after:sub(cursor+1),#resets
    end
end

local function trackColor(colors,text)
    if text=="|r" then
        colors[#colors]=nil
    elseif isColorStart(text) then
        colors[#colors+1]=text
    else
        return false
    end
    return true
end

function formatting:Color(text,first,last,color)
    if type(color)~="string" or not color:match("^%x%x%x%x%x%x$") or first>=last then return text end
    local parts=tokens(text)
    local start,finish
    for index,part in ipairs(parts) do
        if part.first>=last then break end
        if part.last>first then
            start=start or index
            finish=index
        end
    end
    if not start then return text end
    -- Replace wrappers around the whole selection instead of accumulating them.
    while parts[start-1] and isColorStart(parts[start-1].text)
        and parts[finish+1] and parts[finish+1].text=="|r" do
        start,finish=start-1,finish+1
    end

    local before={}
    for index=1,start-1 do trackColor(before,parts[index].text) end
    local after,selected={unpack(before)},{}
    local chosen="|cff"..color:lower()
    local unchanged=true
    for index=start,finish do
        local value=parts[index].text
        if not trackColor(after,value) then
            selected[#selected+1]=value
            local current=after[#after]
            unchanged=unchanged and current~=nil and current:lower()==chosen
        end
    end
    if unchanged then return text end

    -- Closing our color restores the stack from the prefix. Adjust only the
    -- difference so the unselected suffix sees its original colors.
    local common=0
    while before[common+1] and before[common+1]==after[common+1] do common=common+1 end
    local restore=string.rep("|r",#before-common)..table.concat(after,"",common+1)
    local prefix=text:sub(1,parts[start].first)..chosen
    local body=table.concat(selected)
    local result=prefix..body.."|r"..restore..text:sub(parts[finish].last+1)
    return result,#prefix,#prefix+#body
end
function formatting:LineRange(text,first,last)
    first=math.max(0,math.min(#text,first or 0))
    last=math.max(first,math.min(#text,last or first))
    local start=first-#(text:sub(1,first):match("[^\n]*$") or "")
    -- An exclusive selection endpoint at the next line does not select that line.
    local endpoint=last>first and last-1 or last
    local finish=(text:find("\n",endpoint+1,true) or (#text+1))-1
    return start,finish
end

local function listPrefix(line)
    local plain=line:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
    local indent=plain:match("^[ \t]*")
    local rest=plain:sub(#indent+1)
    local marker=rest:match("^%-[ \t]+")
    local style=marker and "bullet" or nil
    if not marker then marker=rest:match("^%d+%.[ \t]+");style=marker and "numbered" or nil end
    return #indent,marker or "",style,plain:match("%S")~=nil
end

local function replaceListPrefix(line,indent,marker,replacement,cursor)
    local result,visible,inserted,delta={},0,false,0
    for _,part in ipairs(tokens(line)) do
        local escape=part.text=="|r" or part.text:match("^|c%x%x%x%x%x%x%x%x$")
        if not escape then
            if not inserted and visible>=indent then
                result[#result+1]=replacement;inserted=true
                if cursor and cursor>=part.first then delta=delta+#replacement end
            end
            if visible>=indent and visible<indent+#marker then
                if cursor then delta=delta-math.max(0,math.min(#part.text,cursor-part.first)) end
            else result[#result+1]=part.text end
            visible=visible+#part.text
        else result[#result+1]=part.text end
    end
    if not inserted then
        result[#result+1]=replacement
        if cursor and cursor>=#line then delta=delta+#replacement end
    end
    return table.concat(result),cursor and math.max(0,cursor+delta)
end

function formatting:List(text,first,last,style)
    local start,finish=self:LineRange(text,first,last)
    local lines,remove={},true
    for line in (text:sub(start+1,finish).."\n"):gmatch("(.-)\n") do
        local indent,marker,current,nonempty=listPrefix(line)
        lines[#lines+1]={line=line,indent=indent,marker=marker,nonempty=nonempty}
        if (nonempty or first==last) and current~=style then remove=false end
    end
    local result,number,mapped={},0,first
    for _,entry in ipairs(lines) do
        local line=entry.line
        if entry.nonempty or first==last then
            number=number+1
            local replacement=remove and "" or style=="numbered" and (number..". ") or "- "
            local cursor
            line,cursor=replaceListPrefix(line,entry.indent,entry.marker,replacement,first==last and first-start or nil)
            if cursor then mapped=start+cursor end
        end
        result[#result+1]=line
    end
    local block=table.concat(result,"\n")
    return text:sub(1,start)..block..text:sub(finish+1),start,start+#block,not remove,mapped
end

function formatting:ContinueBullet(before,after,cursor)
    -- Only a single typed newline continues a list; paste/replacements stay intact.
    if #after~=#before+1 then return end
    local position=cursor or 1
    if not cursor then
        while position<=#before and before:sub(position,position)==after:sub(position,position) do position=position+1 end
    end
    if after:sub(position,position)~="\n" or after:sub(position+1)~=before:sub(position) then return end
    local preceding=before:sub(1,position-1)
    local line=preceding:match("([^\n]*)$")
    local plain=line:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")
    local indent,content=plain:match("^([ \t]*)%-[ \t]+(.*)$")
    local number
    if not indent then indent,number,content=plain:match("^([ \t]*)(%d+)%.[ \t]+(.*)$") end
    if not indent then return end
    if content:match("^%s*$") then
        -- A second Enter finishes the list. Keep any color escapes balanced.
        local retained={}
        for _,part in ipairs(tokens(line)) do
            if part.text=="|r" or part.text:match("^|c%x%x%x%x%x%x%x%x$") then retained[#retained+1]=part.text end
        end
        local escapes=table.concat(retained)
        local prefix=preceding:sub(1,#preceding-#line)..escapes
        return prefix..before:sub(position),#prefix
    end
    local marker="- "
    if number then
        local head,nines=number:match("^(.-)(9*)$")
        marker=(head=="" and "1" or head:sub(1,-2)..(tonumber(head:sub(-1))+1))..string.rep("0",#nines)..". "
    end
    local prefix=after:sub(1,position)..indent..marker
    return prefix..after:sub(position+1),#prefix
end
