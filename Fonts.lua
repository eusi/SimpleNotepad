local _,app=...
local fonts={}
app.fonts=fonts
local media=LibStub("LibSharedMedia-3.0")

function fonts:Names()
    local names={""}
    for _,name in ipairs(media:List("font")) do names[#names+1]=name end
    return names
end

function fonts:Apply(view)
    local options=view.options
    local face=options.noteFont~="" and media:Fetch("font",options.noteFont,true) or nil
    local size=options.noteFontSize>0 and options.noteFontSize or self.defaultSize
    -- Keep unavailable selections saved so fonts registered later can be restored.
    local writing=view.writing;view.writing=true
    local ok,result=pcall(view.editor.SetFont,view.editor,face or self.defaultFace,size,self.defaultFlags)
    if not ok or not result then view.editor:SetFont(self.defaultFace,size,self.defaultFlags) end
    view.writing=writing
    if view.settingsRows then view:Layout() end
    view.editorScroll:UpdateScrollBar()
end

function fonts:Preview(label,name,size,flags)
    local face=name~="" and media:Fetch("font",name,true) or self.defaultFace
    local ok,result=pcall(label.SetFont,label,face or self.defaultFace,size,flags)
    if not ok or not result then label:SetFont(self.defaultFace,size,flags) end
end

function fonts:Start(view)
    self.defaultFace,self.defaultSize,self.defaultFlags=view.editor:GetFont()
    self.defaultFlags=self.defaultFlags or ""
    self:Apply(view)
    local function refresh(event,kind,name)
        if kind~="font" then return end
        if event=="LibSharedMedia_Registered" and name~=view.options.noteFont then return end
        fonts:Apply(view)
        if view.settingsRows then view:UpdateSettings() end
    end
    media.RegisterCallback(self,"LibSharedMedia_Registered",refresh)
    media.RegisterCallback(self,"LibSharedMedia_SetGlobal",refresh)
end
