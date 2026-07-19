---------------------------------------------------------------------------
-- Baganator335 - Anpassen-Fenster ("Customise")
-- EIN Fenster mit Reitern wie im Original:
--   Allgemein | Sortieren | Profile | Kategorien
-- Der Kategorien-Reiter bettet das Zwei-Spalten-Panel aus Categories.lua
-- ein. Aenderungen wirken sofort; Spalten/Icon-Groesse brauchen /reload.
---------------------------------------------------------------------------
local B = Baganator335

local dialog
local tabs = {}          -- {key = {btn=..., content=...}}
local activeTab

---------------------------------------------------------------------------
-- Profil-Dialog (Name abfragen)
---------------------------------------------------------------------------
StaticPopupDialogs["BAG335_PROFILE_NEW"] = {
    text = "Profilname:",
    button1 = ACCEPT or "Ok",
    button2 = CANCEL or "Abbrechen",
    hasEditBox = 1, maxLetters = 24,
    OnAccept = function(self)
        local name = _G[self:GetName().."EditBox"]:GetText()
        if name and name ~= "" then
            B.SaveCurrentAsProfile(name)
            print("|cff33aaff[Baganator335]|r Profil '"..name.."' gespeichert.")
        end
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

---------------------------------------------------------------------------
-- Widget-Helfer
---------------------------------------------------------------------------
local function MakeCheck(parent, label, get, set)
    local cb = CreateFrame("CheckButton", nil, parent)
    cb:SetWidth(20); cb:SetHeight(20)
    cb:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    cb:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
    cb:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetText(label)
    cb:SetHitRectInsets(0, -(lbl:GetStringWidth() + 8), 0, 0)
    cb:SetScript("OnShow", function(self) self:SetChecked(get()) end)
    cb:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        B.RefreshAll()
    end)
    return cb
end

local function MakeSlider(parent, label, minV, maxV, step, get, set)
    local name = "Baganator335Slider"..label:gsub("%W", "")
    local sl = CreateFrame("Slider", name, parent, "OptionsSliderTemplate")
    sl:SetWidth(200); sl:SetHeight(16)
    sl:SetMinMaxValues(minV, maxV)
    sl:SetValueStep(step)
    _G[name.."Low"]:SetText(minV)
    _G[name.."High"]:SetText(maxV)
    local text = _G[name.."Text"]
    sl:SetScript("OnShow", function(self)
        self:SetValue(get())
        text:SetText(label..": "..get())
    end)
    sl:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value / step + 0.5) * step
        text:SetText(label..": "..value)
        set(value)
    end)
    return sl
end

---------------------------------------------------------------------------
-- Reiter-Inhalte
---------------------------------------------------------------------------
local function BuildGeneralTab(c)
    local cfg = B.Config()
    local y = -10
    local function Place(w, gap)
        w:SetPoint("TOPLEFT", c, "TOPLEFT", 14, y)
        y = y - (gap or 26)
    end

    Place(MakeCheck(c, "Kategorien-Ansicht (aus = Einzelansicht)",
        function() return cfg.viewType == "category" end,
        function(v) cfg.viewType = v and "category" or "single" end))
    Place(MakeCheck(c, "Taschenleiste anzeigen",
        function() return cfg.showBagRow end,
        function(v) cfg.showBagRow = v end))
    Place(MakeCheck(c, "Muell ausgrauen",
        function() return cfg.greyJunk end,
        function(v) cfg.greyJunk = v end))
    Place(MakeCheck(c, "Item-Level auf Ausruestung anzeigen",
        function() return cfg.showILvl end,
        function(v) cfg.showILvl = v end))
    Place(MakeCheck(c, "Gildenbank in Kategorien-Ansicht",
        function() return cfg.gbCategoryView end,
        function(v) cfg.gbCategoryView = v end))
    Place(MakeCheck(c, "Blizzard-Taschen ersetzen (/reload)",
        function() return cfg.replaceBags end,
        function(v) cfg.replaceBags = v end))
    Place(MakeCheck(c, "Blizzard-Gildenbank ersetzen (/reload)",
        function() return cfg.replaceGuildBank end,
        function(v) cfg.replaceGuildBank = v end), 40)

    Place(MakeSlider(c, "Spalten (/reload)", 6, 24, 1,
        function() return cfg.cols end,
        function(v) cfg.cols = v end), 44)
    Place(MakeSlider(c, "Icon-Groesse (/reload)", 24, 56, 1,
        function() return cfg.iconSize end,
        function(v) cfg.iconSize = v end), 44)
    Place(MakeSlider(c, "'Neu'-Dauer in Sekunden", 30, 600, 30,
        function() return cfg.recentSecs end,
        function(v) cfg.recentSecs = v end), 44)
end

local function BuildSortingTab(c)
    local cfg = B.Config()
    local lbl = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -14)
    lbl:SetText("Sortiermethode (Taschen, Bank und Gildenbank):")

    local METHODS = {
        {value="type",    label="Typ (Standard)"},
        {value="quality", label="Qualitaet"},
        {value="ilvl",    label="Item-Level"},
    }
    local dd = CreateFrame("Frame", "Baganator335SortDD", c, "UIDropDownMenuTemplate")
    dd:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -30)
    UIDropDownMenu_SetWidth(dd, 160)
    UIDropDownMenu_Initialize(dd, function(self, level)
        for _, m in ipairs(METHODS) do
            local info = UIDropDownMenu_CreateInfo()
            info.text    = m.label
            info.value   = m.value
            info.checked = (cfg.sortMethod == m.value)
            info.func    = function(btn)
                cfg.sortMethod = btn.value
                UIDropDownMenu_SetSelectedValue(dd, btn.value)
                UIDropDownMenu_SetText(dd, m.label)
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
    c:SetScript("OnShow", function()
        for _, m in ipairs(METHODS) do
            if m.value == cfg.sortMethod then
                UIDropDownMenu_SetSelectedValue(dd, m.value)
                UIDropDownMenu_SetText(dd, m.label)
            end
        end
    end)

    local hint = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -70)
    hint:SetWidth(560)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(0.55, 0.55, 0.55)
    hint:SetText("Der Besen-Knopf sortiert asynchron: erst Stapel zusammenlegen, dann in die Ziel-Reihenfolge tauschen. Ein Zug pro Server-Bestaetigung -- verlustsicher.")
end

local function BuildProfilesTab(c)
    local selectedProfile

    local lbl = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lbl:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -14)
    lbl:SetText("Profil waehlen (wendet die Anzeige-Einstellungen an):")

    local dd = CreateFrame("Frame", "Baganator335ProfileDD", c, "UIDropDownMenuTemplate")
    dd:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -30)
    UIDropDownMenu_SetWidth(dd, 150)
    UIDropDownMenu_Initialize(dd, function(self, level)
        for _, name in ipairs(B.ProfileNames()) do
            local info = UIDropDownMenu_CreateInfo()
            info.text    = name
            info.value   = name
            info.checked = (selectedProfile == name)
            info.func    = function(btn)
                selectedProfile = btn.value
                UIDropDownMenu_SetSelectedValue(dd, btn.value)
                UIDropDownMenu_SetText(dd, btn.value)
                B.ApplyProfile(btn.value)
                print("|cff33aaff[Baganator335]|r Profil '"..btn.value.."' aktiv (Spalten/Groesse: /reload).")
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)

    local newBtn = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    newBtn:SetWidth(90); newBtn:SetHeight(20)
    newBtn:SetPoint("LEFT", dd, "RIGHT", -8, 2)
    newBtn:SetText("Speichern als...")
    newBtn:SetScript("OnClick", function() StaticPopup_Show("BAG335_PROFILE_NEW") end)

    local delBtn = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    delBtn:SetWidth(70); delBtn:SetHeight(20)
    delBtn:SetPoint("LEFT", newBtn, "RIGHT", 4, 0)
    delBtn:SetText(DELETE or "Loeschen")
    delBtn:SetScript("OnClick", function()
        if selectedProfile then
            B.DeleteProfile(selectedProfile)
            print("|cff33aaff[Baganator335]|r Profil '"..selectedProfile.."' geloescht.")
            selectedProfile = nil
            UIDropDownMenu_SetText(dd, "-")
        end
    end)

    -- Import/Export-Fenster
    local ioWin
    local function ShowIO(mode)
        if not ioWin then
            local w = CreateFrame("Frame", "Baganator335ProfileIO", UIParent)
            w:SetWidth(420); w:SetHeight(150)
            w:SetPoint("CENTER")
            B.StyleWindow(w)
            w:SetFrameStrata("FULLSCREEN_DIALOG")
            tinsert(UISpecialFrames, "Baganator335ProfileIO")
            local xb2 = CreateFrame("Button", nil, w, "UIPanelCloseButton")
            xb2:SetPoint("TOPRIGHT", w, "TOPRIGHT", 2, 2)
            w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            w.title:SetPoint("TOP", w, "TOP", 0, -10)
            w.nameBox = CreateFrame("EditBox", "Baganator335ProfileIOName", w, "InputBoxTemplate")
            w.nameBox:SetWidth(140); w.nameBox:SetHeight(20)
            w.nameBox:SetPoint("TOPLEFT", w, "TOPLEFT", 18, -28)
            w.nameBox:SetAutoFocus(false); w.nameBox:SetMaxLetters(24)
            w.nameBox:SetScript("OnEscapePressed", w.nameBox.ClearFocus)
            local sf = CreateFrame("ScrollFrame", "Baganator335ProfileIOScroll", w, "UIPanelScrollFrameTemplate")
            sf:SetPoint("TOPLEFT", w, "TOPLEFT", 12, -54)
            sf:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -32, 40)
            local eb = CreateFrame("EditBox", nil, sf)
            eb:SetMultiLine(true)
            eb:SetFontObject(ChatFontNormal)
            eb:SetWidth(360)
            eb:SetAutoFocus(false)
            eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            sf:SetScrollChild(eb)
            w.editBox = eb
            w.okBtn = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
            w.okBtn:SetWidth(120); w.okBtn:SetHeight(20)
            w.okBtn:SetPoint("BOTTOM", w, "BOTTOM", 0, 12)
            ioWin = w
        end
        ioWin:Show()
        if mode == "export" then
            ioWin.title:SetText("Profil-Export -- Strg+C kopiert")
            ioWin.nameBox:SetText(selectedProfile or "")
            ioWin.editBox:SetText(selectedProfile and B.ExportProfile(selectedProfile) or "")
            ioWin.editBox:HighlightText()
            ioWin.okBtn:SetText(CLOSE or "Schliessen")
            ioWin.okBtn:SetScript("OnClick", function() ioWin:Hide() end)
        else
            ioWin.title:SetText("Profil-Import -- Name + String eingeben")
            ioWin.nameBox:SetText("")
            ioWin.editBox:SetText("")
            ioWin.okBtn:SetText("Importieren")
            ioWin.okBtn:SetScript("OnClick", function()
                local name = ioWin.nameBox:GetText()
                if name ~= "" and B.ImportProfile(name, ioWin.editBox:GetText()) then
                    print("|cff33aaff[Baganator335]|r Profil '"..name.."' importiert.")
                    ioWin:Hide()
                else
                    print("|cff33aaff[Baganator335]|r Import fehlgeschlagen (Name/String pruefen).")
                end
            end)
        end
    end

    local expBtn = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    expBtn:SetWidth(80); expBtn:SetHeight(20)
    expBtn:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -70)
    expBtn:SetText("Export")
    expBtn:SetScript("OnClick", function() ShowIO("export") end)

    local impBtn = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    impBtn:SetWidth(80); impBtn:SetHeight(20)
    impBtn:SetPoint("LEFT", expBtn, "RIGHT", 6, 0)
    impBtn:SetText("Import")
    impBtn:SetScript("OnClick", function() ShowIO("import") end)

    local hint = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -104)
    hint:SetWidth(560)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(0.55, 0.55, 0.55)
    hint:SetText("Ein Profil speichert: Ansicht, Spalten, Icon-Groesse, Taschenleiste, Muell-Grau, iLvl, Neu-Dauer, Sortiermethode, Gildenbank-Ansicht. Kategorien sind bewusst profil-uebergreifend.")
end

---------------------------------------------------------------------------
-- Fenster mit Reitern
---------------------------------------------------------------------------
local function SelectTab(key)
    activeTab = key
    for k, t in pairs(tabs) do
        if k == key then
            t.content:Show()
            t.btn:LockHighlight()
        else
            t.content:Hide()
            t.btn:UnlockHighlight()
        end
    end
    if key == "categories" and B.RefreshCatDialog then
        B.RefreshCatDialog()
    end
end

local function Build()
    local d = CreateFrame("Frame", "Baganator335Options", UIParent)
    d:SetWidth(660); d:SetHeight(440)
    d:SetPoint("CENTER")
    B.StyleWindow(d)
    B.MakeMovable(d, "Options")
    d:SetFrameStrata("DIALOG")
    d:Hide()
    tinsert(UISpecialFrames, "Baganator335Options")
    dialog = d

    local title = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", d, "TOP", 0, -10)
    title:SetText("|cff33aaffBaganator335|r anpassen")

    local xb = CreateFrame("Button", nil, d, "UIPanelCloseButton")
    xb:SetPoint("TOPRIGHT", d, "TOPRIGHT", 2, 2)

    -- Reiter-Leiste
    local TABS = {
        {key="general",    label="Allgemein",  build=BuildGeneralTab},
        {key="sorting",    label="Sortieren",  build=BuildSortingTab},
        {key="profiles",   label="Profile",    build=BuildProfilesTab},
        {key="categories", label="Kategorien", build=B.BuildCategoriesPanel},
    }
    local prev
    for _, def in ipairs(TABS) do
        local btn = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
        btn:SetWidth(110); btn:SetHeight(22)
        if prev then btn:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        else btn:SetPoint("TOPLEFT", d, "TOPLEFT", 12, -26) end
        prev = btn
        btn:SetText(def.label)
        btn:SetScript("OnClick", function() SelectTab(def.key) end)

        local content = CreateFrame("Frame", nil, d)
        content:SetPoint("TOPLEFT", d, "TOPLEFT", 10, -54)
        content:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -10, 10)
        content:Hide()

        def.build(content)
        tabs[def.key] = {btn = btn, content = content}
    end
end

function B.OpenOptions(tab)
    if not dialog then Build() end
    dialog:Show()
    SelectTab(tab or activeTab or "general")
end

function B.ToggleOptions()
    if dialog and dialog:IsShown() then
        dialog:Hide()
    else
        B.OpenOptions()
    end
end
