---------------------------------------------------------------------------
-- Baganator335 - Views
-- Taschen- und Bankfenster: Kategorien-Ansicht (Flow-Layout) und
-- Single-Ansicht, Suche (Syndicator335-Syntax), Charakterauswahl mit
-- Offline-Ansicht, Taschenleiste, Geld, "Neu"-Kategorie, Icon-Details.
---------------------------------------------------------------------------
local B = Baganator335
local S = Syndicator335
local Log, Guard = B.Log, B.Guard

-- Layout-Konstanten (werden bei PLAYER_LOGIN aus der Config gesetzt)
local COLS, BTN = 12, 37
local BTN_PAD   = 2
local PAD       = 10
local TITLE_H   = 24
local SEARCH_H  = 24
local HEADER_H  = 16
local WIDTH     = 0

local bagView, bankView   -- angelegt bei PLAYER_LOGIN

---------------------------------------------------------------------------
-- "Neu"-Erkennung: steigt die Anzahl einer ItemID, gilt sie fuer
-- recentSecs als neu (gruener Rand + Temp-Kategorie ganz oben)
---------------------------------------------------------------------------
-- Beides wird PRO CHARAKTER in der Config persistiert, damit nach einem
-- Relog nicht alles als "neu" gilt. Ablaufzeiten via time() (Epoche),
-- nicht GetTime() (Systemlaufzeit, ueberlebt keinen Neustart).
local recentItems = {}
local baseline    = {}

local function LoadRecentState()
    local cfg = B.Config()
    cfg.newState = cfg.newState or {}
    local key = Syndicator335.CharKey()
    local st = cfg.newState[key]
    if not st then
        st = {baseline = {}, recent = {}}
        cfg.newState[key] = st
    end
    baseline    = st.baseline   -- direkte Referenzen -> speichert automatisch
    recentItems = st.recent
end

local function CountBagItems()
    local t = {}
    for _, bag in ipairs(B.PLAYER_BAGS) do
        for slot = 1, GetContainerNumSlots(bag) or 0 do
            local link = GetContainerItemLink(bag, slot)
            local id = S.ItemID(link)
            if id then
                local _, cnt = GetContainerItemInfo(bag, slot)
                t[id] = (t[id] or 0) + (cnt or 1)
            end
        end
    end
    return t
end

local function UpdateRecent()
    local counts = CountBagItems()
    if next(baseline) == nil then
        -- allererster Scan dieses Charakters: als Basis uebernehmen,
        -- NICHTS als neu markieren
        for id, cnt in pairs(counts) do baseline[id] = cnt end
        return
    end
    for id, cnt in pairs(counts) do
        if cnt > (baseline[id] or 0) then
            recentItems[id] = time() + B.Config().recentSecs
        end
        baseline[id] = cnt
    end
end

local function IsRecent(id)
    local exp = id and recentItems[id]
    return exp and exp > time()
end

local function ExpireRecent()
    local now, changed = time(), false
    for id, exp in pairs(recentItems) do
        if exp <= now then recentItems[id] = nil; changed = true end
    end
    return changed
end

---------------------------------------------------------------------------
-- View-Fabrik
---------------------------------------------------------------------------
local function CreateView(name, titleText, bagIDs)
    local view = { bags = bagIDs, buttons = {}, obuttons = {}, headers = {},
                   sheaders = {}, bagParents = {},
                   nBtn = 0, nOBtn = 0, nHdr = 0, nSHdr = 0,
                   defaultTitle = titleText }

    local f = CreateFrame("Frame", name, UIParent)
    f:SetWidth(WIDTH)
    f:SetHeight(200)
    B.MakeMovable(f, name)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    B.StyleWindow(f)
    f:Hide()
    view.f = f
    tinsert(UISpecialFrames, name)

    view.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    view.title:SetPoint("TOP", f, "TOP", 0, -(PAD - 2))
    view.title:SetText(titleText)

    view.freeText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    view.freeText:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 24, -(PAD - 1))
    view.freeText:SetTextColor(0.6, 0.6, 0.6)

    local xb = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    xb:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 2)

    -- Pro Tasche ein Parent mit SetID(bag): dadurch funktionieren
    -- Blizzards Template-Handler (Tooltip, Benutzen, Verschieben,
    -- Verkaufen beim Haendler) ohne eigenen Code.
    for _, bag in ipairs(bagIDs) do
        local p = CreateFrame("Frame", name.."Bag"..bag, f)
        p:SetID(bag)
        view.bagParents[bag] = p
    end

    return view
end

---------------------------------------------------------------------------
-- Button-Pools
---------------------------------------------------------------------------
local function AcquireButton(view, bag)
    view.nBtn = view.nBtn + 1
    local btn = view.buttons[view.nBtn]
    if not btn then
        btn = CreateFrame("Button", view.f:GetName().."Item"..view.nBtn,
                          view.bagParents[bag], "ContainerFrameItemButtonTemplate")
        btn:SetWidth(BTN); btn:SetHeight(BTN)
        local ilvl = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        ilvl:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
        ilvl:Hide()
        btn.ilvl = ilvl
        view.buttons[view.nBtn] = btn
    else
        btn:SetParent(view.bagParents[bag])
    end
    btn:Show()
    return btn
end

-- Offline-Anzeige-Buttons: Icon/Anzahl/Rand/Tooltip, kein Klicken
local function AcquireOfflineButton(view)
    view.nOBtn = view.nOBtn + 1
    local btn = view.obuttons[view.nOBtn]
    if not btn then
        btn = CreateFrame("Button", view.f:GetName().."OItem"..view.nOBtn,
                          view.f, "ItemButtonTemplate")
        btn:SetWidth(BTN); btn:SetHeight(BTN)
        btn:SetScript("OnEnter", function(self)
            if self.link then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(self.link)
                GameTooltip:Show()
            end
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        view.obuttons[view.nOBtn] = btn
    end
    btn:Show()
    return btn
end

-- Kategorie-Ueberschriften sind Buttons: ein Item darauf ziehen weist
-- dessen Tags der Kategorie zu (= Item wandert in diese Kategorie).
-- Section-Header (Ober-Gruppe): volle Breite, Einklapp-Pfeil,
-- Trennlinie -- wie die "Equipment"/"Crafting"-Zeilen im Original
local function AcquireSectionHeader(view)
    view.nSHdr = view.nSHdr + 1
    local h = view.sheaders[view.nSHdr]
    if not h then
        h = CreateFrame("Button", nil, view.f)
        h:SetHeight(20)
        h.line = h:CreateTexture(nil, "ARTWORK")
        h.line:SetHeight(1)
        h.line:SetPoint("TOPLEFT", h, "TOPLEFT", 0, 0)
        h.line:SetPoint("TOPRIGHT", h, "TOPRIGHT", 0, 0)
        h.line:SetTexture(0.4, 0.4, 0.45, 0.6)
        h.lbl = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h.lbl:SetPoint("LEFT", h, "LEFT", 2, -2)
        h.lbl:SetTextColor(1, 0.82, 0)
        h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        h:SetScript("OnClick", function(self)
            local cc = B.Config().sectionCollapsed
            cc[self.section] = not cc[self.section] or nil
            B.RefreshAll()
        end)
        view.sheaders[view.nSHdr] = h
    end
    h:Show()
    return h
end

local function AcquireHeader(view)
    view.nHdr = view.nHdr + 1
    local h = view.headers[view.nHdr]
    if not h then
        h = CreateFrame("Button", nil, view.f)
        h:SetHeight(HEADER_H)
        h.lbl = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.lbl:SetPoint("LEFT", h, "LEFT", 0, 0)
        h.lbl:SetTextColor(1, 0.82, 0)
        h:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        h.SetText = function(self, text)
            self.lbl:SetText(text)
            self:SetWidth(math.max(40, self.lbl:GetStringWidth() + 8))
        end
        local function DropOnHeader(self)
            if self.cat and self.catAssignable and CursorHasItem() then
                B.AssignCursorToCategory(self.cat)
            end
        end
        h:SetScript("OnClick", DropOnHeader)
        h:SetScript("OnReceiveDrag", DropOnHeader)
        view.headers[view.nHdr] = h
    end
    h:Show()
    return h
end

---------------------------------------------------------------------------
-- Buttons befuellen
---------------------------------------------------------------------------
-- Qualitaets-/Neu-Rand als eigene Overlay-Textur.
-- WICHTIG (3.3.5a/Ascension): GetNormalTexture() ist auf diesem Client
-- unzuverlaessig (liefert nil) -> nie darauf bauen.
local function EnsureBorder(btn)
    if btn.qborder then return btn.qborder end
    local t = btn:CreateTexture(nil, "OVERLAY")
    t:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    t:SetBlendMode("ADD")
    t:SetWidth(BTN * 1.7); t:SetHeight(BTN * 1.7)
    t:SetPoint("CENTER")
    t:Hide()
    btn.qborder = t
    return t
end

---------------------------------------------------------------------------
-- Transmog-Punkt: lila Markierung oben rechts, wenn das Aussehen noch
-- nicht in der Sammlung ist. Ascension-APIs sind undokumentiert -> wir
-- tasten bekannte Kandidaten zur Laufzeit ab; ohne API bleibt der Punkt
-- aus (einmalige Log-Meldung).
---------------------------------------------------------------------------
local VISIBLE_SLOTS = {
    INVTYPE_HEAD=true, INVTYPE_SHOULDER=true, INVTYPE_BODY=true,
    INVTYPE_CHEST=true, INVTYPE_ROBE=true, INVTYPE_WAIST=true,
    INVTYPE_LEGS=true, INVTYPE_FEET=true, INVTYPE_WRIST=true,
    INVTYPE_HAND=true, INVTYPE_CLOAK=true, INVTYPE_WEAPON=true,
    INVTYPE_SHIELD=true, INVTYPE_2HWEAPON=true,
    INVTYPE_WEAPONMAINHAND=true, INVTYPE_WEAPONOFFHAND=true,
    INVTYPE_HOLDABLE=true, INVTYPE_RANGED=true, INVTYPE_THROWN=true,
    INVTYPE_RANGEDRIGHT=true, INVTYPE_TABARD=true,
}

local tmogCache = {}
local tmogAPIWarned = false

local function TmogQuery(itemID)
    -- bekannte API-Kandidaten (Retail-Backports + Ascension-eigene)
    if C_TransmogCollection and C_TransmogCollection.PlayerHasTransmog then
        local ok, res = pcall(C_TransmogCollection.PlayerHasTransmog, itemID)
        if ok then return res end
    end
    if C_AppearanceCollection then
        local f = C_AppearanceCollection.IsAppearanceCollected
               or C_AppearanceCollection.PlayerHasAppearance
               or C_AppearanceCollection.HasAppearance
        if f then
            local ok, res = pcall(f, itemID)
            if ok then return res end
        end
    end
    if type(IsCollectedAppearance) == "function" then
        local ok, res = pcall(IsCollectedAppearance, itemID)
        if ok then return res end
    end
    if not tmogAPIWarned then
        tmogAPIWarned = true
        Log("Transmog: keine Sammlungs-API gefunden -- Punkt deaktiviert")
    end
    return nil
end

-- true = Aussehen fehlt noch in der Sammlung
local function IsTransmogMissing(link)
    local id = S.ItemID(link)
    if not id then return false end
    local cached = tmogCache[id]
    if cached ~= nil then return cached end
    local _, _, _, _, _, _, _, _, equipLoc = GetItemInfo(link)
    local missing = false
    if equipLoc and VISIBLE_SLOTS[equipLoc] then
        local known = TmogQuery(id)
        if known ~= nil then missing = not known end
    end
    tmogCache[id] = missing
    return missing
end

local function ApplyTmogDot(btn, link)
    if B.Config().showTmogDot and link and IsTransmogMissing(link) then
        if not btn.tmogDot then
            local t = btn:CreateTexture(nil, "OVERLAY")
            t:SetWidth(8); t:SetHeight(8)
            t:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -3, -3)
            t:SetTexture("Interface\\Buttons\\WHITE8X8")
            t:SetVertexColor(0.65, 0.25, 0.95, 1)
            btn.tmogDot = t
        end
        btn.tmogDot:Show()
    elseif btn.tmogDot then
        btn.tmogDot:Hide()
    end
end
B.ApplyTmogDot = ApplyTmogDot   -- auch fuer die Gildenbank

local function ApplyBorder(btn, quality, isNew)
    local t = EnsureBorder(btn)
    if isNew then
        t:SetVertexColor(0.2, 1, 0.2, 0.9)
        t:Show()
    elseif quality and quality > 1 then
        local r, g, b = GetItemQualityColor(quality)
        t:SetVertexColor(r, g, b, 0.8)
        t:Show()
    else
        t:Hide()
    end
end

---------------------------------------------------------------------------
-- Transmog-Punkt (lila, oben rechts): Item-Aussehen noch nicht in der
-- Sammlung. Die Transmog-API ist Ascension-custom -> Auto-Erkennung
-- probiert bekannte Kandidaten durch; Ergebnis steht im /bag335 log.
---------------------------------------------------------------------------
-- Erkennung per Tooltip-Scan: Ascension schreibt den Sammel-Status als
-- Textzeile ins Tooltip ("You've collected this appearance" bzw.
-- "Hold CTRL + ALT and Click to collect this appearance ...").
-- Ein unsichtbares Scan-Tooltip liest diese Zeilen aus.
local scanTip
local tmogCache = {}   -- [itemID] = "collected" | "missing" | "none"

function B.WipeTmogCache()
    wipe(tmogCache)
end

local function GetTmogState(link)
    local id = S.ItemID(link)
    if not id then return nil end
    local cached = tmogCache[id]
    if cached then return cached end

    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "Baganator335ScanTip", nil, "GameTooltipTemplate")
        scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    scanTip:ClearLines()
    scanTip:SetHyperlink(link)

    local state = "none"   -- keine Appearance-Zeile = nicht transmoggbar
    for i = 1, scanTip:NumLines() do
        local line = _G["Baganator335ScanTipTextLeft"..i]
        local text = line and line:GetText()
        if text then
            text = text:lower()
            -- Reihenfolge wichtig: "collected this appearance" steckt
            -- NICHT in der "collect this appearance"-Zeile
            if text:find("collected this appearance", 1, true) then
                state = "collected"
                break
            elseif text:find("collect this appearance", 1, true) then
                state = "missing"
                break
            end
        end
    end
    tmogCache[id] = state
    return state
end

function B.InitTmogAPI()
    Log("Transmog: Tooltip-Scan aktiv")
end

local function ApplyTmogDot(btn, link)
    if not btn.tmogDot then
        local t = btn:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetWidth(8); t:SetHeight(8)
        t:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -2, -2)
        t:SetTexture(0.7, 0.25, 0.95, 1)   -- lila
        t:Hide()
        btn.tmogDot = t
    end
    if link and GetTmogState(link) == "missing" then
        btn.tmogDot:Show()
    else
        btn.tmogDot:Hide()
    end
end

local function ApplyILvl(btn, link, quality)
    if not btn.ilvl then return end
    if B.Config().showILvl then
        local _, _, _, iLvl, _, _, _, _, equipLoc = GetItemInfo(link or "")
        if iLvl and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_BAG" then
            local r, g, b = GetItemQualityColor(quality or 1)
            btn.ilvl:SetText(iLvl)
            btn.ilvl:SetTextColor(r, g, b)
            btn.ilvl:Show()
            return
        end
    end
    btn.ilvl:Hide()
end

local function FillLiveButton(btn, bag, slot, query)
    btn:SetID(slot)
    local texture, count, locked, quality = GetContainerItemInfo(bag, slot)
    local link = GetContainerItemLink(bag, slot)

    SetItemButtonTexture(btn, texture)
    SetItemButtonCount(btn, count)
    SetItemButtonDesaturated(btn, locked or (B.Config().greyJunk and quality == 0))

    ApplyBorder(btn, quality, IsRecent(S.ItemID(link)))
    ApplyILvl(btn, link, quality)
    ApplyTmogDot(btn, link)

    local cd = _G[btn:GetName().."Cooldown"]
    if cd then
        CooldownFrame_SetTimer(cd, GetContainerItemCooldown(bag, slot))
    end

    if query and query ~= "" then
        btn:SetAlpha(link and S.Search.Matches({l=link, c=count, q=quality}, query) and 1 or 0.25)
    else
        btn:SetAlpha(1)
    end
end

local function FillOfflineButton(btn, it, query)
    btn.link = it.l
    if it.isEmpty then
        SetItemButtonTexture(btn, nil)
        local cnt = _G[btn:GetName().."Count"]
        if cnt then cnt:SetText(it.free); cnt:Show() end
    else
        SetItemButtonTexture(btn, it.t or "Interface\\Icons\\INV_Misc_QuestionMark")
        SetItemButtonCount(btn, it.c)
    end
    ApplyBorder(btn, it.q, false)
    ApplyTmogDot(btn, it.l)
    if query and query ~= "" and not it.isEmpty then
        btn:SetAlpha(S.Search.Matches(it, query) and 1 or 0.25)
    else
        btn:SetAlpha(1)
    end
end

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------
local function RefreshImpl(view)
    if not view.f:IsShown() then return end
    local cfg = B.Config()

    for i = 1, view.nBtn  do view.buttons[i]:Hide()  end
    for i = 1, view.nOBtn do view.obuttons[i]:Hide() end
    for i = 1, view.nHdr  do view.headers[i]:Hide()  end
    for i = 1, view.nSHdr do view.sheaders[i]:Hide() end
    view.nBtn, view.nOBtn, view.nHdr, view.nSHdr = 0, 0, 0, 0

    -- Offline-Daten aufloesen
    local off
    if view.offline then
        off = S.API.GetCharacter(view.offline.key)
        if not off then view.offline = nil end
    end
    if view.offline then
        view.title:SetText("|cffaaaaff"..view.offline.key..
            (view.offline.which == "bank" and "  ("..(BANK or "Bank")..")" or "").."|r")
    else
        view.title:SetText(view.defaultTitle)
    end

    local query  = (view.searchStr or ""):lower()
    local startY = -(PAD + TITLE_H + SEARCH_H)
    local y      = startY

    ------------------------------------------------------------------
    -- Datensammlung -> groups/order (+freie Plaetze)
    ------------------------------------------------------------------
    local groups, order = {}, {}
    local freeSlots, totalSlots = 0, 0
    local singleList   -- nur fuer Single-Ansicht (live)

    if off then
        local src = (view.offline.which == "bank") and off.bank or off.bags
        for _, b in pairs(src or {}) do
            totalSlots = totalSlots + (b.size or 0)
            local filled = 0
            for slot, e in pairs(b) do
                if type(slot) == "number" and type(e) == "table" and e.l then
                    filled = filled + 1
                    local cat = B.Categorize(e)
                    if not B.IsCategoryHidden(cat) then
                        if not groups[cat] then groups[cat] = {}; order[#order+1] = cat end
                        local it = {offline=true, l=e.l, c=e.c, t=e.t,
                                    q=e.q or 0,
                                    sortName=S.ItemName(e.l):lower()}
                        groups[cat][#groups[cat]+1] = it
                    end
                end
            end
            freeSlots = freeSlots + math.max(0, (b.size or 0) - filled)
        end
    elseif cfg.viewType == "single" then
        singleList = true
        for _, bag in ipairs(view.bags) do
            local n = GetContainerNumSlots(bag) or 0
            totalSlots = totalSlots + n
            for slot = 1, n do
                if not GetContainerItemLink(bag, slot) then
                    freeSlots = freeSlots + 1
                end
            end
        end
    else
        for _, bag in ipairs(view.bags) do
            local n = GetContainerNumSlots(bag) or 0
            totalSlots = totalSlots + n
            for slot = 1, n do
                local link = GetContainerItemLink(bag, slot)
                if link then
                    local _, count, _, quality = GetContainerItemInfo(bag, slot)
                    local entry = {l=link, c=count, q=quality}
                    local cat
                    if IsRecent(S.ItemID(link)) then
                        cat = B.RECENT_LABEL
                    else
                        cat = B.Categorize(entry)
                    end
                    if not B.IsCategoryHidden(cat) then
                        if not groups[cat] then groups[cat] = {}; order[#order+1] = cat end
                        groups[cat][#groups[cat]+1] = {
                            bag=bag, slot=slot, l=link, q=quality or 0,
                            sortName=S.ItemName(link):lower(),
                        }
                    end
                else
                    freeSlots = freeSlots + 1
                end
            end
        end
    end
    view.freeText:SetText(freeSlots.."/"..totalSlots)

    ------------------------------------------------------------------
    -- Layout
    ------------------------------------------------------------------
    if singleList then
        -- SINGLE: alle Slots inkl. leerer, Taschen-Reihenfolge
        local col = 0
        for _, bag in ipairs(view.bags) do
            for slot = 1, GetContainerNumSlots(bag) or 0 do
                local btn = AcquireButton(view, bag)
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", view.f, "TOPLEFT",
                             PAD + col * (BTN + BTN_PAD), y)
                FillLiveButton(btn, bag, slot, query)
                col = col + 1
                if col >= COLS then col = 0; y = y - (BTN + BTN_PAD) end
            end
        end
        if col > 0 then y = y - (BTN + BTN_PAD) end
    else
        -- KATEGORIEN: Items innerhalb der Gruppen VISUELL sortieren --
        -- nach der eingestellten Sortiermethode (Typ/Qualitaet/iLvl),
        -- unabhaengig von der physischen Position in der Tasche
        for _, cat in ipairs(order) do
            table.sort(groups[cat], function(a, b)
                local ka, kb = B.SortKey(a.l), B.SortKey(b.l)
                if ka ~= kb then return ka < kb end
                if a.sortName ~= b.sortName then return a.sortName < b.sortName end
                return false
            end)
        end

        -- Leer-Gruppe
        local emptyGroup = {}
        if off then
            if freeSlots > 0 then
                emptyGroup[1] = {offline=true, isEmpty=true, free=freeSlots, q=0}
            end
        else
            local seen = {}
            for _, bag in ipairs(view.bags) do
                local free, family = GetContainerNumFreeSlots(bag)
                family = family or 0
                if free and free > 0 then
                    local e = seen[family]
                    if not e then
                        local firstSlot
                        for slot = 1, GetContainerNumSlots(bag) or 0 do
                            if not GetContainerItemLink(bag, slot) then
                                firstSlot = slot; break
                            end
                        end
                        e = {bag=bag, slot=firstSlot, free=0, isEmpty=true, q=0}
                        seen[family] = e
                        emptyGroup[#emptyGroup+1] = e
                    end
                    e.free = e.free + free
                end
            end
        end
        local EMPTY_LABEL = EMPTY or "Empty"
        if #emptyGroup > 0 then
            groups[EMPTY_LABEL] = emptyGroup
            order[#order+1] = EMPTY_LABEL
        end

        -- Anzeige-Reihenfolge: "Neu" zuerst, dann die Regeln in
        -- PRIORITAETS-Reihenfolge (Editor-Liste!), Regeln mit gleicher
        -- Ober-Gruppe (Section) als gemeinsamer einklappbarer Block,
        -- dann unbekannte Fallback-Kategorien alphabetisch, "Leer" zuletzt.
        local cfgRules = B.Config().rules
        local present, usedCat, usedSection = {}, {}, {}
        for _, c in ipairs(order) do present[c] = true end

        local seq = {}   -- Bloecke: {cat=...} oder {section=..., cats={...}}
        if present[B.RECENT_LABEL] then
            seq[#seq+1] = {cat = B.RECENT_LABEL}
            usedCat[B.RECENT_LABEL] = true
        end
        for _, r in ipairs(cfgRules) do
            if r.section and r.section ~= "" then
                if not usedSection[r.section] then
                    usedSection[r.section] = true
                    local cats = {}
                    for _, r2 in ipairs(cfgRules) do
                        if r2.section == r.section and present[r2.name]
                           and not usedCat[r2.name] then
                            cats[#cats+1] = r2.name
                            usedCat[r2.name] = true
                        end
                    end
                    if #cats > 0 then
                        seq[#seq+1] = {section = r.section, cats = cats}
                    end
                end
            elseif present[r.name] and not usedCat[r.name] then
                seq[#seq+1] = {cat = r.name}
                usedCat[r.name] = true
            end
        end
        local rest = {}
        for _, c in ipairs(order) do
            if not usedCat[c] and c ~= EMPTY_LABEL then rest[#rest+1] = c end
        end
        table.sort(rest)
        for _, c in ipairs(rest) do seq[#seq+1] = {cat = c} end
        if present[EMPTY_LABEL] then seq[#seq+1] = {cat = EMPTY_LABEL} end

        -- Flow-Layout: kleine Kategorien teilen sich Zeilen
        local col = 0
        local function EndLine(rows)
            y = y - HEADER_H - rows * (BTN + BTN_PAD) - 5
            col = 0
        end
        local function PlaceItem(it, x, yy)
            local btn
            if it.offline then
                btn = AcquireOfflineButton(view)
                FillOfflineButton(btn, it, query)
            else
                btn = AcquireButton(view, it.bag)
                FillLiveButton(btn, it.bag, it.slot, it.isEmpty and "" or query)
                if it.isEmpty then
                    local cnt = _G[btn:GetName().."Count"]
                    if cnt then cnt:SetText(it.free); cnt:Show() end
                end
            end
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", view.f, "TOPLEFT", x, yy)
        end

        local function RenderCat(cat)
            local items = groups[cat]
            local n = items and #items or 0
            if n == 0 then return end
            if n <= COLS then
                if n > (COLS - col) then EndLine(1) end
                local hdr = AcquireHeader(view)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", view.f, "TOPLEFT",
                             PAD + 2 + col * (BTN + BTN_PAD), y)
                hdr:SetText(cat)
                hdr.cat = cat
                hdr.catAssignable = (cat ~= B.RECENT_LABEL and cat ~= EMPTY_LABEL)
                for _, it in ipairs(items) do
                    PlaceItem(it, PAD + col * (BTN + BTN_PAD), y - HEADER_H)
                    col = col + 1
                end
                col = col + 1
                if col >= COLS then EndLine(1) end
            else
                if col > 0 then EndLine(1) end
                local hdr = AcquireHeader(view)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", view.f, "TOPLEFT", PAD + 2, y)
                hdr:SetText(cat)
                hdr.cat = cat
                hdr.catAssignable = (cat ~= B.RECENT_LABEL and cat ~= EMPTY_LABEL)
                local rows = 1
                for _, it in ipairs(items) do
                    PlaceItem(it, PAD + col * (BTN + BTN_PAD),
                              y - HEADER_H - (rows - 1) * (BTN + BTN_PAD))
                    col = col + 1
                    if col >= COLS then col = 0; rows = rows + 1 end
                end
                if col == 0 then rows = rows - 1 end
                EndLine(rows)
            end
        end

        local collapsed = B.Config().sectionCollapsed
        for _, block in ipairs(seq) do
            if block.cat then
                RenderCat(block.cat)
            else
                -- Ober-Gruppe: Trennlinie + einklappbare Kopfzeile
                if col > 0 then EndLine(1) end
                local sh = AcquireSectionHeader(view)
                sh.section = block.section
                sh:ClearAllPoints()
                sh:SetPoint("TOPLEFT",  view.f, "TOPLEFT",  PAD, y)
                sh:SetPoint("TOPRIGHT", view.f, "TOPRIGHT", -PAD, y)
                local isCollapsed = collapsed[block.section]
                sh.lbl:SetText((isCollapsed and "|cffaaaaaa> |r" or "|cffaaaaaav |r")
                               ..block.section)
                y = y - 22
                if not isCollapsed then
                    for _, c in ipairs(block.cats) do RenderCat(c) end
                    if col > 0 then EndLine(1) end
                end
            end
        end
        if col > 0 then EndLine(1) end
    end

    view.f:SetHeight(-y + PAD + (view.moneyText and 16 or 0))

    if view.moneyText then
        view.moneyText:SetText(B.MoneyString(off and off.money or GetMoney()))
    end
    if view.UpdateBagRow then view.UpdateBagRow() end
end

local function Refresh(view)
    if not view then return end
    Guard("Refresh:"..view.f:GetName(), RefreshImpl, view)
end

function B.RefreshAll()
    Refresh(bagView)
    Refresh(bankView)
    if B.RefreshGuildBank then B.RefreshGuildBank() end
end

---------------------------------------------------------------------------
-- Werkzeugleiste
---------------------------------------------------------------------------
local function AddToolbar(view, isBank)
    local f = view.f

    -- Icons rechts: Sortieren, Ansicht, Kategorien, Optionen
    local gear = B.TitleIconButton(f, "Interface\\Icons\\INV_Misc_Gear_01",
        "Optionen", function() B.ToggleOptions() end)
    gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -28, -(PAD - 2))

    local catBtn = B.TitleIconButton(f, "Interface\\Icons\\INV_Misc_Note_02",
        "Kategorien bearbeiten", function() B.ToggleCatDialog() end)
    catBtn:SetPoint("RIGHT", gear, "LEFT", -3, 0)

    local viewBtn = B.TitleIconButton(f, "Interface\\Icons\\INV_Scroll_02",
        "Ansicht wechseln (Kategorien/Einzel)", function()
            local cfg = B.Config()
            cfg.viewType = (cfg.viewType == "category") and "single" or "category"
            B.RefreshAll()
        end)
    viewBtn:SetPoint("RIGHT", catBtn, "LEFT", -3, 0)

    local sortBtn = B.TitleIconButton(f, "Interface\\Icons\\INV_Misc_Broom_01",
        "Sortieren", function()
            if view.offline then return end
            B.StartSort(view.bags)
        end)
    sortBtn:SetPoint("RIGHT", viewBtn, "LEFT", -3, 0)

    -- Transfer-Button (kontextabhaengig sichtbar, siehe Transfers.lua)
    local transBtn = B.TitleIconButton(f, "Interface\\Icons\\INV_Misc_Coin_02",
        "Transfer: passende Items verkaufen/einlagern", function()
            if view.offline then return end
            B.DoTransfer(view)
        end)
    transBtn:SetPoint("RIGHT", sortBtn, "LEFT", -3, 0)
    transBtn:Hide()
    view.transferBtn = transBtn

    -- Charakter-Auswahl (nur Taschenfenster)
    if not isBank then
        local charMenu = CreateFrame("Frame", "Baganator335CharMenu", UIParent, "UIDropDownMenuTemplate")
        local charBtn = B.TitleIconButton(f, "Interface\\FriendsFrame\\FriendsFrameScrollIcon",
            "Charaktere: Taschen/Bank offline ansehen", function()
                local myKey = S.CharKey()
                local menu = {
                    {text = "Charaktere", isTitle = true, notCheckable = true},
                    {text = myKey.."  |cff33ff33(live)|r", notCheckable = true,
                     func = function() view.offline = nil; Refresh(view) end},
                }
                for _, key in ipairs(S.API.GetAllCharacters()) do
                    if key ~= myKey then
                        local c = S.API.GetCharacter(key)
                        local color = "|cffcccccc"
                        local cc = c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
                        if cc then
                            color = string.format("|cff%02x%02x%02x", cc.r*255, cc.g*255, cc.b*255)
                        end
                        menu[#menu+1] = {text = color..key.."|r", notCheckable = true,
                            func = function()
                                view.offline = {key = key, which = "bags"}
                                Refresh(view)
                            end}
                        if c.bank then
                            menu[#menu+1] = {text = "    "..(BANK or "Bank"), notCheckable = true,
                                func = function()
                                    view.offline = {key = key, which = "bank"}
                                    Refresh(view)
                                end}
                        end
                    end
                end
                EasyMenu(menu, charMenu, "cursor", 0, 0, "MENU")
            end)
        charBtn:SetPoint("TOPLEFT", f, "TOPLEFT", PAD - 2, -(PAD - 2))
    end

    -- Suchfeld ueber volle Breite mit Platzhalter
    local rowY = -(PAD + TITLE_H - 2)
    local sbox = CreateFrame("EditBox", f:GetName().."Search", f, "InputBoxTemplate")
    sbox:SetHeight(20)
    sbox:SetPoint("TOPLEFT",  f, "TOPLEFT",  PAD + 6, rowY)
    sbox:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(PAD + 4), rowY)
    sbox:SetAutoFocus(false)
    sbox:SetMaxLetters(60)
    local placeholder = sbox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    placeholder:SetPoint("LEFT", sbox, "LEFT", 2, 0)
    placeholder:SetTextColor(0.45, 0.45, 0.45)
    placeholder:SetText((SEARCH or "Search").."  (z.B. trank | essen, >200 & boe, !junk)")
    sbox:SetScript("OnTextChanged", function(self)
        view.searchStr = self:GetText()
        if self:GetText() == "" then placeholder:Show() else placeholder:Hide() end
        Refresh(view)
    end)
    sbox:SetScript("OnEscapePressed", sbox.ClearFocus)
    view.searchBox = sbox

    -- Taschenleiste ueber dem Fenster (per Button umschaltbar)
    if not isBank then
        local slotBtns = {}
        local prev
        for _, bag in ipairs(B.PLAYER_BAGS) do
            local b = CreateFrame("Button", f:GetName().."BagSlot"..bag, f)
            b:SetWidth(28); b:SetHeight(28)
            if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0)
            else b:SetPoint("BOTTOMLEFT", f, "TOPLEFT", PAD, 1) end
            prev = b
            b.bag = bag
            local icon = b:CreateTexture(nil, "BACKGROUND")
            icon:SetAllPoints()
            b.iconTex = icon
            b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                if self.bag == 0 then
                    GameTooltip:SetText(BACKPACK_TOOLTIP or "Backpack")
                else
                    GameTooltip:SetInventoryItem("player", ContainerIDToInventoryID(self.bag))
                end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
            b:SetScript("OnClick", function(self)
                if self.bag == 0 then return end
                local invID = ContainerIDToInventoryID(self.bag)
                if CursorHasItem() then PutItemInBag(invID)
                else PickupBagFromSlot(invID) end
            end)
            b:Hide()
            slotBtns[#slotBtns+1] = b
        end

        function view.UpdateBagRow()
            local shown = B.Config().showBagRow
            for _, b in ipairs(slotBtns) do
                if shown then
                    b:Show()
                    if b.bag == 0 then
                        b.iconTex:SetTexture("Interface\\Buttons\\Button-Backpack-Up")
                    else
                        local tex = GetInventoryItemTexture("player", ContainerIDToInventoryID(b.bag))
                        b.iconTex:SetTexture(tex or "Interface\\PaperDoll\\UI-PaperDoll-Slot-Bag")
                        b.iconTex:SetDesaturated(not tex)
                    end
                else
                    b:Hide()
                end
            end
        end

        local bagsBtn = B.TitleIconButton(f, "Interface\\Icons\\INV_Misc_Bag_08",
            "Taschen anzeigen/verstecken", function()
                local cfg = B.Config()
                cfg.showBagRow = not cfg.showBagRow
                view.UpdateBagRow()
            end)
        bagsBtn:SetPoint("LEFT", f:GetName() and select(1, f:GetRegions()) and f or f, "TOPLEFT", PAD + 20, -(PAD + 8))
        bagsBtn:ClearAllPoints()
        bagsBtn:SetPoint("RIGHT", transBtn, "LEFT", -3, 0)
    end

    -- Geld (nur Taschenfenster)
    if not isBank then
        local money = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        money:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(PAD + 4), PAD - 2)
        view.moneyText = money
    end
end

---------------------------------------------------------------------------
-- Oeffnen/Schliessen + Blizzard-Taschen ersetzen
---------------------------------------------------------------------------
local function OpenBags()
    if not bagView then return end
    bagView.f:Show()
    Refresh(bagView)
end
local function CloseBags()
    if bagView then bagView.f:Hide() end
end
function B.ToggleBags()
    if not bagView then return end
    if bagView.f:IsShown() then CloseBags() else OpenBags() end
end

local function HookBagFunctions()
    if not B.Config().replaceBags then return end
    _G["ToggleBackpack"] = B.ToggleBags
    _G["OpenBackpack"]   = OpenBags
    _G["CloseBackpack"]  = CloseBags
    _G["OpenAllBags"]    = OpenBags
    _G["CloseAllBags"]   = CloseBags
    _G["ToggleBag"]      = B.ToggleBags
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local evt = CreateFrame("Frame")
evt:RegisterEvent("PLAYER_LOGIN")
evt:RegisterEvent("BAG_UPDATE")
evt:RegisterEvent("ITEM_LOCK_CHANGED")
evt:RegisterEvent("BAG_UPDATE_COOLDOWN")
evt:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
evt:RegisterEvent("BANKFRAME_OPENED")
evt:RegisterEvent("BANKFRAME_CLOSED")

local dirty = false
local expireTick = 0
evt:SetScript("OnUpdate", function(self, elapsed)
    if not bagView then return end   -- vor PLAYER_LOGIN nichts tun
    expireTick = expireTick + (elapsed or 0)
    if expireTick > 5 then
        expireTick = 0
        if ExpireRecent() then dirty = true end
    end
    if dirty then
        dirty = false
        Guard("UpdateRecent", UpdateRecent)
        B.WipeTmogCache()   -- Sammel-Status kann sich geaendert haben
        Refresh(bagView)
        Refresh(bankView)
    end
end)

evt:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        Log("PLAYER_LOGIN: Start")
        Guard("Init", function()
            local cfg = B.Config()
            COLS  = cfg.cols
            BTN   = cfg.iconSize
            WIDTH = PAD * 2 + COLS * (BTN + BTN_PAD)
            Log("Init: Config ok (cols="..COLS..", size="..BTN..")")

            local me = UnitName("player")
            bagView  = CreateView("Baganator335Backpack",
                                  me.." - "..(BACKPACK_TOOLTIP or "Backpack"), B.PLAYER_BAGS)
            bankView = CreateView("Baganator335Bank",
                                  me.." - "..(BANK or "Bank"), B.BANK_BAGS)
            B.bagView, B.bankView = bagView, bankView
            Log("Init: Views erstellt")

            AddToolbar(bagView, false)
            AddToolbar(bankView, true)
            Log("Init: Toolbars ok")

            B.RestorePosition(bagView.f, "Baganator335Backpack",
                {"BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -50, 100})
            B.RestorePosition(bankView.f, "Baganator335Bank",
                {"TOPLEFT", UIParent, "TOPLEFT", 50, -104})

            HookBagFunctions()
            Log("Init: Hooks ok")

            -- persistente Neu-Merkliste laden; Basis-Scan macht der
            -- erste BAG_UPDATE (bei PLAYER_LOGIN sind Links oft noch nil)
            LoadRecentState()
            Log("Init: Neu-Status geladen")

            -- Standard-Kategorien beim ersten Start als editierbare
            -- Regeln anlegen (im Kategorien-Editor sicht-/bearbeitbar)
            B.SeedDefaultCategories()

            -- Transmog-API suchen (Ascension-custom, siehe Log)
            B.InitTmogAPI()
        end)
        Log("PLAYER_LOGIN: Ende")
        print("|cff33aaff[Baganator335]|r loaded  |cffffcc00/bag335|r oeffnet, /bag335 log zeigt das Log.")

    elseif event == "BAG_UPDATE" or event == "ITEM_LOCK_CHANGED"
        or event == "BAG_UPDATE_COOLDOWN" or event == "PLAYERBANKSLOTS_CHANGED" then
        dirty = true

    elseif event == "BANKFRAME_OPENED" then
        if bankView then
            bankView.f:Show()
            Refresh(bankView)
        end
        OpenBags()
        if B.UpdateTransferButtons then B.UpdateTransferButtons() end

    elseif event == "BANKFRAME_CLOSED" then
        if bankView then bankView.f:Hide() end
        if B.UpdateTransferButtons then B.UpdateTransferButtons() end
    end
end)

-- Syndicator335 meldet Datenaenderungen (z.B. Gildenbank-Scan fertig)
S.OnDataChanged = function(what)
    if what == "guild" and B.RefreshGuildBank then B.RefreshGuildBank() end
end
