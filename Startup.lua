local addonName, app = ...
local L = app.L
-- WoW loads Bindings.xml automatically; its labels must exist at file load.
BINDING_HEADER_SIMPLENOTEPAD = "SimpleNotepad"
BINDING_NAME_SIMPLENOTEPAD_TOGGLE = L["Open/close SimpleNotepad"]

-- Register a launch page in WoW's AddOns settings.
local function RegisterOptions()
    if not Settings or not Settings.RegisterCanvasLayoutCategory or not Settings.RegisterAddOnCategory then return end

    local panel = CreateFrame("Frame")
    panel:Hide()
    local view = app.view
    local function RestoreLayer()
        if not view.overGameOptions then return end
        view.overGameOptions = nil
        view:ApplyWindowLayer()
    end
    SettingsPanel:HookScript("OnHide", RestoreLayer)
    view.root:HookScript("OnHide", RestoreLayer)
    local function OpenOverOptions(action)
        return function()
            view.overGameOptions = true
            view:ApplyWindowLayer()
            action()
            if not view.root:IsShown() then RestoreLayer() end
        end
    end
    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -20)
    icon:SetTexture(app.iconTexture)

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText("SimpleNotepad")

    local previous = icon
    local function AddLine(text, gap, font)
        local line = panel:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
        line:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -gap)
        line:SetPoint("RIGHT", panel, "RIGHT", -20, 0)
        line:SetJustifyH("LEFT")
        line:SetWordWrap(true)
        line:SetText(text)
        previous = line
    end
    local function AddButton(label, action)
        local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        button:SetSize(200, 24)
        button:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -8)
        button:SetText(label)
        button:SetScript("OnClick", action)
        previous = button
    end
    AddLine(L["An in-game notepad for notes, reminders, and useful links."], 8)
    AddLine("SimpleNotepad: " .. app.version, 12)
    AddLine("WoW: " .. GetBuildInfo(), 3)
    AddButton(L["Settings"], OpenOverOptions(function() app.launchers.OnClick(nil, "RightButton") end))
    AddButton(L["Open SimpleNotepad"], OpenOverOptions(function()
        if not view.root:IsShown() or (view.animation and not view.animation.opening) then view:Animate(true, false) end
    end))
    AddLine(L["Commands"], 16, "GameFontNormal")
    AddLine("/snp, /sn, /simplenotepad — " .. BINDING_NAME_SIMPLENOTEPAD_TOGGLE, 5)
    AddLine(SETTINGS_KEYBINDINGS_LABEL, 16, "GameFontNormal")
    AddLine(BINDING_NAME_SIMPLENOTEPAD_TOGGLE, 5)
    AddButton(SETTINGS_KEYBINDINGS_LABEL, function()
        Settings.OpenToCategory(Settings.KEYBINDINGS_CATEGORY_ID)
    end)
    local category = Settings.RegisterCanvasLayoutCategory(panel, "SimpleNotepad")
    Settings.RegisterAddOnCategory(category)
end
-- SavedVariables are ready when this addon's ADDON_LOADED event fires.
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(_, _, name)
    if name ~= addonName then return end
    local accountKey=app.devPreview and "SimpleNotepad_DevDB" or "SimpleNotepad_DB"
    local characterKey=app.devPreview and "SimpleNotepad_DevCharacterDB" or "SimpleNotepad_CharacterDB"
    if type(_G[accountKey]) ~= "table" then _G[accountKey] = {} end
    if type(_G[characterKey]) ~= "table" then _G[characterKey] = {} end
    if app.PrepareDevData then app:PrepareDevData(_G[accountKey],_G[characterKey]) end
    app.journal:LoadCharacter(_G[accountKey], _G[characterKey])
    local window=app:BuildWindow()
    if app.sharing then app.sharing:Start() end
    -- The minimap itself clips children to its mask on Retail. Keep the launcher
    -- outside that mask and explicitly above the minimap artwork.
    local launcher = CreateFrame("Button", "SimpleNotepadMinimapButton", MinimapCluster or UIParent)
    app.launcher = launcher
    launcher:SetSize(31,31); launcher:SetFrameStrata("MEDIUM")
    launcher:SetFrameLevel(Minimap:GetFrameLevel()+10)
    local background=launcher:CreateTexture(nil,"BACKGROUND")
    background:SetSize(25,25); background:SetPoint("CENTER")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon=launcher:CreateTexture(nil,"ARTWORK")
    icon:SetSize(20,20); icon:SetPoint("CENTER")
    icon:SetTexture(app.iconTexture)
    app.launcherIcon=icon
    local border=launcher:CreateTexture(nil,"OVERLAY")
    border:SetSize(54,54); border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    local launcherParent=launcher:GetParent()
    local lastWidth,lastHeight,lastShape,lastScale,lastLauncherScale,lastParent
    local function position()
        if launcher:GetParent()~=launcherParent then return end
        local shape=GetMinimapShape and GetMinimapShape() or "ROUND"
        local width,height=Minimap:GetWidth(),Minimap:GetHeight()
        local mapScale,buttonScale=Minimap:GetEffectiveScale(),launcher:GetEffectiveScale()
        -- The launcher lives outside the map's clipping/scaling hierarchy.
        -- Express the map's displayed size in the launcher's coordinate space.
        local scale=mapScale/buttonScale
        local x,y=app.platform:MinimapOffset(app.journal.data.options.minimapAngle or 225,width*scale,height*scale,shape)
        lastWidth,lastHeight,lastShape,lastScale,lastLauncherScale=width,height,shape,mapScale,buttonScale
        lastParent=launcherParent
        launcher:ClearAllPoints()
        launcher:SetPoint("CENTER",Minimap,"CENTER",x,y)
    end
    app.PositionMinimapButton=position
    local poll=0
    local function watch(_,elapsed)
        poll=poll+elapsed
        if poll<0.5 then return end
        poll=0
        local parent=launcher:GetParent()
        if parent~=launcherParent then lastParent=parent;return end
        local shape=GetMinimapShape and GetMinimapShape() or "ROUND"
        if lastParent~=parent or lastWidth~=Minimap:GetWidth() or lastHeight~=Minimap:GetHeight() or lastShape~=shape
            or lastScale~=Minimap:GetEffectiveScale() or lastLauncherScale~=launcher:GetEffectiveScale() then position() end
    end
    position()
    launcher:SetScript("OnUpdate",watch)
    launcher:RegisterForDrag("LeftButton")
    launcher:RegisterForClicks("LeftButtonUp","RightButtonUp")
    launcher:SetScript("OnMouseDown",function(button) button.dragged=nil end)
    launcher:SetScript("OnDragStart",function(button)
        button.dragged=true; GameTooltip:Hide()
        button:SetScript("OnUpdate",function()
            local x,y=GetCursorPosition(); local scale=Minimap:GetEffectiveScale()
            local cx,cy=Minimap:GetCenter()
            app.journal.data.options.minimapAngle=math.deg(math.atan2(y/scale-cy,x/scale-cx))
            position()
        end)
    end)
    launcher:SetScript("OnDragStop",function(button) button:SetScript("OnUpdate",watch); position() end)
    launcher:SetScript("OnClick", function(button,mouseButton)
        if not button.dragged then app.launchers.OnClick(button,mouseButton) end
        button.dragged=nil
    end)
    launcher:SetScript("OnEnter",function(button)
        GameTooltip:SetOwner(button,"ANCHOR_LEFT")
        app.launchers.OnTooltipShow(GameTooltip); GameTooltip:Show()
    end)
    launcher:SetScript("OnLeave",function() GameTooltip:Hide() end)
    launcher:SetShown(app.journal.data.options.minimap)
    app:StartLaunchers()
    RegisterOptions()
    SLASH_SIMPLENOTEPAD1 = "/snp"
    SLASH_SIMPLENOTEPAD2 = "/simplenotepad"
    SLASH_SIMPLENOTEPAD3 = "/sn"
    SlashCmdList.SIMPLENOTEPAD = function(message)
        if not message or message:match("^%s*$") then app:Toggle() end
    end
    boot:UnregisterEvent("ADDON_LOADED")
    if app.journal.data.options.openOnLogin then
        boot:RegisterEvent("PLAYER_ENTERING_WORLD")
        boot:SetScript("OnEvent",function(self,_,initialLogin,isReload)
            self:UnregisterEvent("PLAYER_ENTERING_WORLD")
            if initialLogin or isReload then window:Show() end
        end)
    end
end)
