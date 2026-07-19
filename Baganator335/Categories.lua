---------------------------------------------------------------------------
-- Baganator335 - Kategorien
-- Einordnung: Custom-Regeln (Name + Suchausdruck in Syndicator335-Syntax,
-- Reihenfolge = Prioritaet, erste Treffer-Regel gewinnt), sonst der
-- lokalisierte Item-Typ. Dazu die Temp-Kategorie "Neu" und der
-- Kategorien-Editor (anlegen, loeschen, hoch/runter, ausblenden).
---------------------------------------------------------------------------
local B = Baganator335
local S = Syndicator335

B.RECENT_LABEL = "Neu"

---------------------------------------------------------------------------
-- Tag-System
-- Jedes Item traegt automatische Tags: Itemklasse (Waffe/Ruestung/...),
-- Unterklasse (Platte/Schwerter/...), Ausruestungsplatz (Kopf/Brust/...).
-- Eine Kategorie besitzt eine Tag-Liste; ein Tag darf nur in EINER
-- Kategorie stecken (Eindeutigkeit wird beim Zuweisen erzwungen).
---------------------------------------------------------------------------
function B.GetItemTags(link)
    local _, _, _, _, _, itemType, subType, _, equipLoc = GetItemInfo(link or "")
    local tags = {}
    if itemType and itemType ~= "" then tags[#tags+1] = itemType:lower() end
    if subType and subType ~= "" and subType:lower() ~= (itemType or ""):lower() then
        tags[#tags+1] = subType:lower()
    end
    if equipLoc and equipLoc ~= "" then
        local slotName = _G[equipLoc]
        if slotName and slotName ~= "" then tags[#tags+1] = slotName:lower() end
    end
    return tags
end

---------------------------------------------------------------------------
-- Standard-Kategorien als ECHTE Regeln einsaeen (einmalig): jede
-- Item-Klasse des Spiels wird eine bearbeitbare Kategorie im Editor --
-- wie im Original. Danach laeuft ALLES ueber die Regelliste; nur was
-- nirgends passt, faellt auf "Sonstiges" zurueck.
---------------------------------------------------------------------------
function B.SeedDefaultCategories()
    local cfg = B.Config()
    if cfg.defaultsSeeded then return end
    local existing = {}
    for _, r in ipairs(cfg.rules) do existing[r.name] = true end
    local classes = {GetAuctionItemClasses()}
    for _, locName in ipairs(classes) do
        if not existing[locName] then
            cfg.rules[#cfg.rules+1] = {name = locName, tags = {locName:lower()}}
        end
    end
    cfg.defaultsSeeded = true
    B.Log("Standard-Kategorien eingesaet ("..#classes..")")
end

local function RuleHasTag(rule, tag)
    for _, t in ipairs(rule.tags or {}) do
        if t == tag then return true end
    end
    return false
end

-- Regel suchen/anlegen
local function FindOrCreateRule(catName)
    local rules = B.Config().rules
    for _, r in ipairs(rules) do
        if r.name == catName then return r end
    end
    local r = {name = catName, tags = {}}
    rules[#rules+1] = r
    return r
end

-- Cursor-Item einer Kategorie zuweisen: PINNT die Item-ID (wie das
-- Original mit "addedItems"). Gepinnte Items ueberstimmen alle Such-
-- und Tag-Regeln; ein Item kann nur in EINER Kategorie gepinnt sein --
-- erneutes Ziehen woanders hin verschiebt den Pin.
function B.AssignCursorToCategory(catName)
    local kind, itemID, link = GetCursorInfo()
    if kind ~= "item" or not itemID then return false end
    -- Pin aus allen anderen Kategorien entfernen
    for _, r in ipairs(B.Config().rules) do
        if r.items then r.items[itemID] = nil end
    end
    local rule = FindOrCreateRule(catName)
    rule.items = rule.items or {}
    rule.items[itemID] = true
    ClearCursor()   -- Item bleibt physisch liegen, nur die Zuordnung wandert
    B.Log("Item gepinnt: "..(link and link:match("%[(.-)%]") or itemID)
          .." -> Kategorie '"..catName.."'")
    if B.RefreshAll then B.RefreshAll() end
    return true
end

-- entry = {l, c, t, q}; liefert Kategorienamen.
-- Wie das Original: 1) gepinnte Items (ueberstimmen alles),
-- 2) Regeln in Prioritaetsreihenfolge (Tags oder Suchausdruck --
-- Konflikte loest die Reihenfolge, kein Eindeutigkeits-Zwang),
-- 3) Fallback Itemtyp.
function B.Categorize(entry)
    local cfg = B.Config()
    local id = S.ItemID(entry.l)

    -- 1) Pins zuerst
    if id then
        for _, rule in ipairs(cfg.rules) do
            if rule.items and rule.items[id] then return rule.name end
        end
    end

    -- 2) Regeln nach Prioritaet
    local itemTags
    for _, rule in ipairs(cfg.rules) do
        if rule.tags and #rule.tags > 0 then
            itemTags = itemTags or B.GetItemTags(entry.l)
            for _, tag in ipairs(itemTags) do
                if RuleHasTag(rule, tag) then return rule.name end
            end
        end
        if rule.query and rule.query ~= "" then
            if S.Search.Matches(entry, rule.query) then return rule.name end
        end
    end

    -- 3) Fallback
    local _, _, _, _, _, itemType = GetItemInfo(entry.l or "")
    return itemType or (MISCELLANEOUS or "Miscellaneous")
end

function B.IsCategoryHidden(cat)
    return B.Config().hiddenCats[cat] == true
end

---------------------------------------------------------------------------
-- Import/Export: Regeln als Textstring (zum Teilen zwischen Charakteren
-- oder Spielern). Format: name=query;;name=query;;...
---------------------------------------------------------------------------
-- Format je Regel:  name||tag1,tag2||query||id1:id2   (Regeln mit ;;)
function B.ExportRules()
    local parts = {}
    for _, r in ipairs(B.Config().rules) do
        local ids = {}
        for id in pairs(r.items or {}) do ids[#ids+1] = id end
        table.sort(ids)
        parts[#parts+1] = r.name.."||"..table.concat(r.tags or {}, ",")
                          .."||"..(r.query or "")
                          .."||"..table.concat(ids, ":")
                          .."||"..(r.section or "")
    end
    return table.concat(parts, ";;")
end

function B.ImportRules(str)
    local rules = B.Config().rules
    local count = 0
    for chunk in (str or ""):gmatch("[^;][^;]*") do
        local name, tagStr, query, idStr, secStr =
            chunk:match("^(.-)||(.-)||(.-)||(.-)||(.*)$")
        if not name then
            name, tagStr, query, idStr = chunk:match("^(.-)||(.-)||(.-)||(.*)$")
        end
        if not name then
            name, tagStr, query = chunk:match("^(.-)||(.-)||(.*)$")
        end
        if not name then   -- Altformat: name=query
            name, query = chunk:match("^(.-)=(.+)$")
            tagStr = ""
        end
        if name and name ~= "" then
            local tags = {}
            for tag in (tagStr or ""):gmatch("[^,]+") do
                tags[#tags+1] = tag:lower():match("^%s*(.-)%s*$")
            end
            local items
            for id in (idStr or ""):gmatch("[^:]+") do
                items = items or {}
                if tonumber(id) then items[tonumber(id)] = true end
            end
            rules[#rules+1] = {name = name, tags = tags, items = items,
                               query = (query and query ~= "" and query:lower() or nil),
                               section = (secStr and secStr ~= "" and secStr or nil)}
            count = count + 1
        end
    end
    return count
end

---------------------------------------------------------------------------
-- Kategorien-Editor: Zwei-Spalten-Layout wie im Original.
-- Links: priorisierte Liste aller Kategorien (hoch/runter, Klick waehlt).
-- Rechts: Bearbeiten-Panel (Name, Tags, Suche, Ausblenden, Drop-Ziel).
-- Unten links: Import/Export.
---------------------------------------------------------------------------
local RULE_ROWS  = 14
local RULE_ROW_H = 20
local dialog
local editIdx    -- gewaehlte Regel im Bearbeiten-Panel (nil = neue)

local RefreshDialog   -- forward

local function MoveRule(idx, delta)
    local rules = B.Config().rules
    local target = idx + delta
    if rules[idx] and rules[target] then
        rules[idx], rules[target] = rules[target], rules[idx]
        if editIdx == idx then editIdx = target
        elseif editIdx == target then editIdx = idx end
        RefreshDialog()
        if B.RefreshAll then B.RefreshAll() end
    end
end

local function LoadEditPane()
    local d = dialog
    if not d then return end
    local r = editIdx and B.Config().rules[editIdx]
    if r then
        d.nameBox:SetText(r.name)
        d.tagBox:SetText(table.concat(r.tags or {}, ", "))
        d.qBox:SetText(r.query or "")
        d.secBox:SetText(r.section or "")
        d.hiddenCB:SetChecked(B.Config().hiddenCats[r.name] and true or false)
        d.saveBtn:SetText(SAVE or "Speichern")
        d.delBtn:Show()
        -- gepinnte Items anzeigen
        local n = 0
        for _ in pairs(r.items or {}) do n = n + 1 end
        if n > 0 then
            d.pinText:SetText("Gepinnte Items: "..n)
            d.pinClear:Show()
        else
            d.pinText:SetText("Gepinnte Items: keine")
            d.pinClear:Hide()
        end
    else
        d.nameBox:SetText("")
        d.tagBox:SetText("")
        d.qBox:SetText("")
        d.secBox:SetText("")
        d.hiddenCB:SetChecked(false)
        d.saveBtn:SetText(ADD or "Hinzufuegen")
        d.delBtn:Hide()
        d.pinText:SetText("")
        d.pinClear:Hide()
    end
end

RefreshDialog = function()
    local d = dialog
    if not (d and d:IsShown()) then return end
    local rules  = B.Config().rules
    local offset = FauxScrollFrame_GetOffset(d.scroll)
    FauxScrollFrame_Update(d.scroll, #rules, RULE_ROWS, RULE_ROW_H)
    for i = 1, RULE_ROWS do
        local row = d.rows[i]
        local r   = rules[i + offset]
        if r then
            row.idx = i + offset
            local hidden = B.Config().hiddenCats[r.name]
            local color = hidden and "|cff777777" or
                          (row.idx == editIdx and "|cff33ff33" or "|cffffcc00")
            row.text:SetText(color..r.name.."|r"..(hidden and " |cffff5555(aus)|r" or ""))
            row:Show()
        else
            row:Hide()
        end
    end
    LoadEditPane()
end

-- Baut das Kategorien-Panel IN einen Container (Reiter des
-- Anpassen-Fensters); kein eigenes Fenster mehr.
function B.BuildCategoriesPanel(parent)
    if dialog then return end
    local d = CreateFrame("Frame", "Baganator335CatPanel", parent)
    d:SetAllPoints(parent)
    dialog = d

    ------------------------------------------------------------------
    -- LINKS: Liste (Prioritaet = Reihenfolge)
    ------------------------------------------------------------------
    local listTop = -6
    local listBG = CreateFrame("Frame", nil, d)
    listBG:SetPoint("TOPLEFT", d, "TOPLEFT", 12, listTop)
    listBG:SetWidth(268)
    listBG:SetHeight(RULE_ROWS * RULE_ROW_H + 8)
    listBG:SetBackdrop(B.PANEL_BD)
    listBG:SetBackdropColor(0, 0, 0, 0.5)
    listBG:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

    local scroll = CreateFrame("ScrollFrame", "Baganator335CatScroll", listBG, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", listBG, "TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", listBG, "BOTTOMRIGHT", -24, 4)
    scroll:SetScript("OnVerticalScroll", function(self, off)
        FauxScrollFrame_OnVerticalScroll(self, off, RULE_ROW_H, RefreshDialog)
    end)
    d.scroll = scroll

    d.rows = {}
    for i = 1, RULE_ROWS do
        local row = CreateFrame("Button", nil, listBG)
        row:SetWidth(238); row:SetHeight(RULE_ROW_H)
        row:SetPoint("TOPLEFT", listBG, "TOPLEFT", 6, -4 - (i-1) * RULE_ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

        local up = CreateFrame("Button", nil, row)
        up:SetWidth(16); up:SetHeight(16)
        up:SetPoint("LEFT", row, "LEFT", 0, 0)
        up:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up")
        up:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        up:SetScript("OnClick", function() MoveRule(row.idx, -1) end)

        local down = CreateFrame("Button", nil, row)
        down:SetWidth(16); down:SetHeight(16)
        down:SetPoint("LEFT", up, "RIGHT", 0, 0)
        down:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        down:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        down:SetScript("OnClick", function() MoveRule(row.idx, 1) end)

        local text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetPoint("LEFT", down, "RIGHT", 5, 0)
        text:SetJustifyH("LEFT")
        row.text = text

        -- Klick: auswaehlen; mit Item auf dem Cursor: Tags zuweisen
        local function RowAction(self)
            local r = B.Config().rules[self.idx]
            if not r then return end
            if CursorHasItem() then
                B.AssignCursorToCategory(r.name)
            else
                editIdx = self.idx
            end
            RefreshDialog()
        end
        row:SetScript("OnClick", RowAction)
        row:SetScript("OnReceiveDrag", RowAction)
        row:Hide()
        d.rows[i] = row
    end

    -- Import/Export unten links (gemeinsames Textfenster)
    local ioBox
    local function ShowIO(mode)
        if not ioBox then
            local w = CreateFrame("Frame", "Baganator335CatIO", UIParent)
            w:SetWidth(420); w:SetHeight(140)
            w:SetPoint("CENTER")
            B.StyleWindow(w)
            w:SetFrameStrata("FULLSCREEN_DIALOG")
            tinsert(UISpecialFrames, "Baganator335CatIO")
            local xb2 = CreateFrame("Button", nil, w, "UIPanelCloseButton")
            xb2:SetPoint("TOPRIGHT", w, "TOPRIGHT", 2, 2)
            w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            w.title:SetPoint("TOP", w, "TOP", 0, -10)
            local sf = CreateFrame("ScrollFrame", "Baganator335CatIOScroll", w, "UIPanelScrollFrameTemplate")
            sf:SetPoint("TOPLEFT", w, "TOPLEFT", 12, -28)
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
            ioBox = w
        end
        ioBox:Show()
        if mode == "export" then
            ioBox.title:SetText("Export -- Strg+C kopiert")
            ioBox.editBox:SetText(B.ExportRules())
            ioBox.editBox:HighlightText()
            ioBox.okBtn:SetText(CLOSE or "Schliessen")
            ioBox.okBtn:SetScript("OnClick", function() ioBox:Hide() end)
        else
            ioBox.title:SetText("Import -- String einfuegen")
            ioBox.editBox:SetText("")
            ioBox.okBtn:SetText("Importieren")
            ioBox.okBtn:SetScript("OnClick", function()
                local n = B.ImportRules(ioBox.editBox:GetText())
                print("|cff33aaff[Baganator335]|r "..n.." Regel(n) importiert.")
                ioBox:Hide()
                RefreshDialog()
                if B.RefreshAll then B.RefreshAll() end
            end)
        end
        ioBox.editBox:SetFocus()
    end

    local impBtn = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    impBtn:SetWidth(90); impBtn:SetHeight(20)
    impBtn:SetPoint("TOPLEFT", listBG, "BOTTOMLEFT", 0, -8)
    impBtn:SetText("Import")
    impBtn:SetScript("OnClick", function() ShowIO("import") end)

    local expBtn = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    expBtn:SetWidth(90); expBtn:SetHeight(20)
    expBtn:SetPoint("LEFT", impBtn, "RIGHT", 6, 0)
    expBtn:SetText("Export")
    expBtn:SetScript("OnClick", function() ShowIO("export") end)

    ------------------------------------------------------------------
    -- RECHTS: Bearbeiten-Panel
    ------------------------------------------------------------------
    local paneX = 300
    local editTitle = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    editTitle:SetPoint("TOPLEFT", d, "TOPLEFT", paneX + 100, listTop - 2)
    editTitle:SetText("Bearbeiten")

    local function Label(text, dy)
        local l = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", d, "TOPLEFT", paneX, dy)
        l:SetText(text)
        l:SetTextColor(0.7, 0.7, 0.7)
        return l
    end

    Label("Name", listTop - 24)
    d.nameBox = CreateFrame("EditBox", "Baganator335CatName", d, "InputBoxTemplate")
    d.nameBox:SetWidth(280); d.nameBox:SetHeight(20)
    d.nameBox:SetPoint("TOPLEFT", d, "TOPLEFT", paneX + 6, listTop - 38)
    d.nameBox:SetAutoFocus(false); d.nameBox:SetMaxLetters(30)

    Label("Tags (Komma-getrennt, z.B. kopf, platte, waffe)", listTop - 64)
    d.tagBox = CreateFrame("EditBox", "Baganator335CatTags", d, "InputBoxTemplate")
    d.tagBox:SetWidth(280); d.tagBox:SetHeight(20)
    d.tagBox:SetPoint("TOPLEFT", d, "TOPLEFT", paneX + 6, listTop - 78)
    d.tagBox:SetAutoFocus(false); d.tagBox:SetMaxLetters(150)

    Label("Suche (optional, z.B. trank | essen, >200 & boe)", listTop - 104)
    d.qBox = CreateFrame("EditBox", "Baganator335CatQuery", d, "InputBoxTemplate")
    d.qBox:SetWidth(280); d.qBox:SetHeight(20)
    d.qBox:SetPoint("TOPLEFT", d, "TOPLEFT", paneX + 6, listTop - 118)
    d.qBox:SetAutoFocus(false); d.qBox:SetMaxLetters(80)

    Label("Ober-Gruppe (optional, z.B. Ausruestung, Handwerk)", listTop - 144)
    d.secBox = CreateFrame("EditBox", "Baganator335CatSection", d, "InputBoxTemplate")
    d.secBox:SetWidth(280); d.secBox:SetHeight(20)
    d.secBox:SetPoint("TOPLEFT", d, "TOPLEFT", paneX + 6, listTop - 158)
    d.secBox:SetAutoFocus(false); d.secBox:SetMaxLetters(30)

    -- Ausblenden
    d.hiddenCB = CreateFrame("CheckButton", nil, d)
    d.hiddenCB:SetWidth(20); d.hiddenCB:SetHeight(20)
    d.hiddenCB:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    d.hiddenCB:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
    d.hiddenCB:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
    d.hiddenCB:SetPoint("TOPLEFT", d, "TOPLEFT", paneX, listTop - 184)
    local hlbl = d.hiddenCB:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hlbl:SetPoint("LEFT", d.hiddenCB, "RIGHT", 4, 0)
    hlbl:SetText("Ausblenden (Kategorie nicht anzeigen)")
    d.hiddenCB:SetHitRectInsets(0, -(hlbl:GetStringWidth() + 8), 0, 0)

    -- Drop-Ziel
    local drop = CreateFrame("Button", nil, d)
    drop:SetWidth(280); drop:SetHeight(26)
    drop:SetPoint("TOPLEFT", d, "TOPLEFT", paneX, listTop - 210)
    drop:SetBackdrop(B.PANEL_BD)
    drop:SetBackdropColor(0.1, 0.2, 0.1, 0.8)
    drop:SetBackdropBorderColor(0.3, 0.6, 0.3, 1)
    local dropLbl = drop:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dropLbl:SetPoint("CENTER")
    dropLbl:SetText("Item hierher ziehen -> in Kategorie pinnen")
    dropLbl:SetTextColor(0.6, 0.9, 0.6)

    -- Pin-Anzeige + Leeren
    d.pinText = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    d.pinText:SetPoint("TOPLEFT", drop, "BOTTOMLEFT", 2, -4)
    d.pinText:SetTextColor(0.6, 0.6, 0.6)
    d.pinClear = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    d.pinClear:SetWidth(60); d.pinClear:SetHeight(16)
    d.pinClear:SetPoint("LEFT", d.pinText, "RIGHT", 8, 0)
    d.pinClear:SetText("Leeren")
    d.pinClear:SetScript("OnClick", function()
        local r = editIdx and B.Config().rules[editIdx]
        if r then
            r.items = nil
            RefreshDialog()
            if B.RefreshAll then B.RefreshAll() end
        end
    end)
    d.pinClear:Hide()
    local function DropItem()
        local name = d.nameBox:GetText()
        if name == "" then
            print("|cff33aaff[Baganator335]|r Erst Kategorie waehlen oder Namen eintragen.")
            return
        end
        if B.AssignCursorToCategory(name) then
            for i, r in ipairs(B.Config().rules) do
                if r.name == name then editIdx = i end
            end
            RefreshDialog()
        end
    end
    drop:SetScript("OnReceiveDrag", DropItem)
    drop:SetScript("OnClick", DropItem)

    -- Aktionen: Neu / Speichern / Loeschen
    local newBtn = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    newBtn:SetWidth(70); newBtn:SetHeight(20)
    newBtn:SetPoint("TOPLEFT", d, "TOPLEFT", paneX, listTop - 258)
    newBtn:SetText(NEW or "Neu")
    newBtn:SetScript("OnClick", function()
        editIdx = nil
        RefreshDialog()
        d.nameBox:SetFocus()
    end)

    d.saveBtn = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    d.saveBtn:SetWidth(100); d.saveBtn:SetHeight(20)
    d.saveBtn:SetPoint("LEFT", newBtn, "RIGHT", 6, 0)
    local function SaveRule()
        local name = d.nameBox:GetText()
        if name == "" then return end
        local tags = {}
        for tag in d.tagBox:GetText():gmatch("[^,]+") do
            local t = tag:lower():match("^%s*(.-)%s*$")
            if t ~= "" then tags[#tags+1] = t end
        end
        local query = d.qBox:GetText()
        local rules = B.Config().rules
        local rule
        if editIdx and rules[editIdx] then
            rule = rules[editIdx]
            -- bei Umbenennung den Ausblenden-Status mitnehmen
            if rule.name ~= name then
                B.Config().hiddenCats[name] = B.Config().hiddenCats[rule.name]
                B.Config().hiddenCats[rule.name] = nil
            end
        else
            rule = {}
            rules[#rules+1] = rule
            editIdx = #rules
        end
        rule.name  = name
        rule.tags  = tags   -- Konflikte loest die Prioritaet (Reihenfolge)
        rule.query = (query ~= "" and query:lower() or nil)
        local sec  = d.secBox:GetText()
        rule.section = (sec ~= "" and sec or nil)
        B.Config().hiddenCats[name] = d.hiddenCB:GetChecked() and true or nil
        RefreshDialog()
        if B.RefreshAll then B.RefreshAll() end
    end
    d.saveBtn:SetScript("OnClick", SaveRule)
    d.nameBox:SetScript("OnEnterPressed", SaveRule)
    d.tagBox:SetScript("OnEnterPressed", SaveRule)
    d.qBox:SetScript("OnEnterPressed", SaveRule)
    d.nameBox:SetScript("OnEscapePressed", d.nameBox.ClearFocus)
    d.tagBox:SetScript("OnEscapePressed", d.tagBox.ClearFocus)
    d.qBox:SetScript("OnEscapePressed", d.qBox.ClearFocus)

    d.delBtn = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    d.delBtn:SetWidth(90); d.delBtn:SetHeight(20)
    d.delBtn:SetPoint("LEFT", d.saveBtn, "RIGHT", 6, 0)
    d.delBtn:SetText("|cffff3333"..(DELETE or "Loeschen").."|r")
    d.delBtn:SetScript("OnClick", function()
        if editIdx and B.Config().rules[editIdx] then
            table.remove(B.Config().rules, editIdx)
            editIdx = nil
            RefreshDialog()
            if B.RefreshAll then B.RefreshAll() end
        end
    end)

    local hint = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("BOTTOMLEFT", d, "BOTTOMLEFT", paneX, 14)
    hint:SetWidth(290)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(0.5, 0.5, 0.5)
    hint:SetText("Reihenfolge = Prioritaet (oben gewinnt). Gepinnte Items ueberstimmen alle Regeln. Item im Inventar auf einen Kategorie-Titel ziehen pinnt es dorthin.")

    d:SetScript("OnShow", RefreshDialog)
end

B.RefreshCatDialog = function() RefreshDialog() end

-- Oeffnet das Anpassen-Fenster direkt auf dem Kategorien-Reiter
function B.ToggleCatDialog()
    if B.OpenOptions then B.OpenOptions("categories") end
end
