local _, app = ...
local L = app.L
local book, skin = app.journal, app.skin
local view = {mode = "note", tabButtons = {}, rows = {}, headerProgress = 1, fade = 1}
app.view = view
local noteScrollPositions = setmetatable({}, {__mode = "k"})
local HEADER_HEIGHT, TAB_HEIGHT, MIN_WIDTH, MIN_HEIGHT = 28, 22, 160, 80

local function uppercaseHeading(text)
    local replacements = {
        ["à"]="À",["á"]="Á",["â"]="Â",["ã"]="Ã",["ä"]="Ä",["å"]="Å",["æ"]="Æ",["ç"]="Ç",
        ["è"]="È",["é"]="É",["ê"]="Ê",["ë"]="Ë",["ì"]="Ì",["í"]="Í",["î"]="Î",["ï"]="Ï",
        ["ñ"]="Ñ",["ò"]="Ò",["ó"]="Ó",["ô"]="Ô",["õ"]="Õ",["ö"]="Ö",["œ"]="Œ",
        ["ù"]="Ù",["ú"]="Ú",["û"]="Û",["ü"]="Ü",["ý"]="Ý",["ÿ"]="Ÿ",
        ["а"]="А",["б"]="Б",["в"]="В",["г"]="Г",["д"]="Д",["е"]="Е",["ё"]="Ё",["ж"]="Ж",
        ["з"]="З",["и"]="И",["й"]="Й",["к"]="К",["л"]="Л",["м"]="М",["н"]="Н",["о"]="О",
        ["п"]="П",["р"]="Р",["с"]="С",["т"]="Т",["у"]="У",["ф"]="Ф",["х"]="Х",["ц"]="Ц",
        ["ч"]="Ч",["ш"]="Ш",["щ"]="Щ",["ъ"]="Ъ",["ы"]="Ы",["ь"]="Ь",["э"]="Э",["ю"]="Ю",["я"]="Я",
    }
    text = text:gsub("[%z\1-\127]", string.upper)
    for lower, upper in pairs(replacements) do
        text = text:gsub(lower, upper)
    end
    return text
end

local function strip(text) return text:match("^%s*(.-)%s*$") end
local function show(frame, visible) frame:SetShown(visible) end

-- Note actions and tab navigation.
function view:CloseSearch()
    self.search:ClearFocus(); self.searchPanel:Hide()
    self.searchState=nil
end

function view:Select(index)
    if self:CommitRename() == false then return end
    book:Select(index); self.mode = "note"; self.picker:Hide()
    self:Refresh()
end

function view:Refresh()
    if self.textPalette then self.textPalette:Hide() end
    if self.listPalette then self.listPalette:Hide() end
    self.colorSelection=nil;self.listSelection=nil
    local wasWriting=self.writing
    self.writing=true
    local page=book:Current()
    local body=page.body
    local nextPage=self.mode=="note" and page or nil
    local previousPage=self.editorPage
    local changingNote=previousPage~=nextPage
    local reenteringNote=nextPage and self.renderedMode~="note"
    if changingNote then
        if previousPage then
            local scroll,bottom,range=self:NoteScrollPosition(previousPage)
            noteScrollPositions[previousPage]={scroll=scroll,bottom=bottom,range=range}
        end
        self.pendingNoteViewport=nil
    end
    if self.mode~="sharing" and self.previewNote then self:PreviewIncoming(nil) end
    show(self.editorScroll, self.mode == "note")
    show(self.preferences, self.mode == "settings")
    if self.mode=="settings" then self:LayoutSettings() end
    if self.sharingViewport then
        show(self.sharingViewport,self.mode == "sharing")
        show(self.sharingSubBar,self.mode == "sharing")
    end
    if self.durationMenu and self.mode~="sharing" then self.durationMenu:Hide() end
    if self.retentionMenu and self.mode~="settings" then self.retentionMenu:Hide() end
    if self.fontMenu and self.mode~="settings" then self.fontMenu:Hide() end
    self.editorPage=nextPage
    -- Populate only after showing and sizing the editor. Hidden multiline
    -- edit boxes can emit non-user changes while their layout is rebuilt.
    if self.mode=="note" then
        self:PopulateEditor(body,reenteringNote)
        if reenteringNote then self.pendingEditorRefresh={page=page,body=body} end
    else self.pendingEditorRefresh=nil end
    local canAdd=book:CanAdd()
    skin:UpdateLimitButton(self.newNoteButton,canAdd)
    self:Tabs(); self:List()
    if self.mode=="sharing" and app.SharingChanged then app:SharingChanged() end
    self.renderedMode=self.mode
    self.writing=wasWriting
    self:UpdateNoteMetrics()
    self:UpdateRecoveryControls()
    local editable=not page.readOnly
    skin:UpdateLimitButton(self.undo,editable and self.mode=="note")
    skin:UpdateLimitButton(self.redo,editable and self.mode=="note")
    skin:UpdateLimitButton(self.bulletToolbarButton,editable and self.mode=="note")
    skin:UpdateLimitButton(self.textColorButton,editable and self.mode=="note")
    self.editor:EnableMouse(editable);self.editor:EnableKeyboard(editable)
    if not editable then self.editor:ClearFocus() end
    if changingNote and nextPage then
        local saved=noteScrollPositions[page]
        self.pendingNoteViewport={page=page,body=body,scroll=saved and saved.scroll or 0,
            bottom=saved and saved.bottom,range=saved and saved.range,elapsed=0}
        -- SetText can leave the native scroll child on the old note's range.
        self.editorScroll:UpdateScrollChildRect()
        self:RestoreNoteViewport()
    end
end

function view:PopulateEditor(body,rebuild)
    local wasWriting=self.writing; self.writing=true
    if rebuild then
        -- Rebind the native scroll child and invalidate the multiline render
        -- cache; SetText with an unchanged string can leave it visually empty.
        self.editorScroll:Hide(); self.editor:Hide()
        self.editorScroll:Show(); self.editor:Show()
        self.editorScroll:SetScrollChild(self.editor)
        self.editor:SetWidth(math.max(1,self.editorScroll:GetWidth()))
        self.editor:SetText("")
    end
    self.editor:SetText(body)
    if rebuild then
        self.editorScroll:SetVerticalScroll(0); self.editor:SetCursorPosition(0)
        self.editorScroll:UpdateScrollBar()
    end
    self.writing=wasWriting
end

local function restoreEditCursor(before, after, cursor)
    if before:sub(1, cursor) == after:sub(1, cursor) then return cursor end

    local tail = before:sub(cursor + 1)
    local shifted = #after - #tail
    if shifted >= 0 and after:sub(shifted + 1) == tail then return shifted end

    local position = 0
    local limit = math.min(cursor, #after)
    while position < limit and before:byte(position + 1) == after:byte(position + 1) do
        position = position + 1
    end
    -- Native cursor offsets are bytes. Stay outside UTF-8 continuation bytes.
    while position > 0 do
        local nextByte = after:byte(position + 1)
        if not nextByte or nextByte < 128 or nextByte >= 192 then break end
        position = position - 1
    end
    return position
end

function view:RestoreEdit(direction)
    local page = book:Current()
    if self.mode ~= "note" or self.editorPage ~= page then return end

    local editor, scroll = self.editor, self.editorScroll
    local before, cursor = page.body, editor:GetCursorPosition()
    local offset = scroll:GetVerticalScroll()
    if not book:Restore(direction) or page.body == before then return end

    self.pendingEditorRefresh = nil
    self.pendingNoteViewport = nil
    self:Refresh()
    local wasWriting = self.writing
    self.writing = true
    editor:SetCursorPosition(restoreEditCursor(before, page.body, cursor))
    self.writing = wasWriting
    scroll:UpdateScrollChildRect()
    scroll:SetVerticalScroll(math.min(offset, scroll:VerticalRange()))
    scroll:UpdateScrollBar()
end

function app:CommitNoteInput(editor,discrete,forwardDelete)
    if editor==view.editor and not view.writing and view.mode=="note" and view.editorPage==book:Current() then
        view.pendingNoteViewport=nil
        local before=book:Current().body
        view:RestoreClipboardPaste(editor,before)
        if view.bulletEnter and view.options.automaticBullets then
            local newlinePosition=view.bulletEnter
            view.bulletEnter=nil
            local text,cursor=app.formatting:ContinueBullet(book:Current().body,editor:GetText(),newlinePosition)
            if text then
                discrete=true
                view.writing=true; editor:SetText(text); editor:SetCursorPosition(cursor); view.writing=false
            end
        end
        local after,cursor=editor:GetText(),editor:GetCursorPosition()
        if not discrete then
            local restored,added=app.formatting:RestoreDeletedColorEnd(before,after,cursor)
            if restored then
                after=restored
                -- Advance past the reset on Delete so the next Delete can
                -- reach the following character.
                if forwardDelete then cursor=cursor+added end
                view.writing=true; editor:SetText(after); editor:SetCursorPosition(cursor); view.writing=false
            end
        end
        local delta,group=#after-#before
        if not discrete and delta>0 and delta<=4 then
            local inserted=after:sub(cursor-delta+1,cursor)
            if inserted~="\n" and inserted~="\r" and inserted:match("^[%z\1-\127\194-\244][\128-\191]*$")
                and after:sub(1,cursor-delta)==before:sub(1,cursor-delta)
                and after:sub(cursor+1)==before:sub(cursor-delta+1) then group="type" end
        elseif not discrete and delta<0 and delta>=-4
            and after:sub(1,cursor)==before:sub(1,cursor)
            and after:sub(cursor+1)==before:sub(cursor-delta+1) then group="delete" end
        local ok,key,value=book:Record(after,group,cursor)
        if not ok then
            view.writing=true; editor:SetText(before)
            editor:SetCursorPosition(math.max(0,math.min(#before,cursor-math.max(0,delta))))
            view.writing=false; view.colorSelection=nil; view:ShowLimit(key,value)
        end
        view.pendingEditorRefresh=nil
        view:UpdateNoteMetrics()
        if view.picker:IsShown() then view:List() end
        return ok
    end
end

function view:CommitRename(cancel)
    if self.creatingNew then
        local name = strip(self.rename:GetText())
        if not cancel and name == "" then self.rename:SetFocus(); return false end
        if not cancel then
            local ok,key,value=book:Add(name)
            if not ok then self:ShowLimit(key,value); return false end
        end
        self.creatingNew = nil
        self.rename:ClearFocus(); self.renamePanel:Hide()
        if not cancel then
            self.mode = "note"; self:Refresh(); self.editor:SetFocus()
        end
        return true
    end
    if not self.renaming then return end
    local page = self.renaming
    if not cancel then
        for index, candidate in ipairs(book.data.pages) do
            if candidate == page then
                local ok,key,value=book:Rename(index, self.rename:GetText())
                if not ok and key then self:ShowLimit(key,value); return false end
                break
            end
        end
    end
    self.renaming = nil
    self.rename:ClearFocus(); self.renamePanel:Hide()
end

function view:ShowRenameDialog()
    GameTooltip:Hide()
    self.renamePanel:SetFrameLevel(self.picker:GetFrameLevel()+10)
    self.renamePanel:SetScale(self.options.scale)
    self.renamePanel:Show();self.rename:SetFocus()
end

function view:Rename(index)
    if book.data.pages[index] and book.data.pages[index].readOnly then return end
    if self:CommitRename() == false then return end
    self.renaming = book.data.pages[index]
    self.renameTitle:SetText(L["Rename note (Enter to save)"])
    self.rename:SetText(self.renaming.name)
    self:ShowRenameDialog();self.rename:HighlightText()
end

function view:NewPage()
    if not book:CanAdd() then self:NoteLimitReached(); return end
    self:CommitRename(true); self:CloseSearch(); self.picker:Hide(); self.editor:ClearFocus()
    self.creatingNew = true
    self.renameTitle:SetText(L["Name for the new note"])
    self.rename:SetText("");self:ShowRenameDialog()
end

function view:NoteLimitReached()
    self:ShowLimit("Note limit reached (%d).",app.limits.notes)
end

function view:ShowLimit(key,...)
    self.notice:SetText(select("#",...)>0 and string.format(L[key],...) or L[key])
    self.notice:Hide(); self.noticeTime = nil
    if self.renamePanel:IsShown() then self.renameTitle:SetText(self.notice:GetText()) end
    self.editor:ClearFocus()
    StaticPopup_Show("SIMPLENOTEPAD_LIMIT",self.notice:GetText())
end

-- Count UTF-8 characters and logical lines; storage usage includes formatting bytes.
function view:UpdateNoteMetrics()
    if not self.noteMetrics then return end
    local visible=self.mode=="note" and self.options.showNoteMetrics
    self.noteMetrics:SetShown(visible)
    if not visible then
        self.editorScroll:SetPoint("BOTTOMRIGHT",-24,self.content:GetHeight()<96 and 8 or 20)
        if self.metricsHeight~=0 then self.metricsHeight=0;self:Layout() end
        return
    end
    local body=book:Current().body or ""
    if self.metricsBody~=body then
        local _,characters=body:gsub("[^\128-\191]","")
        local _,newlines=body:gsub("\r\n","\n"):gsub("[\r\n]","")
        self.metricsBody=body
        self.metricsCharacters,self.metricsLines=characters,body=="" and 0 or newlines+1
    end
    local maximum=app.limits.noteBytes
    local percent=math.floor(#body/maximum*100)
    local text=string.format(L["Lines: %d · Chars: %d/%d* · %d%%"],self.metricsLines,self.metricsCharacters,maximum,percent)
    self.noteMetricsMeasure:SetText(text)
    if self.noteMetricsMeasure:GetStringWidth()>self.noteMetrics:GetWidth()-16 then
        text=string.format(L["%dL %d/%d* %d%%"],self.metricsLines,self.metricsCharacters,maximum,percent)
    end
    self.noteMetricsLabel:SetText(text)
    self.noteMetricsMeasure:SetText(text)
    local height=self.noteMetricsMeasure:GetStringWidth()>self.noteMetrics:GetWidth()-16 and 32 or 18
    self.noteMetricsLabel:SetWordWrap(height>18); self.noteMetricsLabel:SetHeight(height-2)
    self.noteMetrics:SetHeight(height)
    self.editorScroll:SetPoint("BOTTOMRIGHT",-24,height+2)
    if self.metricsHeight~=height then self.metricsHeight=height;self:Layout() end
    self.noteMetricsLabel:SetTextColor(unpack(percent>=100 and {1,.4,.3} or percent>=90 and {1,.8,.3} or skin.colors.text))
end

function view:Settings()
    if self:CommitRename() == false then return end
    self:CloseSearch(); self.picker:Hide()
    self.settingsOpen = true; self.mode = "settings"; self:Refresh()
end

function view:Search()
    if self.textPalette then self.textPalette:Hide() end
    if self.listPalette then self.listPalette:Hide() end
    if not self.root:IsShown() or (self.animation and not self.animation.opening) then self:Animate(true) end
    self.headerProgress = 1; self.idle = 0; self:Layout()
    self.picker:Hide()
    if self.searchPanel:IsShown() then self:CloseSearch(); return end
    self.searchPanel:Show(); self.search:SetFocus(); self.search:HighlightText()
end

function view:Find()
    local query = strip(self.search:GetText())
    if query == "" then self.searchState=nil; return end
    if self:CommitRename()==false then return end
    local folded=app.Fold(query)
    local page=book:Current()
    local previous=self.searchState
    local continuing=previous and previous.query==folded and previous.page==page and previous.body==page.body
    local destination,first,last
    if not continuing or previous.last then
        first,last=app.Find(page.body,query,continuing and previous.last+1 or 1)
        if first or (not continuing and app.Fold(page.name):find(folded,1,true)) then destination=book.data.selected end
    end
    -- Continue within this note, then scan the others and wrap to the first hit.
    if not destination then
        for step=1,#book.data.pages do
            local index=(book.data.selected-1+step)%#book.data.pages+1
            local candidate=book.data.pages[index]
            first,last=app.Find(candidate.body,query)
            if first or app.Fold(candidate.name):find(folded,1,true) then destination=index; break end
        end
    end
    if not destination then
        self.searchState=nil
        self.notice:SetText(L["No matching notes"]); self.notice:Show(); self.noticeTime = 2.2
        self.search:SetFocus()
        return
    end
    self.notice:Hide(); self.noticeTime=nil
    self:Select(destination)
    page=book:Current()
    self.searchState={query=folded,page=page,body=page.body,last=last}
    if first then
        self.pendingEditorRefresh=nil;self.pendingNoteViewport=nil;self.revealSearchMatch=true
        self.editor:SetCursorPosition(last); self.editor:HighlightText(first-1, last)
        self.revealSearchMatch=nil
    end
    self.search:SetFocus()
end

-- Measure labels instead of fixing tab widths; long tabs remain scrollable.
function view:Tabs()
    -- Keep visible buttons alive: Hide would cancel an in-progress mouse click.
    local count, offset, selectedOffset, selectedWidth, slot = 0, 0, 0, 0, 0
    count=#book.data.tabOrder
    for _,index in ipairs(book.data.tabOrder) do
        local page=book.data.pages[index]
        do
            slot = slot+1
            local pageIndex = index
            local button = self.tabButtons[slot]
            if not button then
                button = skin:Button(self.tabCanvas, nil, nil, function() end)
                button:SetHeight(TAB_HEIGHT)
                button.label = skin:Label(button, "")
                button.label:SetPoint("LEFT", 8, 0); button.label:SetJustifyH("LEFT")
                button.sharedIcon = skin:Icon(button,"globe")
                button.sharedIcon:SetSize(14,14)
                button.sharedIcon:ClearAllPoints(); button.sharedIcon:SetPoint("LEFT",8,0)
                button.close = skin:Button(button,"close",L["Close tab temporarily"],function() end,12)
                button.close:SetPoint("RIGHT", -6,0)
                button.close:SetHeight(12)
                button.close.icon:SetSize(10,10)
                button.accent = button:CreateTexture(nil,"OVERLAY")
                app.platform:Color(button.accent,skin.colors.blue); button.accent:SetHeight(2)
                button.accent:SetPoint("TOPLEFT"); button.accent:SetPoint("TOPRIGHT")
                button.readOnlyIcon=skin:Icon(button,"locked")
                button.readOnlyIcon:SetSize(9,9)
                button.sortOutline=skin:Outline(button)
                for edge,texture in ipairs(button.sortOutline) do
                    if edge<=2 then texture:SetHeight(2) else texture:SetWidth(2) end
                    texture:Hide()
                end
                button:SetScript("OnEnter",function(frame)
                    if self.tabPress and self.tabPress.active then return end
                    GameTooltip:SetOwner(frame,"ANCHOR_TOP")
                    GameTooltip:SetText(L["Hold, then drag to reorder"]..(book.data.pages[frame.pageIndex].readOnly and "\n"..L["Read-only"] or "")); GameTooltip:Show()
                end)
                button:SetScript("OnLeave",function() GameTooltip:Hide() end)
                button:SetScript("OnMouseDown",function(frame,mouseButton)
                    frame.suppressClick=nil
                    if mouseButton~="LeftButton" or self.animation or self.creatingNew then return end
                    local x,y=GetCursorPosition()
                    self.tabPress={index=frame.pageIndex,button=frame,x=x,y=y,elapsed=0}
                end)
                button:SetScript("OnMouseUp",function() self:EndTabDrag() end)
                self.tabButtons[slot] = button
            end
            local active = self.mode == "note" and index == book.data.selected
            button.pageIndex=index
            show(button.readOnlyIcon,page.readOnly==true)
            local sorting=self.tabPress and self.tabPress.active and self.tabPress.index==index
            button:SetAlpha(1)
            for _,edge in ipairs(button.sortOutline) do app.platform:Color(edge,skin.colors.blue); show(edge,sorting) end
            button:ClearAllPoints(); button:SetPoint("LEFT", self.tabCanvas,"LEFT",offset,0)
            skin:TabState(button,active)
            app.platform:Color(button.accent,skin.colors.blue)
            local shared=book:IsShared(index)
            show(button.sharedIcon,shared)
            button.sharedIcon:SetVertexColor(unpack(skin.colors.blue))
            button.readOnlyIcon:ClearAllPoints();button.readOnlyIcon:SetPoint("LEFT",shared and 26 or 8,0)
            button.readOnlyIcon:SetVertexColor(.65,.68,.72)
            button.label:ClearAllPoints(); button.label:SetPoint("LEFT",(shared and 26 or 8)+(page.readOnly and 12 or 0),0)
            button.label:SetText(page.name)
            button.label:SetWidth(0)
            local nameWidth=math.ceil(button.label:GetStringWidth())
            local tabWidth=nameWidth+16+(count > 1 and 18 or 0)+(shared and 18 or 0)+(page.readOnly and 12 or 0)
            button.label:SetWidth(nameWidth)
            button:SetWidth(tabWidth)
            show(button.accent, active); show(button.close, count > 1)
            button:SetScript("OnClick", function(frame)
                if frame.suppressClick then frame.suppressClick=nil; return end
                self:Select(pageIndex)
            end)
            button.close:SetScript("OnClick", function() self:CommitRename(); book:Close(pageIndex); self:Refresh() end)
            button:Show()
            if active then selectedOffset,selectedWidth = offset,tabWidth end
            offset = offset+tabWidth+1
        end
    end
    for unused=slot+1,#self.tabButtons do self.tabButtons[unused]:Hide() end
    show(self.settingsTab, self.settingsOpen)
    if self.settingsOpen then
        self.settingsTab:ClearAllPoints(); self.settingsTab:SetPoint("LEFT", self.tabCanvas,"LEFT",offset,0)
        skin:TabState(self.settingsTab,self.mode == "settings")
        self.settingsTab.label:SetWidth(0)
        local nameWidth=math.ceil(self.settingsTab.label:GetStringWidth())
        local tabWidth=nameWidth+34
        self.settingsTab.label:SetWidth(nameWidth); self.settingsTab:SetWidth(tabWidth)
        if self.mode == "settings" then selectedOffset,selectedWidth = offset,tabWidth end
        offset = offset+tabWidth+1
    end
    if self.sharingTab then
        local tabWidth=self:PlaceSharingTab(offset)
        if tabWidth then
            if self.mode=="sharing" then selectedOffset,selectedWidth=offset,tabWidth end
            offset=offset+tabWidth+1
        end
    end
    self.tabCanvas:SetWidth(math.max(1,offset))
    local width = self.tabScroll:GetWidth()
    local current = self.tabScroll:GetHorizontalScroll()
    if self.tabPress and self.tabPress.active then
        -- Do not snap back to the selected note while sorting another tab.
    elseif selectedWidth > width or selectedOffset < current then current = selectedOffset
    elseif selectedOffset+selectedWidth > current+width then current = selectedOffset+selectedWidth-width end
    self.tabScroll:SetHorizontalScroll(math.max(0, math.min(current, math.max(0,offset-width))))
end

-- A short hold arms sorting; movement before the hold remains an ordinary click.
function view:EndTabDrag()
    local press=self.tabPress
    if not press then return end
    if press.active then press.button.suppressClick=true end
    self.tabPress=nil
    if press.active then
        self.notice:Hide()
        for _,button in ipairs(self.tabButtons) do
            for _,edge in ipairs(button.sortOutline) do edge:Hide() end
        end
    end
end

function view:UpdateTabDrag(elapsed)
    local press=self.tabPress
    if not press then return end
    if not IsMouseButtonDown("LeftButton") or self.animation then self:EndTabDrag(); return end
    local x,y=GetCursorPosition()
    local scale=self.tabScroll:GetEffectiveScale()
    if not press.active then
        if math.abs(x-press.x)/scale>5 or math.abs(y-press.y)/scale>5 then self.tabPress=nil; return end
        press.elapsed=press.elapsed+elapsed
        if press.elapsed<0.5 then return end
        press.active=true; GameTooltip:Hide(); self:Tabs()
        self.noticeTime=nil; self.notice:SetText(L["Drag left or right to reorder"]); self.notice:Show()
    end
    x,y=x/scale,y/scale
    local bottom,top=self.tabScroll:GetBottom(),self.tabScroll:GetTop()
    if y<bottom-12 or y>top+12 then return end
    local left,right=self.tabScroll:GetLeft(),self.tabScroll:GetRight()
    local scroll=self.tabScroll:GetHorizontalScroll()
    local edge=x<left+16 and -1 or x>right-16 and 1 or 0
    if edge~=0 then
        self.tabScroll:SetHorizontalScroll(math.max(0,math.min(math.max(0,self.tabCanvas:GetWidth()-self.tabScroll:GetWidth()),scroll+edge*120*elapsed)))
    end
    local position=book:TabPosition(press.index)
    if not position then self:EndTabDrag(); return end
    local target=position
    for slot=1,#book.data.tabOrder do
        local button=self.tabButtons[slot]
        local center=button:GetLeft()+button:GetWidth()/2
        if slot<position and x<center then target=math.min(target,slot)
        elseif slot>position and x>center then target=math.max(target,slot) end
    end
    if book:MoveTab(press.index,target) then self:Tabs() end
end

function view:List()
    for _, row in ipairs(self.rows) do row:Hide() end
    for index, page in ipairs(book.data.pages) do
        local pageIndex, pageObject = index, page
        local row = self.rows[index]
        if not row then
            row = CreateFrame("Frame",nil,self.listBody); row:SetSize(378,32)
            row.open = skin:Button(row,nil,nil,function() end,256)
            row.open:SetPoint("LEFT"); row.label = skin:Label(row.open, "")
            row.label:SetPoint("LEFT",6,0); row.label:SetJustifyH("LEFT"); row.label:SetWordWrap(false)
            row.usage=skin:Label(row.open,"")
            row.usage:SetAlpha(0.65)
            row.usage:SetPoint("RIGHT",-6,0); row.usage:SetJustifyH("RIGHT"); row.usage:SetWordWrap(false)
            row.open.tooltip=function() return row.page.name end
            row.open.tooltipDetail=function() return string.format(L["Content: %d%%"],row.percent) end
            row.share = skin:Button(row,"globe",nil,function() end)
            row.share:SetPoint("RIGHT",-87,0)
            row.protect=skin:Button(row,"unlocked",nil,function() end)
            row.protect:SetPoint("RIGHT",-58,0)
            row.share:SetScript("OnEnter",function(button)
                button.hovered=true; skin:ButtonState(button)
                GameTooltip:SetOwner(button,"ANCHOR_RIGHT")
                GameTooltip:SetText(row.shared and L["Shared with all characters. Click to make character-only."] or L["Character-only note. Click to share with all characters."])
                GameTooltip:Show()
            end)
            row.rename = skin:Button(row,"rename",L["Rename note"],function() end)
            row.rename:SetPoint("RIGHT",-29,0)
            row.delete = skin:Button(row,"close",function() return book:RetentionDays()==0 and L["Permanently delete note"] or L["Delete note"] end,function() end)
            row.delete:SetPoint("RIGHT")
            self.rows[index] = row
        end
        row:SetPoint("TOPLEFT",0,-(index-1)*33)
        row.page=page
        row.label:SetText((page.open and "* " or "  ")..page.name)
        local percent=math.floor(#(page.body or "")/app.limits.noteBytes*100)
        row.percent=percent
        row.usage:SetText(tostring(percent).."%")
        self.noteMetricsMeasure:SetText(row.usage:GetText())
        local usageWidth=math.max(28,math.ceil(self.noteMetricsMeasure:GetStringWidth())+2)
        row.usage:SetWidth(usageWidth)
        row.label:SetWidth(math.max(1,row.open:GetWidth()-usageWidth-18))
        row.usage:SetTextColor(unpack(percent>=100 and {1,.4,.3} or percent>=90 and {1,.8,.3} or skin.colors.text))
        row.shared=book:IsShared(index); row.share.active=row.shared; skin:ButtonState(row.share)
        row.protect.icon:SetTexture("Interface\\AddOns\\"..app.addonName.."\\Media\\"..(page.readOnly and "locked" or "unlocked")..".tga")
        row.protect.tooltip=page.readOnly and L["Read-only. Click to allow editing."] or L["Editable. Click to protect this note."]
        row.protect.active=page.readOnly==true;skin:ButtonState(row.protect)
        row.protect:SetScript("OnClick",function()
            if self:CommitRename()==false then return end
            pageObject.readOnly=not pageObject.readOnly;book:BreakUndoGroup();GameTooltip:Hide();self:Refresh()
        end)
        skin:UpdateLimitButton(row.rename,not page.readOnly)
        row.share.icon:SetAlpha(row.shared and 1 or 0.45)
        row.share:SetScript("OnClick",function()
            if self:CommitRename()==false then return end
            book:SetShared(pageIndex,not book:IsShared(pageIndex))
            self.searchState=nil; GameTooltip:Hide(); self:Refresh()
        end)
        row.open:SetScript("OnClick",function() self:Select(pageIndex) end)
        row.rename:SetScript("OnClick",function() self:Rename(pageIndex) end)
        row.delete:SetScript("OnClick",function()
            local shared,days=book:IsShared(pageIndex),book:RetentionDays()
            if days==0 then
                StaticPopupDialogs.SIMPLENOTEPAD_DELETE.text=shared and L["Permanently delete this shared note for all characters?"] or L["Permanently delete this note?"]
            else
                StaticPopupDialogs.SIMPLENOTEPAD_DELETE.text=string.format(shared and L["Delete this shared note for all characters? You can restore it for %d days."] or L["Delete this note? You can restore it for %d days."],days)
            end
            StaticPopup_Show("SIMPLENOTEPAD_DELETE",nil,nil,pageObject)
        end)
        row:Show()
    end
    local contentHeight=math.max(1,#book.data.pages*33-1)
    self.listBody:SetHeight(contentHeight)
    local height=math.min(10*33-1,contentHeight)+16
    local gutter=#book.data.pages>10 and (skin.wow and 18 or 10) or 0
    self.picker:SetSize(394+gutter,height)
    self.listScroll:SetPoint("BOTTOMRIGHT",-8-gutter,8)
    self.listScroll:UpdateScrollBar()
end

-- Layout, saved bounds and open/minimize animation.
function view:Layout()
    if self.listPalette then self.listPalette:Hide() end
    if self.fontMenu then self.fontMenu:Hide() end
    if self.retentionMenu then self.retentionMenu:Hide() end
    local minimumInset=self.options.style ~= "flat" and 10 or 0
    local inset=skin.wow and 4 or 0
    local topInset=skin.wow and 4 or 0
    self.contentInset=inset
    self.content:ClearAllPoints()
    self.content:SetPoint("TOPLEFT",self.root,"TOPLEFT",inset,-topInset)
    self.content:SetPoint("BOTTOMRIGHT",self.root,"BOTTOMRIGHT",-inset,inset)
    local fontMinimum=self.options.noteFontSize>0 and HEADER_HEIGHT+TAB_HEIGHT+self.options.noteFontSize+24 or MIN_HEIGHT
    local minimum=math.max(MIN_HEIGHT,fontMinimum)+2*minimumInset+math.max(0,(self.metricsHeight or 18)-18)
    local minimumWidth=MIN_WIDTH+2*minimumInset
    app.platform:ResizeBounds(self.root,minimumWidth,minimum)
    if self.root:GetWidth()<minimumWidth then
        self.root:SetWidth(minimumWidth)
    end
    if self.root:GetHeight() < minimum then self.root:SetHeight(minimum) end
    if self.border then
        local native=skin:ForeverFrame(self.border,self.header)
        skin:ClassicFrame(self.border,skin.classic or skin.forever and not native)
        -- Extend the fill beneath the inner edge without leaving a dark gutter.
        local backingInset=2
        self.frameBackground:ClearAllPoints()
        self.frameBackground:SetPoint("TOPLEFT",backingInset,-2)
        self.frameBackground:SetPoint("BOTTOMRIGHT",-backingInset,backingInset)
    end
    local toolbarHeight = 5+(HEADER_HEIGHT-5)*self.headerProgress
    self.header:SetAlpha(self.headerProgress)
    show(self.header,self.headerProgress > 0.01)
    self.header:ClearAllPoints()
    self.header:SetPoint("TOPLEFT",0,HEADER_HEIGHT*(self.headerProgress-1))
    self.header:SetPoint("TOPRIGHT",0,HEADER_HEIGHT*(self.headerProgress-1))
    self.rail:ClearAllPoints()
    self.rail:SetPoint("TOPLEFT",0,-toolbarHeight); self.rail:SetPoint("TOPRIGHT",0,-toolbarHeight)
    self.rail:SetHeight(math.max(0.01,TAB_HEIGHT*self.headerProgress))
    self.rail:SetAlpha(self.headerProgress)
    show(self.rail,self.headerProgress > 0.01)
    show(self.reveal,self.options.autoHide)
    local width = self.root:GetWidth()-2*inset
    self:LayoutToolbar(width)
    self.tabScroll:SetWidth(math.max(1,width-28))
    if self.picker then self.picker:SetScale(self.options.scale) end
    if self.renamePanel then self.renamePanel:SetScale(self.options.scale) end
    if self.editorScroll then
        self.editorScroll:SetPoint("BOTTOMRIGHT",-24,20)
    end
    if self.editor then self.editor:SetWidth(math.max(1,self.editorScroll:GetWidth())) end
    self:UpdateNoteMetrics()
    if self.notice then
        local padding=self.content:GetHeight()<96 and -2 or -12
        self.notice:SetPoint("TOPLEFT",self.rail,"BOTTOMLEFT",15,padding)
        self.notice:SetPoint("TOPRIGHT",self.rail,"BOTTOMRIGHT",-15,padding)
    end
    if self.tabCanvas then self:Tabs() end
    skin:ResizeTextures()
    skin:ButtonState(self.autoButton)
    if self.LayoutSharing then self:LayoutSharing() end
    if self.settingsCard then self:LayoutSettings() end
end

function view:ApplyOpacity()
    self.root:SetAlpha(self.options.opacity*self.fade)
end

-- Indicate where typing goes without changing keyboard focus or auto-hide behavior.
function view:UpdateInputFocus(force)
    if not self.headerFill then return end
    local focused=not not (self.root:IsShown() and (
        self.mode=="note" and self.editor:HasFocus()
        or self.searchPanel:IsShown() and self.search:HasFocus()
        or self.renamePanel:IsShown() and self.rename:HasFocus()))
    if self.inputFocused==focused and not force then return end
    self.inputFocused=focused
    skin.inputFocused=focused
    if focused then self.root:RegisterEvent("GLOBAL_MOUSE_DOWN")
    else self.root:UnregisterEvent("GLOBAL_MOUSE_DOWN") end
    local toolbar=skin.colors.toolbar
    local shade=math.max(0.08,math.min(0.18,(toolbar[1]+toolbar[2]+toolbar[3])/3*0.55))
    if focused then shade=math.max(0.055,shade-0.025) end
    self.focusHeaderColor=self.focusHeaderColor or {}
    for index=1,3 do self.focusHeaderColor[index]=shade end
    local color=self.focusHeaderColor
    skin:Paint(self.headerFill,color)
    skin:Paint(self.revealFill,color)
    for _,button in ipairs(self.toolbarButtons or {}) do skin:ButtonState(button) end
end

-- Release typing to the world without stealing UI clicks or inventory link insertion.
function view:ReleaseWorldFocus()
    if not self.inputFocused or type(GetMouseFoci)~="function" then return end
    local regions=GetMouseFoci()
    if type(regions)~="table" then return end
    for _,region in ipairs(regions) do
        if region~=WorldFrame and region~=UIParent then return end
    end
    self.rename:ClearFocus()
    self.search:ClearFocus()
    self.editor:ClearFocus()
    self:UpdateInputFocus()
end

function view:ApplyLock()
    local unlocked = not self.options.locked
    self.root:StopMovingOrSizing()
    self.root:SetMovable(unlocked); self.root:SetResizable(unlocked)
    if self.badge then self.badge:StopMovingOrSizing(); self.badge:SetMovable(unlocked) end
    if self.grip then show(self.grip,unlocked) end
    if self.lockButton then self.lockButton.label:SetText(self.options.locked and L["On"] or L["Off"]) end
end

local function windowStrata(options)
    return options.showInForeground and "HIGH" or "LOW"
end

function view:ApplyWindowLayer()
    local strata=windowStrata(self.options)
    for _,frame in ipairs({self.root,self.picker,self.renamePanel,self.retentionMenu,self.badge,self.fontMenu}) do
        frame:SetFrameStrata(strata)
    end
end

function view:ApplyBadgeStyle()
    self.badge.icon:SetTexture(app.iconTexture)
    show(self.badge.icon,self.options.minimizedIcon)
    show(self.badge.label,not self.options.minimizedIcon)
    self.badgeStyleButton.label:SetText(self.options.minimizedIcon and L["Icon"] or "SNP")
end

function view:SaveBounds()
    self.root:StopMovingOrSizing()
    if self.animation then return end
    -- Save offsets in UIParent coordinates so scaling preserves the position.
    local scale = self.root:GetEffectiveScale()/UIParent:GetEffectiveScale()
    local x,y = self.root:GetCenter()
    local cx,cy = UIParent:GetCenter()
    self.options.x,self.options.y = x*scale-cx,y*scale-cy
    self.options.width=self.root:GetWidth()
    self.options.height=self.root:GetHeight()
end

function view:NoteScrollPosition(page)
    local saved=self.pendingNoteViewport
    if saved and saved.page==page and saved.body==page.body then return saved.scroll,saved.bottom,saved.range end
    if not self.root:IsShown() or (self.animation and not self.animation.opening) then
        saved=self.hiddenNoteViewport
        if saved and saved.page==page and saved.body==page.body then return saved.scroll,saved.bottom,saved.range end
    end
    local scroll,range=self.editorScroll:GetVerticalScroll(),self.editorScroll:VerticalRange()
    return scroll,range>0 and scroll>=range-.5,range
end

function view:RestoreNoteViewport()
    local saved=self.pendingNoteViewport
    if not saved then return end
    if self.mode~="note" or self.editorPage~=saved.page or book:Current()~=saved.page or saved.page.body~=saved.body then
        self.pendingNoteViewport=nil;return
    end
    local writing=self.writing;self.writing=true
    if saved.cursor then self.editor:SetCursorPosition(math.min(saved.cursor,#saved.body)) end
    local range=self.editorScroll:VerticalRange()
    local offset=saved.bottom and range or math.min(saved.scroll,range)
    if self.editorScroll:GetVerticalScroll()~=offset then self.editorScroll:SetVerticalScroll(offset) end
    self.editorScroll:UpdateScrollBar()
    self.writing=writing
    return range
end

function view:Animate(opening, minimized)
    if self.textPalette then self.textPalette:Hide() end
    if self.listPalette then self.listPalette:Hide() end
    if self:CommitRename() == false then return end
    if not opening and self.mode=="note" and self.editorPage==book:Current() then
        local page=book:Current()
        local scroll,bottom,range=self:NoteScrollPosition(page)
        self.hiddenNoteViewport={page=page,body=page.body,scroll=scroll,bottom=bottom,range=range,cursor=self.editor:GetCursorPosition()}
    end
    self.pendingNoteViewport=opening and (self.pendingNoteViewport or self.hiddenNoteViewport) or nil
    self:CloseSearch(); self.picker:Hide(); self.editor:ClearFocus()
    local homeX,homeY=self.options.x or 0,self.options.y or 0
    local homeScale=self.options.scale
    local miniScale=math.min(36/self.root:GetWidth(),36/self.root:GetHeight())
    local targetX,targetY,targetScale=homeX,homeY,homeScale
    if minimized then
        targetX=self.options.badgeX or homeX-self.root:GetWidth()*homeScale/2+18
        targetY=self.options.badgeY or homeY+self.root:GetHeight()*homeScale/2-18
        targetScale=miniScale
        self.badge:ClearAllPoints()
        self.badge:SetPoint("CENTER",UIParent,"CENTER",targetX,targetY)
    elseif not opening then targetScale=homeScale*0.88 end
    if opening then
        local wasMinimized=self.badge:IsShown()
        self.badge:Hide()
        if not self.root:IsShown() then
            self.fade=0; self:ApplyOpacity()
            if wasMinimized then
                local x,y=self.badge:GetCenter(); local cx,cy=UIParent:GetCenter()
                local badgeScale=self.badge:GetEffectiveScale()/UIParent:GetEffectiveScale()
                self.root:SetScale(miniScale); self.root:ClearAllPoints()
                self.root:SetPoint("CENTER",UIParent,"CENTER",(x*badgeScale-cx)/miniScale,(y*badgeScale-cy)/miniScale)
            else
                self.root:SetScale(homeScale*0.88)
                self.root:ClearAllPoints()
                self.root:SetPoint("CENTER",UIParent,"CENTER",homeX/(homeScale*0.88),homeY/(homeScale*0.88))
            end
        end
        self.root:Show()
        self:RestoreNoteViewport()
    end
    local scale=self.root:GetEffectiveScale()/UIParent:GetEffectiveScale()
    local x,y=self.root:GetCenter()
    local cx,cy=UIParent:GetCenter()
    self.animation = {
        opening=opening,minimized=minimized,start=self.fade,elapsed=0,
        startScale=scale,endScale=targetScale,
        startX=x*scale-cx,startY=y*scale-cy,endX=targetX,endY=targetY,
    }
    self.root:SetClampedToScreen(false)
end

function view:Tick(elapsed)
    local pending=self.pendingEditorRefresh
    if pending then
        self.pendingEditorRefresh=nil
        if self.mode=="note" and self.editorPage==pending.page and book:Current()==pending.page and pending.page.body==pending.body
            and not self.editor:HasFocus() and not self.searchPanel:IsShown() then
            self:PopulateEditor(pending.body,true)
            self.editorScroll:UpdateScrollChildRect()
        end
    end
    self:UpdateTabDrag(elapsed)
    if self.noticeTime then
        self.noticeTime = self.noticeTime-elapsed
        if self.noticeTime <= 0 then self.notice:Hide(); self.noticeTime = nil end
    end
    local hovering = (self.header:IsShown() and self.header:IsMouseOver())
        or (self.rail:IsShown() and self.rail:IsMouseOver()) or self.reveal:IsMouseOver()
    local focused = self.search:HasFocus() or self.rename:HasFocus()
    if hovering or focused or self.tabPress or self.picker:IsShown() or (self.textPalette and self.textPalette:IsShown()) or (self.listPalette and self.listPalette:IsShown()) or (self.retentionMenu and self.retentionMenu:IsShown()) or not self.options.autoHide then self.idle = 0
    else self.idle = (self.idle or 0)+elapsed end
    local target = self.options.autoHide and (self.idle or 0)>0.45 and 0 or 1
    if self.headerProgress ~= target then
        local amount = elapsed/0.2
        self.headerProgress = target == 1 and math.min(1,self.headerProgress+amount) or math.max(0,self.headerProgress-amount)
        self:Layout()
    end
    local range=self:RestoreNoteViewport()
    if range and not self.animation then
        local saved=self.pendingNoteViewport
        -- A resize can legitimately change the saved range. Allow several
        -- layout passes for a delayed range update before accepting the clamp.
        if saved.elapsed and saved.range and math.abs(range-saved.range)>.5 then
            saved.elapsed=saved.elapsed+math.min(elapsed,.04)
            if saved.elapsed>=.12 then self.pendingNoteViewport=nil end
        else self.pendingNoteViewport=nil end
    end
    if not self.animation then return end
    local animation = self.animation
    animation.elapsed = animation.elapsed+elapsed
    local progress = math.min(1,animation.elapsed/0.22)
    local eased=progress*progress*(3-2*progress)
    local destination = animation.opening and 1 or 0
    self.fade = animation.start+(destination-animation.start)*eased
    self:ApplyOpacity()
    local scale=animation.startScale+(animation.endScale-animation.startScale)*eased
    local x=animation.startX+(animation.endX-animation.startX)*eased
    local y=animation.startY+(animation.endY-animation.startY)*eased
    self.root:SetScale(scale)
    self.root:ClearAllPoints(); self.root:SetPoint("CENTER",UIParent,"CENTER",x/scale,y/scale)
    if progress == 1 then
        self.animation = nil
        self.root:SetClampedToScreen(true)
        if not animation.opening then
            self.root:Hide()
            show(self.badge,animation.minimized)
        end
    end
end

-- Toolbar, editor, dialogs and settings.
function view:CaptureColorSelection()
    if self.mode~="note" or not self.editor:HasFocus() then return end
    local editor=self.editor
    local text,cursor=editor:GetText(),editor:GetCursorPosition()
    local wasWriting=self.writing
    self.writing=true
    -- Empty Insert can be a native no-op. Replace with one temporary byte to
    -- identify the selection, then restore without recording or saving the probe.
    editor:Insert(" ")
    local first,length=editor:GetCursorPosition()-1,#text+1-#editor:GetText()
    editor:SetText(text); editor:SetCursorPosition(cursor)
    if length>0 then editor:HighlightText(first,first+length) end
    self.writing=wasWriting
    if length>0 then return {page=book:Current(),body=text,first=first,last=first+length} end
end

-- Observe native copy/paste, restoring colors only after an exact text match.
function view:CaptureClipboard(key)
    if self.mode~="note" or book:Current().readOnly or not self.editor:HasFocus() then return end
    local selection=self:CaptureColorSelection()
    if key=="C" or key=="X" then
        -- An empty selection does not replace the native clipboard.
        if selection then self.formattedClipboard=app.formatting:Clipboard(selection.body,selection.first,selection.last) end
    elseif key=="V" and self.formattedClipboard then
        local cursor=self.editor:GetCursorPosition()
        self.clipboardPaste={page=book:Current(),body=self.editor:GetText(),
            first=selection and selection.first or cursor,last=selection and selection.last or cursor,
            clip=self.formattedClipboard}
    end
end

function view:RestoreClipboardPaste(editor,before)
    local pending=self.clipboardPaste
    self.clipboardPaste=nil
    if not pending or pending.page~=book:Current() or pending.body~=before then return end
    local text,cursor=app.formatting:PasteClipboard(before,editor:GetText(),pending.first,pending.last,pending.clip)
    if not text then return end
    local wasWriting=self.writing;self.writing=true
    editor:SetText(text);editor:SetCursorPosition(cursor)
    self.writing=wasWriting
    book:BreakUndoGroup()
end

function view:ApplyTextColor()
    if book:Current().readOnly then return end
    local selection=self.colorSelection
    if self.mode~="note" or not selection or selection.page~=book:Current() or selection.body~=self.editor:GetText() then
        self.notice:SetText(L["Select text to apply a color."]); self.notice:Show(); self.noticeTime=2.2
        return
    end
    local text,first,last=app.formatting:Color(selection.body,selection.first,selection.last,self.options.textColor)
    if not first then return end
    self.writing=true; self.editor:SetText(text); self.editor:SetCursorPosition(last); self.writing=false
    if not app:CommitNoteInput(self.editor,true) then return end
    self.editor:SetFocus(); self.editor:HighlightText(first,last)
    self.colorSelection={page=book:Current(),body=text,first=first,last=last}
end

function view:ToggleBullet()
    if book:Current().readOnly then return end
    if self.mode~="note" then return end
    local editor=self.editor
    local text,cursor=editor:GetText(),editor:GetCursorPosition()
    local selection=self.listSelection
    if selection and (selection.page~=book:Current() or selection.body~=text) then return end
    local first,last=selection and selection.first or cursor,selection and selection.last or cursor
    local start,finish,added,mapped
    text,start,finish,added,mapped=app.formatting:List(text,first,last,self.options.listStyle)
    self.writing=true; editor:SetText(text); editor:SetCursorPosition(first<last and finish or mapped); self.writing=false
    if not app:CommitNoteInput(editor,true) then self.listSelection=nil;return end
    if added then
        self.options.automaticBullets=true
        self.bulletButton.label:SetText(L["On"])
    end
    editor:SetFocus()
    if first<last then editor:HighlightText(start,finish) end
    self.listSelection={page=book:Current(),body=text,first=first<last and start or mapped,last=first<last and finish or mapped}
end

function view:CaptureListSelection()
    local selection=self:CaptureColorSelection()
    if selection then return selection end
    local cursor=self.editor:GetCursorPosition()
    return {page=book:Current(),body=self.editor:GetText(),first=cursor,last=cursor}
end

function view:UpdateListStyle()
    local numbered=self.options.listStyle=="numbered"
    self.bulletToolbarButton.icon:SetTexture("Interface\\AddOns\\"..app.addonName.."\\Media\\"..(numbered and "numbered" or "bullet")..".tga")
    self.bulletToolbarButton.tooltip=(numbered and L["Numbered list"] or L["Bullet list"]).."\n"..L["Left-click to apply."].."\n|cffff4040"..L["Right-click to choose bullets or numbers."].."|r"
    for _,button in ipairs(self.listChoices) do
        button.active=button.listStyle==self.options.listStyle;skin:ButtonState(button)
    end
end

function view:BuildLists(header)
    local button=skin:Button(header,"bullet",nil,function(_,mouseButton)
        if self.mode~="note" or book:Current().readOnly then return end
        if mouseButton=="RightButton" then
            self.textPalette:Hide();show(self.listPalette,not self.listPalette:IsShown())
        else self.listPalette:Hide();self:ToggleBullet() end
    end)
    self.bulletToolbarButton=button
    button:RegisterForClicks("LeftButtonUp","RightButtonUp")
    button:HookScript("OnEnter",function()
        if self.editor:HasFocus() then self.listSelection=self:CaptureListSelection() end
    end)
    button:SetScript("OnMouseDown",function()
        if self.editor:HasFocus() or not self.listSelection then self.listSelection=self:CaptureListSelection() end
        self.pendingEditorRefresh=nil
    end)
    local palette=CreateFrame("Frame",nil,self.content)
    self.listPalette=palette
    palette:SetSize(72,36);palette:SetFrameLevel(header:GetFrameLevel()+30);palette:EnableMouse(true)
    skin:Fill(palette,skin.colors.rail);skin:Outline(palette)
    self.listChoices={}
    for index,style in ipairs({"bullet","numbered"}) do
        local choice=skin:Button(palette,style,index==1 and L["Bullet list"] or L["Numbered list"],function()
            self.options.listStyle=style;self:UpdateListStyle();palette:Hide()
        end,28)
        choice:SetHeight(26);choice:SetPoint("TOPLEFT",5+(index-1)*34,-5);choice.listStyle=style
        self.listChoices[index]=choice
    end
    self:UpdateListStyle();palette:Hide()
end

function view:BuildTextColors(header)
    local button=skin:Button(header,nil,L["Text color: left-click to apply, right-click for palette."],function(_,mouseButton)
        if self.mode~="note" then return end
        if mouseButton=="RightButton" then
            self.listPalette:Hide()
            show(self.textPalette,not self.textPalette:IsShown())
        else self.textPalette:Hide(); self:ApplyTextColor() end
    end,18,true)
    self.textColorButton=button; button:SetHeight(18); button:SetPoint("LEFT",208,0)
    button:RegisterForClicks("LeftButtonUp","RightButtonUp")
    button.fill:Hide()
    local glyph=skin:Label(button,"A"); glyph:SetPoint("CENTER",0,2)
    glyph:SetShadowOffset(0,0); glyph:SetShadowColor(0,0,0,0); button.glyph=glyph
    local stripe=button:CreateTexture(nil,"OVERLAY"); stripe:SetSize(14,2); stripe:SetPoint("BOTTOM",0,3)
    self.textColorStripe=stripe
    button:HookScript("OnEnter",function()
        self.colorSelection=self:CaptureColorSelection()
    end)
    button:SetScript("OnMouseDown",function()
        if self.editor:HasFocus() then self.colorSelection=self:CaptureColorSelection() end
        self.pendingEditorRefresh=nil
    end)
    local palette=CreateFrame("Frame",nil,self.content)
    self.textPalette=palette
    palette:SetSize(160,148); palette:SetPoint("TOPRIGHT",button,"BOTTOMRIGHT",0,-4)
    palette:SetFrameLevel(header:GetFrameLevel()+30); palette:EnableMouse(true)
    skin:Fill(palette,skin.colors.rail); skin:Outline(palette)
    skin:Label(palette,L["Text color"]):SetPoint("TOPLEFT",10,-9)
    self.textSwatches={}
    for index,hex in ipairs(app.formatting.palette) do
        local color={tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255}
        local swatch=skin:Button(palette,nil,nil,function()
            self.options.textColor=hex; self:UpdateTextColor(); palette:Hide()
            local selection=self.colorSelection
            if selection and self.mode=="note" and selection.page==book:Current() and selection.body==self.editor:GetText() then
                self:ApplyTextColor()
            end
        end,22)
        swatch:SetHeight(22); swatch:SetPoint("TOPLEFT",12+((index-1)%5)*28,-30-math.floor((index-1)/5)*28)
        local fill=swatch:CreateTexture(nil,"ARTWORK"); fill:SetPoint("TOPLEFT",3,-3); fill:SetPoint("BOTTOMRIGHT",-3,3)
        app.platform:Color(fill,color)
        swatch.selection=skin:Outline(swatch); swatch.hex=hex
        self.textSwatches[index]=swatch
    end
    self:UpdateTextColor(); palette:Hide()
end

function view:UpdateTextColor()
    local hex=self.options.textColor
    local color={tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255}
    app.platform:Color(self.textColorStripe,color)
    for _,swatch in ipairs(self.textSwatches) do
        for _,edge in ipairs(swatch.selection) do app.platform:Color(edge,skin.colors.text); show(edge,swatch.hex==hex) end
    end
end

-- Space all neighboring icons evenly and fit separator groups to the available width.
function view:LayoutToolbar(width)
    if not self.bulletToolbarButton then return end
    local navigation=self.options.showNoteNavigation
    local baseWidth=navigation and 204 or 156
    local gap=math.max(12,math.min(18,math.floor((width-98-baseWidth)/2)))
    local x=6
    local function place(button)
        if not button then return end
        button:ClearAllPoints(); button:SetPoint("LEFT",x,0); x=x+24
    end
    local function separator(index)
        x=x-6
        local line=self.toolbarSeparators[index]
        line:ClearAllPoints(); line:SetPoint("LEFT",x+gap/2,0)
        x=x+gap
    end
    show(self.previousButton,navigation); show(self.nextButton,navigation)
    place(self.listButton)
    if navigation then place(self.previousButton); place(self.nextButton) end
    place(self.undo); place(self.redo)
    separator(1); place(self.searchButton); place(self.shareButton)
    separator(2); place(self.textColorButton); place(self.bulletToolbarButton)
    local canvasWidth=x-6
    self.toolbarCanvas:SetWidth(canvasWidth)
    self.toolbarScroll:SetWidth(math.max(1,width-98))
    local range=math.max(0,canvasWidth-self.toolbarScroll:GetWidth())
    self.toolbarScroll:SetHorizontalScroll(math.min(range,self.toolbarScroll:GetHorizontalScroll()))
    if self.textPalette then
        self.textPalette:ClearAllPoints()
        if range>0 then self.textPalette:SetPoint("TOPRIGHT",self.content,"TOPRIGHT",0,-HEADER_HEIGHT)
        else self.textPalette:SetPoint("TOPRIGHT",self.textColorButton,"BOTTOMRIGHT",0,-4) end
    end
    if self.listPalette then
        self.listPalette:ClearAllPoints()
        if range>0 then self.listPalette:SetPoint("TOPRIGHT",self.content,"TOPRIGHT",0,-HEADER_HEIGHT)
        else self.listPalette:SetPoint("TOPRIGHT",self.bulletToolbarButton,"BOTTOMRIGHT",0,-4) end
    end
end

function view:BuildHeader()
    local header = CreateFrame("Frame",nil,self.content)
    self.header = header; header:SetHeight(HEADER_HEIGHT)
    header.focusOwner=self
    header:SetFrameLevel(self.root:GetFrameLevel()+10)
    -- Keep the native title material visible; focus changes its tint.
    self.headerFill=skin:Fill(header,skin.colors.toolbar,nil,nil,'header')
    header:EnableMouse(true); header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart",function()
        if not self.animation and not self.options.locked then self.root:StartMoving() end
    end)
    header:SetScript("OnDragStop",function() self:SaveBounds() end)
    self.toolbarScroll=CreateFrame("ScrollFrame",nil,header)
    self.toolbarScroll:SetFrameLevel(header:GetFrameLevel()+2)
    self.toolbarScroll:SetPoint("TOPLEFT"); self.toolbarScroll:SetHeight(HEADER_HEIGHT)
    self.toolbarCanvas=CreateFrame("Frame",nil,self.toolbarScroll)
    self.toolbarCanvas:SetFrameLevel(header:GetFrameLevel()+3)
    self.toolbarCanvas.focusOwner=self
    self.toolbarCanvas:SetSize(1,HEADER_HEIGHT)
    self.toolbarScroll:SetScrollChild(self.toolbarCanvas)
    self.toolbarScroll:EnableMouseWheel(true)
    self.toolbarScroll:SetScript("OnMouseWheel",function(frame,delta)
        local range=math.max(0,self.toolbarCanvas:GetWidth()-frame:GetWidth())
        frame:SetHorizontalScroll(math.max(0,math.min(range,frame:GetHorizontalScroll()-delta*48)))
    end)
    local tools=self.toolbarCanvas
    local function left(icon,tip,offset,callback)
        local button=skin:Button(tools,icon,tip,callback); button:SetPoint("LEFT",offset,0); return button
    end
    self.listButton=left("list",L["All notes"],6,function()
        if self.fontMenu then self.fontMenu:Hide() end
        if self.retentionMenu then self.retentionMenu:Hide() end
        self.listPalette:Hide();self.textPalette:Hide()
        self:CloseSearch(); self:List(); show(self.picker,not self.picker:IsShown())
    end)
    self.previousButton=left("previous",L["Previous note"],30,function() self:Select(book:Neighbor(-1)) end)
    self.nextButton=left("next",L["Next note"],54,function() self:Select(book:Neighbor(1)) end)
    self.searchButton = left("search",L["Search notes"],88,function() self:Search() end)
    if app.sharing then
        self.shareButton=left("link",L["Sharing: Send / receive notes"],110,function() self:Sharing() end)
        self.shareButton.iconColor={1,1,1}; skin:ButtonState(self.shareButton)
        self.shareCount=skin:Label(self.shareButton,"")
        self.shareCount:SetPoint("BOTTOMRIGHT",4,-4)
    end
    self.undo = left("undo",L["Undo (Ctrl+Z)"],148,function() self:RestoreEdit(-1) end)
    self.redo = left("redo",L["Redo (Ctrl+Y)"],170,function() self:RestoreEdit(1) end)
    self:BuildTextColors(tools)
    self:BuildLists(tools)
    self.bulletToolbarButton:SetPoint("LEFT",230,0)
    self.toolbarSeparators={}
    for _,offset in ipairs({78,138}) do
        local line=tools:CreateTexture(nil,"ARTWORK")
        line:SetSize(1,12); line:SetPoint("LEFT",offset,0); line:SetAlpha(0.15)
        app.platform:Color(line,skin.colors.text)
        self.toolbarSeparators[#self.toolbarSeparators+1]=line
    end
    local function right(icon,tip,offset,callback)
        local button = skin:Button(header,icon,tip,callback); button:SetPoint("RIGHT",offset,0); return button
    end
    right("close",L["Close"],-6,function() self:Animate(false,false) end)
    right("minimize",L["Minimize"],-30,function() self:Animate(false,true) end)
    right("settings",L["Settings"],-54,function() self:Settings() end)
    self.autoButton = right("autoHide",L["Auto-hide toolbar"],-78,function()
        self.options.autoHide = not self.options.autoHide
        self.autoButton.active = self.options.autoHide; self.idle = 0; self:Layout()
    end)
    self.autoButton.active = self.options.autoHide
    for _,button in ipairs(self.toolbarButtons or {}) do button:SetFrameLevel(header:GetFrameLevel()+4) end
    skin:Paint(self.autoButton.fill,self.options.autoHide and skin.colors.active or skin.colors.button)
    self.reveal = CreateFrame("Button",nil,self.content)
    self.reveal:SetPoint("TOPLEFT"); self.reveal:SetPoint("TOPRIGHT"); self.reveal:SetHeight(5)
    self.reveal:SetFrameLevel(header:GetFrameLevel()+3)
    self.revealFill=skin:Fill(self.reveal,skin.colors.border,nil,nil,'header')
    self.reveal:SetScript("OnEnter",function() self.idle = 0 end)
    self.reveal:SetScript("OnClick",function() self.options.autoHide=false; self.autoButton.active=false; self:Layout() end)
end

function view:BuildTabs()
    self.rail = CreateFrame("Frame",nil,self.content); self.rail:SetHeight(TAB_HEIGHT)
    skin:Fill(self.rail,skin.colors.tabIdle,nil,nil,'rail')
    local plus=skin:Button(self.rail,"plus",function()
        return skin:LimitTooltip(L["New note"],book:CanAdd())
    end,function() self:NewPage() end)
    plus:SetMotionScriptsWhileDisabled(true)
    self.newNoteButton=plus
    plus.iconColor=skin.colors.railText
    plus:SetPoint("RIGHT",-4,0)
    self.tabScroll=CreateFrame("ScrollFrame",nil,self.rail)
    self.tabScroll:SetPoint("TOPLEFT"); self.tabScroll:SetHeight(TAB_HEIGHT)
    self.tabCanvas=CreateFrame("Frame",nil,self.tabScroll); self.tabCanvas:SetSize(1,TAB_HEIGHT)
    self.tabScroll:SetScrollChild(self.tabCanvas); self.tabScroll:EnableMouseWheel(true)
    self.tabScroll:SetScript("OnMouseWheel",function(frame,delta)
        frame:SetHorizontalScroll(math.max(0,math.min(math.max(0,self.tabCanvas:GetWidth()-frame:GetWidth()),frame:GetHorizontalScroll()-delta*80)))
    end)
    self.settingsTab=skin:Button(self.tabCanvas,nil,nil,function() self:Settings() end)
    self.settingsTab:SetHeight(TAB_HEIGHT)
    local label=skin:Label(self.settingsTab,L["Settings"]); label:SetPoint("LEFT",8,0)
    self.settingsTab.label=label; label:SetJustifyH("LEFT")
    local close=skin:Button(self.settingsTab,"close",L["Close settings"],function()
        self.settingsOpen=false; self.mode="note"; self:Refresh()
    end,12)
    close:SetPoint("RIGHT",-6,0); close:SetHeight(12); self.settingsTab:Hide()
    close.icon:SetSize(10,10)
    self.settingsTab.close=close
end

function view:BuildEditor()
    self.editorScroll=skin:ScrollFrame(self.content)
    self.editorScroll:SetPoint("TOPLEFT",self.rail,"BOTTOMLEFT",8,-4)
    self.editorScroll:SetPoint("BOTTOMRIGHT",-24,20)
    local editor=CreateFrame("EditBox",nil,self.editorScroll)
    self.editor=editor; editor:SetMultiLine(true); editor:SetAutoFocus(false)
    self.noteMetrics=CreateFrame("Frame",nil,self.content)
    self.noteMetrics:SetPoint("BOTTOMLEFT",0,0); self.noteMetrics:SetPoint("BOTTOMRIGHT",0,0)
    self.noteMetrics:SetHeight(18); self.noteMetrics:EnableMouse(true)
    skin:Fill(self.noteMetrics,skin.colors.rail)
    self.noteMetricsLabel=skin:Label(self.noteMetrics,"")
    local face,size,flags=self.noteMetricsLabel:GetFont()
    self.noteMetricsLabel:SetFont(face,math.max(1,size-1),flags)
    self.noteMetricsMeasure=skin:Label(self.noteMetrics,""); self.noteMetricsMeasure:Hide()
    self.noteMetricsMeasure:SetFont(self.noteMetricsLabel:GetFont())
    self.noteMetricsLabel:SetPoint("LEFT",8,0); self.noteMetricsLabel:SetPoint("RIGHT",-8,0)
    self.noteMetricsLabel:SetWordWrap(false); self.noteMetricsLabel:SetJustifyH("CENTER"); self.noteMetricsLabel:SetJustifyV("MIDDLE")
    self.noteMetrics:SetScript("OnEnter",function(frame)
        GameTooltip:SetOwner(frame,"ANCHOR_TOP")
        GameTooltip:SetText(string.format(L["Lines: %d · Chars: %d/%d* · %d%%"],self.metricsLines or 0,
            self.metricsCharacters or 0,app.limits.noteBytes,math.floor(#book:Current().body/app.limits.noteBytes*100)))
        GameTooltip:AddLine(string.format(L["Up to %d characters per note. The limit is %d bytes; UTF-8 and formatting need additional space. Counts include formatting codes and explicit line breaks, not wrapped lines."],
            app.limits.noteBytes,app.limits.noteBytes),1,1,1,true)
        GameTooltip:Show()
    end)
    self.noteMetrics:SetScript("OnLeave",function() GameTooltip:Hide() end)
    self.noteMetrics:SetScript("OnHide",function(frame) if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end end)
    editor:SetFontObject("ChatFontNormal"); editor:SetTextColor(unpack(skin.colors.text))
    editor:SetTextInsets(4,4,4,4); app.platform:Hyperlinks(editor); editor:SetHeight(1)
    self.editorScroll:SetScrollChild(editor)
    self.editorScroll:EnableMouse(true)
    self.editorScroll:SetScript("OnScrollRangeChanged",function(frame)
        if self.writing or not self:RestoreNoteViewport() then frame:UpdateScrollBar() end
    end)
    local function useEditorViewport()
        self.pendingEditorRefresh=nil
        self.pendingNoteViewport=nil
    end
    local press,previousClick,forwardDelete
    local function clearWordClicks()
        press,previousClick=nil,nil
    end
    local function canSelectWord(frame,button)
        return button=="LeftButton" and self.mode=="note" and self.root:IsShown()
            and not book:Current().readOnly and not self.writing
            and not (IsModifierKeyDown and IsModifierKeyDown())
            and not (frame.IsInIMECompositionMode and frame:IsInIMECompositionMode())
    end
    self.editorScroll:HookScript("OnMouseWheel",useEditorViewport)
    self.editorScroll:HookScript("OnMouseWheel",clearWordClicks)
    self.editorScroll.bar.dragInput:HookScript("OnMouseDown",useEditorViewport)
    self.editorScroll.bar.dragInput:HookScript("OnMouseDown",clearWordClicks)
    editor:HookScript("OnEditFocusGained",useEditorViewport)
    editor:HookScript("OnEditFocusLost",clearWordClicks)
    editor:HookScript("OnEditFocusLost",function() forwardDelete=nil end)
    editor:HookScript("OnHide",clearWordClicks)
    editor:HookScript("OnHyperlinkClick",clearWordClicks)
    self.editorScroll:SetScript("OnMouseDown",function(_,button)
        clearWordClicks()
        if button ~= "LeftButton" then return end
        self:CloseSearch(); self.picker:Hide(); self:CommitRename()
        editor:SetFocus(); editor:SetCursorPosition(#editor:GetText())
    end)
    self.editorScroll:HookScript("OnSizeChanged",function(_,width) editor:SetWidth(math.max(1,width)) end)
    editor:SetScript("OnTextChanged",function(frame,userInput)
        clearWordClicks()
        if userInput~=false then app:CommitNoteInput(frame,false,forwardDelete) end
    end)
    editor:SetScript("OnMouseDown",function(frame,button)
        useEditorViewport()
        book:BreakUndoGroup()
        self.textPalette:Hide(); self.listPalette:Hide(); self.colorSelection=nil;self.listSelection=nil
        self:CloseSearch(); self.picker:Hide(); self:CommitRename()
        if canSelectWord(frame,button) then
            local x,y=GetCursorPosition()
            press={x=x,y=y,time=GetTime(),page=book:Current(),body=frame:GetText()}
        else
            clearWordClicks()
        end
    end)
    editor:SetScript("OnMouseUp",function(frame,button,inside)
        local click=press
        press=nil
        if not click or inside==false or not canSelectWord(frame,button) or not frame:HasFocus()
            or click.page~=book:Current() or click.body~=frame:GetText() then
            clearWordClicks()
            return
        end
        local x,y=GetCursorPosition()
        if math.abs(x-click.x)>5 or math.abs(y-click.y)>5 or GetTime()-click.time>0.35 then
            clearWordClicks()
            return
        end
        click.cursor=frame:GetCursorPosition()
        local lastClick=previousClick
        previousClick=click
        if lastClick and click.page==lastClick.page and click.body==lastClick.body
            and click.time-lastClick.time<=0.35 and math.abs(click.x-lastClick.x)<=5 and math.abs(click.y-lastClick.y)<=5 then
            local first,last=app.formatting:WordRange(click.body,click.cursor)
            if first and lastClick.cursor>=first and lastClick.cursor<=last then
                previousClick=nil
                frame:HighlightText(first,last)
            end
        end
    end)
    editor:SetScript("OnEscapePressed",function(frame)
        if self.listPalette:IsShown() then self.listPalette:Hide()
        elseif self.textPalette:IsShown() then self.textPalette:Hide() else frame:ClearFocus() end
    end)
    editor:SetScript("OnTabPressed",function(frame) frame:Insert("    "); app:CommitNoteInput(frame) end)
    editor:SetScript("OnKeyDown",function(frame,key)
        clearWordClicks()
        useEditorViewport()
        forwardDelete=key=="DELETE"
        if key=="LEFT" or key=="RIGHT" or key=="UP" or key=="DOWN" or key=="HOME" or key=="END" then book:BreakUndoGroup() end
        self.bulletEnter=(key=="ENTER" or key=="NUMPADENTER") and not IsControlKeyDown() and (frame:GetCursorPosition()+1) or nil
        self.clipboardPaste=nil
        if not IsControlKeyDown() then return end
        if key=="C" or key=="X" or key=="V" then self:CaptureClipboard(key)
        elseif key=="R" then
            self.colorSelection=self:CaptureColorSelection()
            self.textPalette:Hide(); self:ApplyTextColor()
        elseif key=="Z" then self:RestoreEdit(-1)
        elseif key=="Y" then self:RestoreEdit(1)
        elseif key=="F" then self:Search()
        elseif key=="N" then self:NewPage() end
    end)
    editor:SetScript("OnKeyUp",function(_,key)
        if key=="DELETE" then forwardDelete=nil end
        if key=="V" then self.clipboardPaste=nil end
        if key=="ENTER" or key=="NUMPADENTER" then self.bulletEnter=nil end
    end)
    editor:SetScript("OnCursorChanged",function(_,_,y,_,height)
        if self.writing or not self.root:IsShown() or (not self.revealSearchMatch and (self.animation or self.pendingNoteViewport or not editor:HasFocus())) then return end
        local top,position=-y,self.editorScroll:GetVerticalScroll()
        if top<position then self.editorScroll:SetVerticalScroll(math.max(0,top))
        elseif top+height>position+self.editorScroll:GetHeight() then
            self.editorScroll:SetVerticalScroll(math.max(0,top+height-self.editorScroll:GetHeight()))
        end
    end)
end

function view:BuildPopovers()
    self.picker=CreateFrame("Frame",nil,UIParent)
    self.picker:SetPoint("TOPLEFT",self.listButton,"BOTTOMLEFT",0,-4); self.picker:SetSize(394,240)
    self.picker:SetFrameStrata(windowStrata(self.options)); self.picker:SetClampedToScreen(true)
    self.picker:SetFrameLevel(self.header:GetFrameLevel()+60); self.picker:EnableMouse(true)
    self.listShade=CreateFrame("Button",nil,self.root)
    self.listShade:SetAllPoints(self.root)
    self.listShade:SetFrameLevel(self.picker:GetFrameLevel()-1)
    self.listShade:EnableMouse(true)
    local shade=self.listShade:CreateTexture(nil,"BACKGROUND")
    shade:SetAllPoints(self.listShade);shade:SetColorTexture(0,0,0,0.55)
    self.listShade:SetScript("OnClick",function() self.picker:Hide() end)
    self.listShade:Hide()
    skin:Fill(self.picker,skin.colors.rail)
    self.pickerOutline=skin:Outline(self.picker); self.picker:Hide()
    self.picker:SetScript("OnShow",function() self.listShade:Show();self.listButton.active=true;skin:ButtonState(self.listButton) end)
    self.picker:SetScript("OnHide",function() self.listShade:Hide();self.listButton.active=false;skin:ButtonState(self.listButton) end)
    local scroll=skin:ScrollFrame(self.picker)
    self.listScroll=scroll
    scroll:SetPoint("TOPLEFT",8,-8); scroll:SetPoint("BOTTOMRIGHT",-8,8)
    self.listBody=CreateFrame("Frame",nil,scroll); self.listBody:SetSize(378,1); scroll:SetScrollChild(self.listBody)
    scroll.contentHeight=function() return self.listBody:GetHeight() end
    self.searchPanel=CreateFrame("Frame",nil,self.header)
    self.searchPanel:SetPoint("TOPLEFT",self.searchButton,"BOTTOMLEFT",0,-8)
    self.searchPanel:SetSize(235,40); self.searchPanel:SetFrameLevel(self.header:GetFrameLevel()+30)
    self.searchPanel:EnableMouse(true); skin:Fill(self.searchPanel,skin.colors.tab)
    self.search=CreateFrame("EditBox",nil,self.searchPanel)
    self.search:SetPoint("TOPLEFT",8,-7); self.search:SetPoint("BOTTOMRIGHT",-8,7)
    self.search:SetAutoFocus(false); self.search:SetFontObject("ChatFontNormal")
    self.search:SetTextColor(unpack(skin.colors.text)); self.search:SetTextInsets(5,5,0,0)
    skin:Fill(self.search,skin.colors.hover)
    self.searchBorder=skin:Outline(self.search)
    self.search:SetScript("OnEnterPressed",function() self:Find() end)
    self.search:SetScript("OnEscapePressed",function() self:CloseSearch() end)
    self.searchPanel:Hide()
    self.renamePanel=CreateFrame("Frame",nil,UIParent)
    self.renamePanel:SetFrameStrata(windowStrata(self.options));self.renamePanel:SetClampedToScreen(true)
    self.renamePanel:SetPoint("CENTER",self.content,"CENTER"); self.renamePanel:SetSize(280,125)
    self.renamePanel:SetFrameLevel(self.picker:GetFrameLevel()+10); self.renamePanel:EnableMouse(true)
    skin:Fill(self.renamePanel,skin.colors.toolbar)
    local label=skin:Label(self.renamePanel,L["Rename note (Enter to save)"]); label:SetPoint("TOPLEFT",12,-12)
    self.renameTitle=label
    label:SetWidth(256); label:SetHeight(28); label:SetJustifyH("LEFT")
    self.rename=CreateFrame("EditBox",nil,self.renamePanel)
    self.rename:SetPoint("TOPLEFT",12,-46); self.rename:SetPoint("TOPRIGHT",-12,-46); self.rename:SetHeight(26)
    self.rename:SetAutoFocus(false); self.rename:SetFontObject("ChatFontNormal")
    self.rename:SetTextColor(unpack(skin.colors.text)); self.rename:SetTextInsets(5,5,0,0)
    skin:Fill(self.rename,skin.colors.button)
    self.rename:SetScript("OnEnterPressed",function() self:CommitRename(); self:Refresh() end)
    self.rename:SetScript("OnEscapePressed",function() self:CommitRename(true); self:Refresh() end)
    self.rename:SetScript("OnEditFocusLost",function()
        if not self.creatingNew then self:CommitRename(); self:Refresh() end
    end)
    local save=skin:Button(self.renamePanel,nil,nil,function() self:CommitRename(); self:Refresh() end,118)
    save:SetPoint("BOTTOMLEFT",12,12)
    skin:Label(save,L["Save"]):SetPoint("CENTER")
    local cancel=skin:Button(self.renamePanel,nil,nil,function() self:CommitRename(true); self:Refresh() end,118)
    cancel:SetPoint("BOTTOMRIGHT",-12,12)
    skin:Label(cancel,L["Cancel"]):SetPoint("CENTER")
    self.renamePanel:Hide()
    self.notice=skin:Label(self.content,"")
    self.notice:SetPoint("TOPLEFT",self.rail,"BOTTOMLEFT",15,-12)
    self.notice:SetPoint("TOPRIGHT",self.rail,"BOTTOMRIGHT",-15,-12)
    self.notice:SetWordWrap(true); self.notice:SetJustifyH("RIGHT"); self.notice:Hide()
end

local function colorHex(color)
    return string.format("#%02X%02X%02X",math.floor(color[1]*255+0.5),math.floor(color[2]*255+0.5),math.floor(color[3]*255+0.5))
end

function view:UpdateRecoveryControls()
    if self.restoreDeletedButton then skin:UpdateLimitButton(self.restoreDeletedButton,book:DeletedCount()>0) end
end

function view:UpdateSettings()
    if not self.settingsRows then return end
    self:UpdateRecoveryControls()
    for _,row in ipairs(self.settingsRows) do
        row.button.label:SetText(row.value())
        if row.button.colorPreview then
            app.platform:Color(row.button.colorPreview,row.button.previewColor)
        end
    end
    self:LayoutSettings()
end

function view:LayoutSettings()
    if not self.settingsCard or self.settingsLayout then return end
    self.settingsLayout=true
    local margin=self.content:GetWidth()<360 and 8 or 24
    local vertical=self.preferences:GetHeight()<80 and 4 or 16
    self.settingsScroll:ClearAllPoints()
    self.settingsScroll:SetPoint("TOPLEFT",margin,-vertical)
    self.settingsScroll:SetPoint("BOTTOMRIGHT",-margin-16,vertical)
    local width=math.max(1,math.min(260,self.settingsScroll:GetWidth()))
    self.settingsCard:SetWidth(width)
    local y=0
    if self.settingsTopHeader then
        self.settingsTopHeader:SetWidth(width);self.settingsTopHeader:SetHeight(0)
        local headerHeight=math.ceil(self.settingsTopHeader:GetStringHeight())
        self.settingsTopHeader:SetHeight(headerHeight);self.settingsTopHeader:ClearAllPoints();self.settingsTopHeader:SetPoint("TOPLEFT",0,-y)
        y=y+headerHeight+(self.settingsTopHeader and 16 or 8)
    end
    for _,entry in ipairs(self.settingsSliders) do
        -- Measure outside the constrained label so repeated layouts cannot shrink clipped values.
        self.settingsMeasure:SetFont(entry.amount:GetFont())
        self.settingsMeasure:SetText(entry.amount:GetText())
        local amountWidth=math.ceil(self.settingsMeasure:GetStringWidth())+4
        entry.amount:SetWidth(amountWidth);entry.amount:SetHeight(math.ceil(entry.amount:GetStringHeight()))
        entry.caption:SetWidth(math.max(1,width-amountWidth-8));entry.caption:SetHeight(0)
        local height=math.ceil(entry.caption:GetStringHeight())
        entry.caption:SetHeight(height);entry.caption:ClearAllPoints();entry.caption:SetPoint("TOPLEFT",0,-y)
        entry.amount:ClearAllPoints();entry.amount:SetPoint("TOPRIGHT",0,-y)
        entry.control:ClearAllPoints();entry.control:SetPoint("TOPLEFT",0,-y-height-8)
        entry.control:SetPoint("TOPRIGHT",0,-y-height-8);entry.control:SetHeight(12)
        y=y+height+38
    end
    local buttonWidth=64
    for _,row in ipairs(self.settingsRows) do
        local text=row.button.label:GetText()
        row.button.label:SetWidth(0)
        for _,value in ipairs(row.values or {text}) do
            row.button.label:SetText(value)
            buttonWidth=math.max(buttonWidth,math.ceil(row.button.label:GetStringWidth())+20)
        end
        row.button.label:SetText(text)
    end
    buttonWidth=math.min(width,math.ceil(buttonWidth*1.1))
    for _,row in ipairs(self.settingsRows) do
        if row.separator then
            row.separator:ClearAllPoints();row.separator:SetPoint("TOPLEFT",0,-y-4)
            row.separator:SetPoint("TOPRIGHT",0,-y-4);row.separator:SetHeight(1)
            app.platform:Color(row.separator,skin.colors.border)
            y=y+16
        end
        if row.header then
            row.header:SetWidth(width);row.header:SetHeight(0)
            local headerHeight=math.ceil(row.header:GetStringHeight())
            row.header:SetHeight(headerHeight);row.header:ClearAllPoints();row.header:SetPoint("TOPLEFT",0,-y)
            y=y+headerHeight+8
        end
        row.button.label:SetWidth(math.max(1,buttonWidth-16));row.button.label:SetHeight(0)
        local buttonTextHeight=math.ceil(row.button.label:GetStringHeight())
        row.button.label:SetHeight(buttonTextHeight)
        local buttonHeight=math.max(28,buttonTextHeight+10)
        row.button:SetSize(buttonWidth,buttonHeight)
        local stacked=width<buttonWidth+70
        row.caption:SetWidth(math.max(1,stacked and width or width-buttonWidth-10));row.caption:SetHeight(0)
        local labelHeight=math.ceil(row.caption:GetStringHeight())
        local height=stacked and labelHeight+buttonHeight+6 or math.max(buttonHeight,labelHeight+8)
        row.caption:SetHeight(labelHeight);row.caption:ClearAllPoints()
        row.caption:SetPoint("TOPLEFT",0,-y-(stacked and 0 or (height-labelHeight)/2))
        row.button:ClearAllPoints();row.button:SetPoint("TOPRIGHT",0,-y-(stacked and labelHeight+6 or (height-buttonHeight)/2))
        row.top,row.height=y,height
        y=y+height+8
    end
    local about=self.settingsAbout
    about:SetWidth(width);about:SetHeight(0);about:ClearAllPoints();about:SetPoint("TOPLEFT",0,-y-8)
    local aboutHeight=math.ceil(about:GetStringHeight());about:SetHeight(aboutHeight)
    y=y+aboutHeight+24
    if self.devResetButton then
        self.devResetButton:ClearAllPoints();self.devResetButton:SetPoint("TOPLEFT",0,-y)
        self.devResetButton:SetWidth(width);y=y+40
    end
    self.settingsCard:SetHeight(y+8)
    self.settingsScroll:SetVerticalScroll(math.min(self.settingsScroll:GetVerticalScroll(),math.max(0,y+8-self.settingsScroll:GetHeight())))
    self.settingsScroll:UpdateScrollBar()
    self.settingsLayout=false
end

function view:BuildSettings()
    self.preferences=CreateFrame("Frame",nil,self.content)
    self.preferences:SetPoint("TOPLEFT",self.rail,"BOTTOMLEFT",0,0); self.preferences:SetPoint("BOTTOMRIGHT")
    local settingsScroll=skin:ScrollFrame(self.preferences)
    self.settingsScroll=settingsScroll
    settingsScroll:SetPoint("TOPLEFT",24,-16); settingsScroll:SetPoint("BOTTOMRIGHT",-30,16)
    local card=CreateFrame("Frame",nil,settingsScroll); card:SetSize(260,505)
    self.settingsCard=card
    self.settingsRows={};self.settingsSliders={}
    self.settingsMeasure=skin:Label(card,"");self.settingsMeasure:Hide()
    card.settingsCard=true
    settingsScroll:SetScrollChild(card)
    self.settingsTopHeader=skin:Label(card,uppercaseHeading(L["Appearance"]),"accent")
    self.settingsTopHeader:SetJustifyH("LEFT");self.settingsTopHeader:SetWordWrap(true);self.settingsTopHeader:SetNonSpaceWrap(true)
    local function slider(caption,value,low,high,offset,callback)
        local label=skin:Label(card,caption); label:SetPoint("TOPLEFT",0,offset)
        label:SetJustifyH("LEFT");label:SetWordWrap(true);label:SetNonSpaceWrap(true)
        local amount=skin:Label(card,""); amount:SetPoint("TOPRIGHT",0,offset)
        amount:SetWordWrap(false);amount:SetJustifyH("RIGHT")
        local range=CreateFrame("Slider",nil,card)
        range:SetOrientation("HORIZONTAL"); range:SetPoint("TOPLEFT",0,offset-22); range:SetSize(260,12)
        skin:Fill(range,skin.colors.hover)
        range:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
        range:GetThumbTexture():SetSize(8,16); range:GetThumbTexture():SetVertexColor(unpack(skin.colors.blue))
        range:SetMinMaxValues(low,high); range:SetValueStep(0.01); app.platform:Slider(range)
        range:SetValue(value); amount:SetText(math.floor(value*100+0.5).."%")
        range:SetScript("OnValueChanged",function(_,number)
            amount:SetText(math.floor(number*100+0.5).."%"); callback(number)
            self:LayoutSettings()
        end)
        self.settingsSliders[#self.settingsSliders+1]={caption=label,amount=amount,control=range}
        return range
    end
    self.opacitySlider=slider(L["Window opacity"],self.options.opacity,0.1,1,-35,function(value)
        self.options.opacity=value; self:ApplyOpacity()
    end)
    self.scaleSlider=slider(L["Window scale"],self.options.scale,0.65,1.5,-90,function(value)
        local cx,cy=UIParent:GetCenter()
        local oldScale=self.root:GetEffectiveScale()/UIParent:GetEffectiveScale()
        local x,y=self.root:GetCenter(); self.options.x,self.options.y=x*oldScale-cx,y*oldScale-cy
        self.options.scale=value; self.root:SetScale(value)
        self.root:ClearAllPoints(); self.root:SetPoint("CENTER",UIParent,"CENTER",self.options.x/value,self.options.y/value)
    end)
    local settingTips={
        [L["Minimap icon"]]=L["Show or hide the minimap button."],
        [L["Minimized button"]]=L["Choose how the button looks when you minimize the window."],
        [L["Window lock"]]=L["Prevent moving and resizing the window."],
        [L["Show in foreground"]]=L["Bring the notepad a little further forward so other windows are less likely to cover it."],
        [L["Open on startup"]]=L["Automatically open SimpleNotepad when you start or reload the game."],
        [L["Style"]]=L["Switch between Modern, Classic and Forever theme."],
        [L["Background color"]]=L["Change this style's background color."],
        [L["Accent color"]]=L["Change this style's highlight color."],
        [L["Automatic lists"]]=L["Continue bullet or numbered lists when pressing Enter."],
        [L["Previous/next buttons"]]=L["Show buttons for the previous and next note."],
        [L["Note Footer"]]=L["Show a bar at the bottom with information such as line count and storage usage."],
        [L["Appearance"]]=L["Reset styles and colors without changing notes."],
        [L["Keep deleted notes"]]=L["Choose how long deleted notes can be restored."],
        [L["Deleted notes"]]=L["Restores deleted notes for this character and shared notes."],
        [L["Font"]]=L["Choose the font for note text."],
        [L["Font size"]]=L["Choose the font size for note text."],
    }
    local function setting(caption,value,callback,values)
        local label=skin:Label(card,caption)
        label:SetJustifyH("LEFT");label:SetWordWrap(true);label:SetNonSpaceWrap(true)
        local button=skin:Button(card,nil,settingTips[caption],function()
            if self.fontMenu then self.fontMenu:Hide() end
            callback();self:UpdateSettings()
        end,64)
        button.label=skin:Label(button,"");button.label:SetPoint("CENTER");button.label:SetJustifyH("CENTER")
        button.label:SetWordWrap(true);button.label:SetNonSpaceWrap(true)
        self.settingsRows[#self.settingsRows+1]={caption=label,button=button,value=value,values=values}
        return button
    end
    local toggles={L["On"],L["Off"]}
    self.minimapButton=setting(L["Minimap icon"],function() return self.options.minimap and L["On"] or L["Off"] end,function()
        self.options.minimap=not self.options.minimap
        app:UpdateLaunchers()
    end,toggles)
    self.badgeStyleButton=setting(L["Minimized button"],function() return self.options.minimizedIcon and L["Icon"] or "SNP" end,function()
        self.options.minimizedIcon=not self.options.minimizedIcon; self:ApplyBadgeStyle()
    end,{L["Icon"],"SNP"})
    self.lockButton=setting(L["Window lock"],function() return self.options.locked and L["On"] or L["Off"] end,function()
        self.options.locked=not self.options.locked; self:ApplyLock()
    end,toggles)
    self.styleButton=setting(L["Style"],function() return self.options.style=="forever" and "Forever" or self.options.style=="wow" and "Classic" or L["Modern"] end,function()
        if ColorPickerFrame and ColorPickerFrame:IsShown() then ColorPickerFrame:Hide() end
        self.options.style=self.options.style=="flat" and "wow" or self.options.style=="wow" and "forever" or "flat"
        self:ApplyStyle()
    end,{"Classic","Forever",L["Modern"]})
    self.backgroundButton=setting(L["Background color"],function() return colorHex(skin.colors.editor) end,function() self:ChooseColor("backgroundColor",skin.colors.editor) end)
    self.accentButton=setting(L["Accent color"],function() return colorHex(skin.colors.blue) end,function() self:ChooseColor("accentColor",skin.colors.blue) end)
    local function colorPreview(button,color)
        local stripe=button:CreateTexture(nil,"OVERLAY")
        stripe:SetPoint("TOPLEFT",button,"TOPLEFT",0,0)
        stripe:SetPoint("BOTTOMLEFT",button,"BOTTOMLEFT",0,0)
        stripe:SetWidth(4)
        button.colorPreview,button.previewColor=stripe,color
    end
    colorPreview(self.backgroundButton,skin.colors.editor)
    colorPreview(self.accentButton,skin.colors.blue)
    self.bulletButton=setting(L["Automatic lists"],function() return self.options.automaticBullets and L["On"] or L["Off"] end,function()
        self.options.automaticBullets=not self.options.automaticBullets
    end,toggles)
    self.navigationButton=setting(L["Previous/next buttons"],function() return self.options.showNoteNavigation and L["On"] or L["Off"] end,function()
        self.options.showNoteNavigation=not self.options.showNoteNavigation
        self:Layout()
    end,toggles)
    self.metricsButton=setting(L["Note Footer"],function() return self.options.showNoteMetrics and L["On"] or L["Off"] end,function()
        self.options.showNoteMetrics=not self.options.showNoteMetrics;self:Layout()
    end,toggles)
    self.resetAppearanceButton=setting(L["Appearance"],function() return L["Reset"] end,function()
        StaticPopup_Show("SIMPLENOTEPAD_RESET_APPEARANCE")
    end,{L["Reset"]})
    self.resetAppearanceButton.warning=true;skin:ButtonState(self.resetAppearanceButton)
    local periods={string.format(L["%d days"],0),string.format(L["%d days"],7),string.format(L["%d days"],30)}
    self.retentionButton=setting(L["Keep deleted notes"],function() return string.format(L["%d days"],book:RetentionDays()) end,function()
        if self.fontMenu then self.fontMenu:Hide() end
        self.retentionMenu:SetScale(self.options.scale)
        show(self.retentionMenu,not self.retentionMenu:IsShown())
    end,periods)
    local menu=CreateFrame("Frame",nil,UIParent)
    self.retentionMenu=menu;self.retentionChoices={}
    menu:SetFrameStrata(windowStrata(self.options));menu:SetFrameLevel(self.header:GetFrameLevel()+50)
    menu:SetPoint("TOPRIGHT",self.retentionButton,"BOTTOMRIGHT",0,-4)
    menu:SetSize(100,92);menu:SetClampedToScreen(true);menu:EnableMouse(true)
    skin:Fill(menu,skin.colors.rail);skin:Outline(menu);menu:Hide()
    for index,days in ipairs({0,7,30}) do
        local value=days
        local tip=value==0 and L["Delete notes permanently without a recovery copy."] or string.format(L["Keep deleted notes recoverable for %d days."],value)
        local choice=skin:Button(menu,nil,tip,function()
            menu:Hide()
            if value<book:RetentionDays() then StaticPopup_Show("SIMPLENOTEPAD_RETENTION",nil,nil,value)
            else book:SetRetentionDays(value) end
            self:UpdateSettings()
        end,92)
        choice:SetPoint("TOPLEFT",4,-4-(index-1)*28)
        choice.label=skin:Label(choice,periods[index]);choice.label:SetPoint("CENTER")
        self.retentionChoices[value]=choice
    end
    self.restoreDeletedButton=setting(L["Deleted notes"],function() return L["Restore all"] end,function()
        menu:Hide()
        if book:DeletedCount()>0 then StaticPopup_Show("SIMPLENOTEPAD_RESTORE") end
    end,{L["Restore all"]})
    self.fontButton=setting(L["Font"],function() return self.options.noteFont~="" and self.options.noteFont or L["Default"] end,function()
        self:ShowFontMenu(false)
    end)
    self.fontSizeButton=setting(L["Font size"],function() return string.format("%.0f",self.options.noteFontSize>0 and self.options.noteFontSize or app.fonts.defaultSize) end,function()
        self:ShowFontMenu(true)
    end,{"32"})
    self.windowLayerButton=setting(L["Show in foreground"],function()
        return self.options.showInForeground and L["On"] or L["Off"]
    end,function()
        self.options.showInForeground=not self.options.showInForeground
        self:ApplyWindowLayer()
    end,toggles)
    self.openOnLoginButton=setting(L["Open on startup"],function()
        return self.options.openOnLogin and L["On"] or L["Off"]
    end,function()
        self.options.openOnLogin=not self.options.openOnLogin
    end,toggles)
    local rows={}
    for _,row in ipairs(self.settingsRows)do rows[row.button]=row end
    local groups={
        {self.styleButton,self.backgroundButton,self.accentButton},
        {self.fontButton,self.fontSizeButton,self.bulletButton},
        {self.lockButton,self.minimapButton,self.badgeStyleButton,self.navigationButton,self.metricsButton,self.windowLayerButton,self.openOnLoginButton},
        {self.retentionButton,self.restoreDeletedButton},
        {self.resetAppearanceButton},
    }
    local groupHeaders={nil,uppercaseHeading(L["Editor"]),uppercaseHeading(L["Window"]),uppercaseHeading(L["Recovery"]),uppercaseHeading(L["Reset"])}
    self.settingsRows={}
    for index,group in ipairs(groups)do
        for position,button in ipairs(group)do
            local row=rows[button]
            if index>1 and position==1 then
                row.separator=card:CreateTexture(nil,"ARTWORK")
                row.header=skin:Label(card,groupHeaders[index],"accent")
                row.header:SetJustifyH("LEFT");row.header:SetWordWrap(true);row.header:SetNonSpaceWrap(true)
            end
            self.settingsRows[#self.settingsRows+1]=row
        end
    end
    local about=skin:Label(card,"SimpleNotepad "..app.version.." "..string.format(L["by %s"],"sAks"),true)
    self.settingsAbout=about;about:SetJustifyH("CENTER");about:SetWordWrap(true);about:SetNonSpaceWrap(true)
    settingsScroll:HookScript("OnSizeChanged",function() self:LayoutSettings() end)
    self:UpdateSettings()
    self.preferences:Hide()
end

function view:ShowFontMenu(size)
    if self.fontMenu then self.fontMenu:Hide() end
    local menu=self.fontMenu
    if not menu then
        menu=CreateFrame("Frame",nil,UIParent);self.fontMenu=menu
        menu:SetFrameStrata(windowStrata(self.options));menu:SetFrameLevel(self.header:GetFrameLevel()+50)
        menu:SetClampedToScreen(true);menu:EnableMouse(true)
        skin:Fill(menu,skin.colors.rail);skin:Outline(menu)
        menu.scroll=skin:ScrollFrame(menu)
        menu.scroll:SetPoint("TOPLEFT",4,-4);menu.scroll:SetPoint("BOTTOMRIGHT",-20,4)
        menu.body=CreateFrame("Frame",nil,menu.scroll);menu.scroll:SetScrollChild(menu.body)
        menu.buttons={}
    end
    self.retentionMenu:Hide()
    menu:ClearAllPoints();menu:SetPoint("TOPRIGHT",size and self.fontSizeButton or self.fontButton,"BOTTOMRIGHT",0,-4)
    menu:SetScale(self.options.scale)
    local values=size and {0} or app.fonts:Names()
    if size then for value=8,32 do values[#values+1]=value end end
    local width=size and 100 or math.min(280,math.max(140,self.root:GetWidth()-20))
    local offset=0
    menu.body:SetWidth(width-24)
    for _,button in ipairs(menu.buttons) do button:Hide() end
    for index,value in ipairs(values) do
        local button=menu.buttons[index]
        if not button then
            button=skin:Button(menu.body,nil,nil,function(control)
                self.options[control.sizeChoice and "noteFontSize" or "noteFont"]=control.value
                menu:Hide();GameTooltip:Hide();app.fonts:Apply(self);self:UpdateSettings()
            end)
            button.label=skin:Label(button,"");button.label:SetPoint("LEFT",6,0);button.label:SetJustifyH("LEFT")
            button.baseFont={button.label:GetFont()}
            button.baseFont[3]=button.baseFont[3] or ""
            button.label:SetWordWrap(true);button.label:SetNonSpaceWrap(true)
            menu.buttons[index]=button
        end
        local label=(value=="" or value==0) and L["Default"] or tostring(value)
        button.value,button.sizeChoice,button.tooltip=value,size,label
        if size then button.label:SetFont(unpack(button.baseFont))
        else app.fonts:Preview(button.label,value,button.baseFont[2],button.baseFont[3]) end
        button.label:SetText(label);button.label:SetWidth(width-40)
        button.label:SetHeight(0)
        local height=math.max(28,math.ceil(button.label:GetStringHeight())+8)
        button.label:SetHeight(height-8)
        button:ClearAllPoints();button:SetPoint("TOPLEFT",0,-offset);button:SetSize(width-24,height);button:Show()
        offset=offset+height+2
    end
    menu.body:SetHeight(offset);menu:SetSize(width,math.min(240,offset)+8)
    menu.scroll:SetVerticalScroll(0);menu.scroll:UpdateScrollBar();menu:Show()
end

function view:ChooseColor(key, fallback)
    local profile=book:StyleColors()
    local original=profile[key]
    local color=original or fallback
    app.platform:ChooseColor(color,function(r,g,b)
        profile[key]={r,g,b}; self:ApplyStyle()
    end,function()
        profile[key]=original; self:ApplyStyle()
    end)
end

function view:ApplyStyle()
    skin:Configure(self.options)
    if self.textColorStripe then self:UpdateTextColor() end
    for _,line in ipairs(self.toolbarSeparators or {}) do app.platform:Color(line,skin.colors.text) end
    if self.shareCount then self.shareCount:SetTextColor(unpack(skin.colors.blue)) end
    self:UpdateSettings()
    if self.editor then self.editor:SetTextColor(unpack(skin.colors.text)) end
    if self.preview then self.preview:SetTextColor(unpack(skin.colors.text)) end
    if self.search then self.search:SetTextColor(unpack(skin.colors.text)) end
    if self.rename then self.rename:SetTextColor(unpack(skin.colors.text)) end
    if self.opacitySlider then self.opacitySlider:GetThumbTexture():SetVertexColor(unpack(skin.colors.blue)) end
    if self.scaleSlider then self.scaleSlider:GetThumbTexture():SetVertexColor(unpack(skin.colors.blue)) end
    if self.autoButton then skin:Paint(self.autoButton.fill,self.options.autoHide and skin.colors.active or skin.colors.button) end
    if self.root then
        if not self.frameBackground then
            self.frameBackground=self.root:CreateTexture(nil,"BACKGROUND",nil,-2)
        end
        -- Fill the frame's inner margin as well as the inset content area.
        app.platform:Color(self.frameBackground,skin.colors.editor)
        self.frameBackground:SetShown(skin.wow)
        if not self.border then
            self.border=CreateFrame("Frame",nil,self.root,BackdropTemplateMixin and "BackdropTemplate" or nil)
            self.border:SetAllPoints(); self.border:EnableMouse(false)
            self.border:SetFrameLevel(self.root:GetFrameLevel()+5)
        end
        if self.border.SetBackdrop then
            self.border:SetBackdrop(nil)
        end
        self:Layout(); self:Refresh()
    end
    self:UpdateInputFocus(true)
end

-- Addon entry points; window construction stays hidden until fully initialized.
function app:BuildWindow()
    view.options=book.data.options
    skin:Configure(view.options)
    view.root=CreateFrame("Frame",nil,UIParent)
    -- A failed build must never leave a visible frame intercepting mouse input.
    view.root:Hide()
    view.root:SetSize(math.max(MIN_WIDTH,view.options.width or 560),math.max(MIN_HEIGHT,view.options.height or 360))
    view.root:SetScale(view.options.scale)
    view.root:SetPoint("CENTER",UIParent,"CENTER",(view.options.x or 0)/view.options.scale,(view.options.y or 0)/view.options.scale)
    view.root:SetFrameStrata(windowStrata(view.options)); view.root:SetClampedToScreen(true)
    view.root:SetMovable(true); view.root:SetResizable(true); view.root:EnableMouse(true)
    app.platform:Clip(view.root)
    app.platform:ResizeBounds(view.root,MIN_WIDTH,MIN_HEIGHT)
    view.content=CreateFrame("Frame",nil,view.root)
    view.content:SetFrameLevel(view.root:GetFrameLevel()+3)
    app.platform:Clip(view.content)
    view.backgroundFill=skin:Fill(view.content,skin.colors.editor)
    view:BuildHeader(); view:BuildTabs(); view:BuildEditor(); app.fonts:Start(view); view:BuildPopovers(); view:BuildSettings()
    if self.BuildSharingWindow then self:BuildSharingWindow() end
    view.badge=skin:Button(UIParent,nil,L["Restore SimpleNotepad"],function()
        if not view.badge.dragged then view:Animate(true) end
        view.badge.dragged=nil
    end,36)
    view.badge.label=skin:Label(view.badge,"SNP"); view.badge.label:SetPoint("CENTER")
    view.badge.icon=view.badge:CreateTexture(nil,"ARTWORK")
    view.badge.icon:SetSize(20,20); view.badge.icon:SetPoint("CENTER")
    view.badge:SetPoint("CENTER"); view.badge:SetFrameStrata(windowStrata(view.options)); view.badge:Hide()
    view.badge:SetMovable(true); view.badge:SetClampedToScreen(true); view.badge:RegisterForDrag("LeftButton")
    view.badge:SetScript("OnMouseDown",function() view.badge.dragged=nil end)
    view.badge:SetScript("OnDragStart",function(button)
        button.dragged=true
        if not view.options.locked then button:StartMoving() end
    end)
    view.badge:SetScript("OnDragStop",function(button)
        button:StopMovingOrSizing()
        local x,y=button:GetCenter(); local cx,cy=UIParent:GetCenter()
        local scale=button:GetEffectiveScale()/UIParent:GetEffectiveScale()
        view.options.badgeX,view.options.badgeY=x*scale-cx,y*scale-cy
    end)
    local grip=skin:Button(view.root,"resize",L["Resize"],function() end,14)
    view.grip=grip
    grip:SetFrameLevel(view.root:GetFrameLevel()+16)
    grip:SetHeight(14); grip.icon:SetSize(12,12); grip:SetPoint("BOTTOMRIGHT",-4,4)
    grip:SetScript("OnMouseDown",function()
        if not view.animation and not view.options.locked then
            view.root:StartSizing("BOTTOMRIGHT")
        end
    end)
    grip:SetScript("OnMouseUp",function() view:SaveBounds() end)
    view.root:SetScript("OnSizeChanged",function() view:Layout() end)
    view.root:SetScript("OnMouseDown",function()
        view.listPalette:Hide()
        if view.fontMenu then view.fontMenu:Hide() end
        view.retentionMenu:Hide()
        view:CloseSearch(); view.picker:Hide(); view:CommitRename()
        if view.mode == "note" and not book:Current().readOnly then view.editor:SetFocus(); view.editor:SetCursorPosition(#view.editor:GetText()) end
    end)
    view.root:SetScript("OnUpdate",function(_,elapsed) view:Tick(elapsed) end)
    view.root:SetScript("OnHide",function()
        view.listPalette:Hide();view.listSelection=nil
        if view.fontMenu then view.fontMenu:Hide() end
        view:CommitRename(true)
        view.retentionMenu:Hide()
        view:EndTabDrag();view.picker:Hide();view:UpdateInputFocus()
    end)
    view.root:SetScript("OnShow",function() view:UpdateInputFocus() end)
    view.root:SetScript("OnEvent",function(_,event)
        if event=="GLOBAL_MOUSE_DOWN" then view:ReleaseWorldFocus() end
    end)
    for _,input in ipairs({view.editor,view.search,view.rename}) do
        input:HookScript("OnEditFocusGained",function()
            if input==view.editor and book:Current().readOnly then input:ClearFocus() end
            view:UpdateInputFocus()
        end)
        input:HookScript("OnEditFocusLost",function() view:UpdateInputFocus() end)
        input:HookScript("OnHide",function() view:UpdateInputFocus() end)
    end
    StaticPopupDialogs.SIMPLENOTEPAD_DELETE={
        text=L["Permanently delete this note?"],button1=app.forceEnglish and "Yes" or YES,button2=app.forceEnglish and "No" or NO,
        OnAccept=function(_,page)
            view:CommitRename()
            for index,candidate in ipairs(book.data.pages) do if candidate==page then book:Remove(index); break end end
            view:Refresh()
        end,
        timeout=0,whileDead=true,hideOnEscape=true,
    }
    StaticPopupDialogs.SIMPLENOTEPAD_LIMIT={
        text="SimpleNotepad\n\n%s",button1=L["Close"],
        OnShow=function(frame) frame:SetFrameLevel(view.renamePanel:GetFrameLevel()+10) end,
        timeout=0,whileDead=true,hideOnEscape=true,
    }
    StaticPopupDialogs.SIMPLENOTEPAD_RESTORE={
        text=L["Restore all retained deleted notes?"],button1=L["Restore all"],button2=L["Cancel"],
        OnAccept=function()
            book:RestoreDeleted()
            view:Refresh()
        end,
        OnShow=function(frame) frame:SetFrameLevel(view.renamePanel:GetFrameLevel()+10) end,
        timeout=0,whileDead=true,hideOnEscape=true,
    }
    StaticPopupDialogs.SIMPLENOTEPAD_RETENTION={
        text=L["Shortening retention may permanently delete saved deleted notes. Continue?"],button1=app.forceEnglish and "Yes" or YES,button2=L["Cancel"],
        OnAccept=function(_,days) book:SetRetentionDays(days);view:UpdateSettings() end,
        OnShow=function(frame) frame:SetFrameLevel(view.renamePanel:GetFrameLevel()+10) end,
        timeout=0,whileDead=true,hideOnEscape=true,
    }
    StaticPopupDialogs.SIMPLENOTEPAD_RESET_APPEARANCE={
        text=L["Reset appearance? This selects the Modern style and resets background and accent colors for all styles. Notes and other settings stay unchanged."],
        button1=L["Reset"],button2=L["Cancel"],
        OnAccept=function()
            if ColorPickerFrame and ColorPickerFrame:IsShown() then ColorPickerFrame:Hide() end
            view.options.style="flat";view.options.styleColors={flat={},wow={},forever={}}
            view:ApplyStyle()
        end,
        timeout=0,whileDead=true,hideOnEscape=true,
    }
    view:ApplyStyle(); view:ApplyLock(); view:ApplyBadgeStyle(); view:Layout(); view:Refresh(); view:ApplyOpacity(); view.root:Hide()
    return view.root
end

function app:Toggle()
    local opening = not view.root:IsShown() or (view.animation and not view.animation.opening)
    view:Animate(opening,false)
end

function app:Search() view:Search() end
