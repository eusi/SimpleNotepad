local addonName, app = ...
local skin = {}
local platform = app.platform
app.skin = skin
-- Palette and tracked regions are updated without rebuilding the window.
skin.colors = {
    editor = {17/255, 17/255, 17/255}, toolbar = {27/255, 28/255, 36/255},
    rail = {16/255, 16/255, 16/255}, tab = {22/255, 23/255, 28/255},
    selected = {37/255, 39/255, 51/255}, border = {57/255, 58/255, 64/255},
    button = {17/255, 18/255, 22/255}, hover = {32/255, 33/255, 39/255},
    text = {238/255, 238/255, 238/255}, muted = {150/255, 150/255, 156/255},
    blue = {0, 170/255, 1}, active = {21/255, 31/255, 41/255},
    tabActive = {0.08,0.08,0.08}, tabIdle = {0.16,0.16,0.16},
    tabText = {1,1,1}, tabMuted = {0.65,0.65,0.65},
    railText = {1,1,1},
}
local defaults, fills, labels, fillByTexture, bevels = {}, {}, {}, {}, {}
local buttons, scrolls, outlines = {}, {}, {}
local toolbarWhite = {1,1,1}
for key,color in pairs(skin.colors) do defaults[key]={unpack(color)} end

local function Atlas(name)
    if not C_Texture or not C_Texture.GetAtlasInfo then return end
    local ok,info=pcall(C_Texture.GetAtlasInfo,name)
    if ok and type(info)=='table' and (not issecretvalue or not issecretvalue(info)) then return info end
end

function skin:Paint(texture,color)
    local fill=fillByTexture[texture]
    if fill then fill.color=color end
    if self.wow and fill then
        local header=fill.material=='header'
        local rail=fill.material=='rail' or color==self.colors.tabIdle
        local decorative=header or rail
        local atlas=self.forever and decorative and (header and '_UI-Frame-TitleTileBg' or '_UI-Frame-TopTileStreaks')
        local marble=not self.forever and (color == self.colors.editor or color == self.colors.tabActive)
        -- Crop Classic header art; repeat the shared materials elsewhere.
        local nativeAtlas=atlas and not platform.portableArt and Atlas(atlas)
        if nativeAtlas then
            texture:SetAtlas(atlas,false)
            texture:SetHorizTile(true);texture:SetVertTile(false)
        elseif decorative and self.forever and platform.portableArt then
            -- Portable native files preserve the gold style outside the Forever client.
            texture:SetTexture("Interface\\FrameGeneral\\_UI-Frame")
            texture:SetHorizTile(true);texture:SetVertTile(false)
            texture:SetTexCoord(0,1,header and 0.2890625 or 0.671875,header and 0.421875 or 0.9609375)
        elseif decorative then
            texture:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-General-TopLeft")
            texture:SetHorizTile(false); texture:SetVertTile(false)
            -- Crop the stone info strip, excluding the portrait and frame edges.
            texture:SetTexCoord(80/256,1,(header and 18 or 35)/256,(header and 31 or 71)/256)
        else
            texture:SetTexture(marble and "Interface\\FrameGeneral\\UI-Background-Marble" or "Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
            texture:SetHorizTile(true); texture:SetVertTile(true)
            local size=marble and 256 or 128
            texture:SetTexCoord(0,math.max(1,fill.parent:GetWidth())/size,0,math.max(1,fill.parent:GetHeight())/size)
        end
        -- The native materials are already dark. Lift the tint so their grain
        -- remains visible instead of multiplying it by a near-black flat color.
        if decorative then
            local shade=header and self.inputFocused and 0.78 or 1
            texture:SetVertexColor(shade,shade*(self.forever and not nativeAtlas and 0.82 or 1),shade*(self.forever and not nativeAtlas and 0.5 or 1))
            if header then
                for _,piece in ipairs(self.headerMetal or {}) do piece:SetVertexColor(shade,shade,shade) end
            end
        elseif self.forever and not self.customBackground then
            texture:SetVertexColor(1,1,1)
        else
            texture:SetVertexColor(math.min(1,color[1]*2+0.45),math.min(1,color[2]*2+0.45),math.min(1,color[3]*2+0.45))
        end
        -- Native materials contain transparent pixels; always back them with color.
        if not fill.base then
            fill.base=fill.parent:CreateTexture(nil,"BACKGROUND",nil,-1)
            fill.base:SetAllPoints(texture)
        end
        platform:Color(fill.base,color); fill.base:Show()
        texture:SetAlpha(self.classic and rail and 0.35 or decorative and 1 or fill.materialAlpha or (self.lightBackground and 0.25 or 1))
    else
        if fill and fill.base then fill.base:Hide() end
        texture:SetAlpha(1)
        texture:SetHorizTile(false); texture:SetVertTile(false)
        texture:SetTexCoord(0,1,0,1); texture:SetVertexColor(1,1,1)
        platform:Color(texture,color)
    end
end

function skin:ResizeTextures()
    if self.wow then for _,fill in ipairs(fills) do self:Paint(fill.texture,fill.color) end end
end

function skin:Configure(options)
    self.frameRevision=(self.frameRevision or 0)+1
    self.classic=options.style == "wow"
    self.forever=options.style == "forever"
    self.wow=options.style == "wow" or self.forever
    self.lightBackground=false
    for key,color in pairs(defaults) do
        for index=1,3 do self.colors[key][index]=color[index] end
    end
    local profile=options.styleColors and options.styleColors[options.style] or {}
    self.customBackground=profile.backgroundColor~=nil
    local shade=self.forever and 0.075 or (self.wow and 72 or 24)/255
    local background=profile.backgroundColor or {shade,shade,shade}
    if background then
        local offsets={editor=0,toolbar=0.045,rail=-0.01,tab=0.02,selected=0.095,border=0.16,button=0.015,hover=0.10,active=0.07}
        for key,offset in pairs(offsets) do
            for index=1,3 do self.colors[key][index]=math.max(0,math.min(1,background[index]+offset)) end
        end
        local brightness=background[1]*0.299+background[2]*0.587+background[3]*0.114
        if brightness > 0.55 then
            self.lightBackground=true
            self.colors.text[1],self.colors.text[2],self.colors.text[3]=0.08,0.08,0.08
            self.colors.muted[1],self.colors.muted[2],self.colors.muted[3]=0.25,0.25,0.25
        end
    end
    local accent=profile.accentColor or (self.forever and {0.88,0.73,0.32} or {0,238/255,1})
    for index=1,3 do
        self.colors.tabActive[index]=self.colors.editor[index]
        self.colors.tabIdle[index]=self.wow and 0.13 or math.min(1,self.colors.editor[index]+0.08)
        self.colors.tabText[index]=self.colors.text[index]
        self.colors.tabMuted[index]=self.wow and 0.8 or self.colors.muted[index]
        self.colors.railText[index]=self.wow and 0.8 or self.colors.tabText[index]
    end
    if accent then for index=1,3 do self.colors.blue[index]=accent[index] end end
    for _,fill in ipairs(fills) do self:Paint(fill.texture,fill.color) end
    for _,edge in ipairs(bevels) do edge:SetShown(self.wow) end
    for _,label in ipairs(labels) do label.font:SetTextColor(unpack(label.muted=="accent" and self.colors.blue or label.muted and self.colors.muted or self.colors.text)) end
    for _,button in ipairs(buttons) do self:ButtonState(button) end
    for _,scroll in ipairs(scrolls) do self:StyleScroll(scroll) end
    for _,edge in ipairs(outlines) do platform:Color(edge,self.colors.border) end
end

-- Reusable controls.
function skin:Fill(parent, color, layer, materialAlpha, material)
    local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
    texture:SetAllPoints()
    local fill={texture=texture,color=color,parent=parent,materialAlpha=materialAlpha,material=material}
    fills[#fills+1]=fill; fillByTexture[texture]=fill
    self:Paint(texture,color)
    return texture
end

-- Reuse Examiner Classic's native paperdoll border without its portrait cutout.
function skin:ClassicFrame(frame,enabled)
    if enabled and not frame.classicPieces then
        local top="Interface\\PaperDollInfoFrame\\UI-Character-General-TopRight"
        local bottom="Interface\\PaperDollInfoFrame\\UI-Character-General-BottomRight"
        frame.classicPieces={}
        local function piece(key,path,u1,u2,v1,v2)
            local texture=frame:CreateTexture(nil,"OVERLAY")
            texture:SetTexture(path);texture:SetTexCoord(u1/128,u2/128,v1/256,v2/256)
            frame.classicPieces[key]=texture
            return texture
        end
        local p=frame.classicPieces
        -- Use only the outer metal: the wider inner crop includes the close-button cutout.
        piece('topLeft',top,93,87,13,19):SetSize(6,6)
        piece('topRight',top,87,93,13,19):SetSize(6,6)
        piece('bottomLeft',bottom,93,87,175,181):SetSize(6,6)
        piece('bottomRight',bottom,87,93,175,181):SetSize(6,6)
        for key,point in pairs({topLeft='TOPLEFT',topRight='TOPRIGHT',bottomLeft='BOTTOMLEFT',bottomRight='BOTTOMRIGHT'})do
            p[key]:SetPoint(point,frame,point)
        end
        piece('top',top,0,64,13,17):SetHeight(4)
        p.top:SetPoint('TOPLEFT',p.topLeft,'TOPRIGHT');p.top:SetPoint('TOPRIGHT',p.topRight,'TOPLEFT')
        piece('bottom',bottom,0,64,177,181):SetHeight(4)
        p.bottom:SetPoint('BOTTOMLEFT',p.bottomLeft,'BOTTOMRIGHT');p.bottom:SetPoint('BOTTOMRIGHT',p.bottomRight,'BOTTOMLEFT')
        piece('left',top,93,89,80,144):SetWidth(4)
        p.left:SetPoint('TOPLEFT',p.topLeft,'BOTTOMLEFT');p.left:SetPoint('BOTTOMLEFT',p.bottomLeft,'TOPLEFT')
        piece('right',top,89,93,80,144):SetWidth(4)
        p.right:SetPoint('TOPRIGHT',p.topRight,'BOTTOMRIGHT');p.right:SetPoint('BOTTOMRIGHT',p.bottomRight,'TOPRIGHT')
    end
    for _,texture in pairs(frame.classicPieces or {})do
        texture:SetVertexColor(1,self.forever and 0.82 or 1,self.forever and 0.5 or 1)
        texture:SetShown(enabled)
    end
end

-- Let Blizzard connect and size its metal corners, including their transparent padding.
function skin:ForeverFrame(frame,header)
    local native=frame.nativeMetal
    if frame.headerMetal then frame.headerMetal:Hide() end
    if platform.portableArt then
        if native then native:Hide() end
        return false
    end
    if self.forever and native and native.revision==self.frameRevision
        and native.appliedWidth==frame:GetWidth() and native.appliedHeight==frame:GetHeight() then
        native:Show()
        if frame.headerMetal then frame.headerMetal:Show() end
        return true
    end
    if frame.nativeMetal then frame.nativeMetal:Hide() end
    if not self.forever or not NineSliceUtil or not NineSliceUtil.GetLayout or not NineSliceUtil.ApplyLayout then return false end
    local original=NineSliceUtil.GetLayout('ButtonFrameTemplateNoPortrait')
    if type(original)~='table' then return false end
    -- Use the clean right-hand artwork on both sides, without changing Blizzard's layout.
    local layout={}
    for key,value in pairs(original) do
        if type(value)=='table' then
            layout[key]={}
            for name,setting in pairs(value) do layout[key][name]=setting end
        else layout[key]=value end
    end
    local mirrored={TopLeftCorner='TopRightCorner',BottomLeftCorner='BottomRightCorner',LeftEdge='RightEdge'}
    for left,right in pairs(mirrored) do
        if not layout[left] or not layout[right] then return false end
        layout[left].atlas=layout[right].atlas
        if left~='LeftEdge' then
            layout[left].x=-(layout[right].x or 0)
            layout[left].y=layout[right].y
        end
    end
    local info={}
    for _,key in ipairs({'TopLeftCorner','TopRightCorner','BottomLeftCorner','BottomRightCorner','TopEdge','BottomEdge','LeftEdge','RightEdge'})do
        info[key]=layout[key] and Atlas(layout[key].atlas)
        if not info[key] then return false end
    end
    -- Tiny notes can be shorter than the native corners. Keep a complete border
    -- instead of allowing the corners to overlap or producing negative edge sizes.
    for _,pair in ipairs({{'TopLeftCorner','BottomLeftCorner'},{'TopRightCorner','BottomRightCorner'}})do
        local top,bottom=pair[1],pair[2]
        if info[top].height+info[bottom].height>frame:GetHeight()-4+(layout[top].y or 0)-(layout[bottom].y or 0) then return false end
    end
    for _,pair in ipairs({{'TopLeftCorner','TopRightCorner'},{'BottomLeftCorner','BottomRightCorner'}})do
        local left,right=pair[1],pair[2]
        if info[left].width+info[right].width>frame:GetWidth()+(layout[right].x or 0)-(layout[left].x or 0) then return false end
    end
    if not frame.nativeMetal then
        frame.metalClip=CreateFrame('Frame',nil,frame:GetParent())
        frame.metalClip:SetAllPoints(frame)
        frame.metalClip:EnableMouse(false)
        frame.metalClip:SetFrameLevel(frame:GetParent():GetFrameLevel()+1)
        platform:Clip(frame.metalClip)
        frame.nativeMetal=CreateFrame('Frame',nil,frame.metalClip)
        frame.nativeMetal:SetPoint('TOPLEFT',frame,'TOPLEFT',0,-4)
        frame.nativeMetal:SetPoint('BOTTOMRIGHT',frame,'BOTTOMRIGHT')
        frame.nativeMetal:EnableMouse(false)
        -- Keep the native title fill outside the raised border frame and below content.
        frame.nativeMetal:SetFrameLevel(frame:GetParent():GetFrameLevel()+2)
        frame.nativeMetal.layoutType='ButtonFrameTemplateNoPortrait'
    end
    local ok=pcall(NineSliceUtil.ApplyLayout,frame.nativeMetal,layout)
    frame.nativeMetal:SetShown(ok)
    if ok then
        for left in pairs(mirrored) do
            -- Match NineSlice: local coordinates first, then assign the atlas.
            frame.nativeMetal[left]:SetTexCoord(1,0,0,1)
            frame.nativeMetal[left]:SetAtlas(layout[left].atlas,true)
        end
        frame.nativeMetal.revision=self.frameRevision
        frame.nativeMetal.appliedWidth=frame:GetWidth();frame.nativeMetal.appliedHeight=frame:GetHeight()
        if header then
            if not frame.headerMetal then
                -- Examiner's brown title is part of the metal edge, not TitleTileBg.
                -- Clip a copy to the toolbar so native padding cannot cover tabs or icons.
                local host=CreateFrame('Frame',nil,header)
                host:SetAllPoints(header);host:EnableMouse(false)
                host:SetFrameLevel(header:GetFrameLevel()+1)
                platform:Clip(host)
                local surface=CreateFrame('Frame',nil,host)
                surface:SetAllPoints(host);surface:EnableMouse(false)
                surface:SetFrameLevel(header:GetFrameLevel()+1)
                -- Repeat only the brown center strip; padded corner art creates black blocks.
                host.texture=surface:CreateTexture(nil,'BACKGROUND')
                host.texture:SetHorizTile(true);host.texture:SetVertTile(false)
                host.texture:SetAtlas(layout.TopEdge.atlas,false)
                host.texture:SetPoint('TOP',frame.nativeMetal.TopEdge,'TOP')
                host.texture:SetPoint('BOTTOM',frame.nativeMetal.TopEdge,'BOTTOM',0,-4)
                host.pieces={host.texture}
                frame.headerMetal=host
            end
            frame.headerMetal.texture:SetWidth(frame:GetWidth()+info.TopLeftCorner.width+info.TopRightCorner.width)
            self.headerMetal=frame.headerMetal.pieces
            local shade=self.inputFocused and 0.78 or 1
            for _,piece in ipairs(self.headerMetal) do piece:SetVertexColor(shade,shade,shade) end
            frame.headerMetal:Show()
        end
    end
    return ok
end

function skin:Label(parent, text, muted)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetText(text)
    label:SetTextColor(unpack(muted=="accent" and self.colors.blue or muted and self.colors.muted or self.colors.text))
    labels[#labels+1]={font=label,muted=muted}
    return label
end

function skin:Icon(parent, name)
    -- Antialiased 64px assets avoid jagged rotated one-pixel texture strokes.
    local texture=parent:CreateTexture(nil,"ARTWORK")
    texture:SetSize(14,14); texture:SetPoint("CENTER")
    texture:SetTexture("Interface\\AddOns\\"..addonName.."\\Media\\"..name..".tga")
    texture:SetVertexColor(unpack(self.colors.text))
    labels[#labels+1]={font={SetTextColor=function(_,...) texture:SetVertexColor(...) end}}
    return texture
end

function skin:LimitTooltip(caption,allowed,key,value)
    if allowed or not key then return caption end
    local reason=value and string.format(app.L[key],value) or app.L[key]
    return caption.."\n"..reason
end

function skin:ButtonTooltip(button)
    local text=button.tooltip
    if type(text)=="function" then text=text(button) end
    if text then
        GameTooltip:SetOwner(button,"ANCHOR_RIGHT"); GameTooltip:SetText(text)
        local detail=button.tooltipDetail
        if type(detail)=="function" then detail=detail(button) end
        if detail then GameTooltip:AddLine(detail,0.65,0.65,0.65,true) end
        GameTooltip:Show()
    end
end

function skin:UpdateLimitButton(button,enabled)
    button:SetEnabled(enabled); button:SetAlpha(enabled and 1 or 0.4)
    button.hovered=enabled and button.tooltipHovered or false
    self:ButtonState(button)
    if button.tooltipHovered then self:ButtonTooltip(button) end
end

function skin:Button(parent, icon, tooltip, callback, width, plain)
    local button = CreateFrame("Button", nil, parent)
    button.tooltip=tooltip
    button.plain=icon ~= nil or plain == true
    button.settings=parent.settingsCard
    button:SetSize(width or (icon and 18 or 28),icon and 18 or 28)
    button.fill = button.plain and button:CreateTexture(nil,"BACKGROUND") or self:Fill(button, self.colors.button)
    if button.plain then button.fill:Hide() end
    -- Light upper edges and dark lower edges give the native stone material
    -- the shallow inset/button treatment used by WoW panels.
    for index=1,(button.plain and 0 or 4) do
        local edge=button:CreateTexture(nil,"BORDER")
        if index <= 2 then edge:SetHeight(1) else edge:SetWidth(1) end
        if index == 1 then edge:SetPoint("TOPLEFT"); edge:SetPoint("TOPRIGHT")
        elseif index == 2 then edge:SetPoint("BOTTOMLEFT"); edge:SetPoint("BOTTOMRIGHT")
        elseif index == 3 then edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT")
        else edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT") end
        platform:Color(edge,(index == 1 or index == 3) and {0.46,0.40,0.29,0.65} or {0.02,0.02,0.02,0.9})
        edge:SetShown(self.wow); bevels[#bevels+1]=edge
    end
    if icon then button.icon = self:Icon(button, icon) end
    button.focusOwner=parent.focusOwner
    if button.focusOwner then
        local owner=button.focusOwner
        owner.toolbarButtons=owner.toolbarButtons or {}
        owner.toolbarButtons[#owner.toolbarButtons+1]=button
    end
    buttons[#buttons+1]=button
    button:SetScript("OnEnter", function(self)
        self.tooltipHovered=true; self.hovered=self:IsEnabled()
        if not self.plain and self.hovered then skin:Paint(self.fill,skin.colors.hover) end
        skin:ButtonState(self)
        skin:ButtonTooltip(self)
    end)
    button:SetScript("OnLeave", function(self)
        self.tooltipHovered=false; self.hovered=false
        if not self.plain then skin:Paint(self.fill,self.active and skin.colors.active or skin.colors.button) end
        skin:ButtonState(self)
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", callback)
    if button.settings then self:ButtonState(button) end
    return button
end

function skin:ButtonState(button)
    if button.plain then
        button.fill:Hide()
        local color=button.iconColor or ((button.active or button.hovered) and self.colors.blue or self.colors.text)
        if button.focusOwner and not button.hovered then
            color=toolbarWhite
        elseif button.tabOwner and not button.hovered then
            color=button.tabOwner.tabActive and self.colors.tabText or self.colors.tabMuted
        end
        if button.icon then button.icon:SetVertexColor(unpack(color)) end
        if button.glyph then button.glyph:SetTextColor(unpack(color)) end
        for _,part in ipairs(button.iconParts or {}) do part:SetVertexColor(unpack(color)) end
    elseif button.tabActive~=nil then
        self:TabState(button,button.tabActive)
    elseif button.settings then
        local color=button.hovered and self.colors.hover or button.active and self.colors.active or self.colors.button
        if not self.wow then
            local offset=(button.hovered and 0.20 or button.active and 0.16 or 0.12)*(self.lightBackground and -1 or 1)
            color={}
            for index=1,3 do color[index]=math.max(0,math.min(1,self.colors.editor[index]+offset)) end
        end
        if button.warning then
            color=self.lightBackground and (button.hovered and {0.86,0.53,0.53} or {0.92,0.65,0.65})
                or (button.hovered and {0.46,0.22,0.22} or {0.35,0.16,0.16})
        end
        self:Paint(button.fill,color)
    end
end

function skin:TabState(button,active)
    button.tabActive=active
    self:Paint(button.fill,active and self.colors.tabActive or self.colors.tabIdle)
    button.label:SetTextColor(unpack(active and self.colors.tabText or self.colors.tabMuted))
    if button.close then button.close.tabOwner=button; self:ButtonState(button.close) end
end

function skin:Outline(parent)
    local edges={}
    for index=1,4 do
        local edge=parent:CreateTexture(nil,"OVERLAY")
        platform:Color(edge,self.colors.border)
        if index <= 2 then edge:SetHeight(1) else edge:SetWidth(1) end
        if index == 1 then edge:SetPoint("TOPLEFT"); edge:SetPoint("TOPRIGHT")
        elseif index == 2 then edge:SetPoint("BOTTOMLEFT"); edge:SetPoint("BOTTOMRIGHT")
        elseif index == 3 then edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT")
        else edge:SetPoint("TOPRIGHT"); edge:SetPoint("BOTTOMRIGHT") end
        edges[index]=edge
        outlines[#outlines+1]=edge
    end
    return edges
end

-- Shared scrollbar visuals and state for all scrollable panes.
function skin:StyleScroll(scroll)
    local bar=scroll.bar
    bar:SetWidth(self.wow and 14 or 6)
    if self.wow then
        bar:GetThumbTexture():SetTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
        bar:GetThumbTexture():SetTexCoord(0.2,0.8,0.125,0.875)
        bar:GetThumbTexture():SetVertexColor(1,1,1)
    else
        platform:Color(bar:GetThumbTexture(),self.colors.muted)
        bar:GetThumbTexture():SetTexCoord(0,1,0,1)
        bar:GetThumbTexture():SetVertexColor(1,1,1)
    end
    scroll:UpdateScrollBar()
end

function skin:ScrollFrame(parent)
    local scroll=CreateFrame("ScrollFrame",nil,parent)
    local bar=CreateFrame("Slider",nil,scroll)
    scroll.bar=bar
    bar:SetOrientation("VERTICAL"); bar:EnableMouse(false)
    bar:SetPoint("TOPLEFT",scroll,"TOPRIGHT",4,0)
    bar:SetPoint("BOTTOMLEFT",scroll,"BOTTOMRIGHT",4,0)
    self:Fill(bar,self.colors.rail)
    bar:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetValueStep(0.01); app.platform:Slider(bar)
    -- Native Slider dragging can disagree with a variable-sized scroll thumb.
    -- Capture mouse input separately and map movement over the actual travel.
    local input=CreateFrame("Button",nil,bar)
    bar.dragInput=input;input:SetAllPoints(bar);input:EnableMouse(true)
    input:SetFrameLevel(bar:GetFrameLevel()+1)
    function scroll:StopBarDrag()
        input.drag=nil;input:SetScript("OnUpdate",nil)
    end
    local function geometry()
        local height=bar:GetHeight()
        return scroll:VerticalRange(),math.max(0,height-bar:GetThumbTexture():GetHeight()),bar:GetEffectiveScale(),bar:GetTop()
    end
    local function moveThumb(button)
        local drag=button.drag
        if not drag then return end
        local range,travel,scale,top=geometry()
        if range<=0 or travel<=0 or not top then scroll:StopBarDrag();return end
        local _,cursorY=GetCursorPosition();local y=cursorY/scale
        local current=scroll:GetVerticalScroll()
        local rebase=range~=drag.range or travel~=drag.travel or scale~=drag.scale or top~=drag.top or current~=drag.last
        local value
        if rebase then
            -- Retain this frame's physical movement even while layout changes.
            value=current+(drag.cursorY-cursorY)/scale*range/travel
            drag.range,drag.travel,drag.scale,drag.top=range,travel,scale,top
        else
            value=drag.value+(drag.y-y)*range/travel
        end
        scroll:SetVerticalScroll(math.max(0,math.min(range,value)))
        drag.last=scroll:GetVerticalScroll()
        drag.cursorY=cursorY
        if rebase then drag.y,drag.value=y,drag.last end
    end
    input:SetScript("OnMouseDown",function(button,mouseButton)
        if mouseButton~="LeftButton" then return end
        local range,travel,scale,top=geometry()
        if range<=0 or travel<=0 or not top then return end
        local _,cursorY=GetCursorPosition();local y=cursorY/scale
        local thumb=bar:GetThumbTexture()
        local thumbTop=thumb:GetTop()
        if not thumbTop then return end
        if y>thumbTop or y<thumbTop-thumb:GetHeight() then
            scroll:SetVerticalScroll(math.max(0,math.min(range,(top-y-thumb:GetHeight()/2)*range/travel)))
        end
        button.drag={y=y,cursorY=cursorY,value=scroll:GetVerticalScroll(),last=scroll:GetVerticalScroll(),range=range,travel=travel,scale=scale,top=top}
        button:SetScript("OnUpdate",function(frame)
            if not IsMouseButtonDown("LeftButton") then scroll:StopBarDrag();return end
            moveThumb(frame)
        end)
    end)
    input:SetScript("OnMouseUp",function(button,mouseButton)
        if mouseButton=="LeftButton" then moveThumb(button);scroll:StopBarDrag() end
    end)
    input:SetScript("OnHide",function() scroll:StopBarDrag() end)
    function scroll:VerticalRange()
        if self.contentHeight then
            -- Explicit frame layouts need no cached native scroll-range query.
            local range=math.max(0,self.contentHeight()-self:GetHeight())
            return range>1 and range or 0
        end
        return math.max(0,self:GetVerticalScrollRange())
    end
    function scroll:UpdateScrollBar()
        -- Slider and ScrollFrame callbacks can trigger each other.
        if self.syncing then return end
        self.syncing=true
        local range=self:VerticalRange()
        bar:SetMinMaxValues(0,range)
        local value=math.max(0,math.min(range,self:GetVerticalScroll()))
        bar:SetValue(value)
        if value ~= self:GetVerticalScroll() then self:SetVerticalScroll(value) end
        bar:SetShown(range > 0)
        if range<=0 then self:StopBarDrag() end
        local height=math.max(1,self:GetHeight())
        local thumbHeight=skin.wow and math.min(24,height) or math.min(height,math.max(18,height*height/(height+range)))
        thumbHeight=math.min(thumbHeight,math.max(1,height-8))
        bar:GetThumbTexture():SetSize(skin.wow and 14 or 6,thumbHeight)
        self.syncing=false
    end
    bar:SetScript("OnValueChanged",function(_,value)
        if not scroll.syncing then scroll:SetVerticalScroll(value) end
    end)
    scroll:SetScript("OnVerticalScroll",function(frame) frame:UpdateScrollBar() end)
    scroll:SetScript("OnScrollRangeChanged",function(frame) frame:UpdateScrollBar() end)
    scroll:SetScript("OnSizeChanged",function(frame) frame:UpdateScrollBar() end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(frame,delta)
        frame:SetVerticalScroll(math.max(0,math.min(frame:VerticalRange(),frame:GetVerticalScroll()-delta*40)))
    end)
    scrolls[#scrolls+1]=scroll
    self:StyleScroll(scroll)
    return scroll
end
