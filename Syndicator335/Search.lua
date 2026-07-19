---------------------------------------------------------------------------
-- Syndicator335 - Suche
-- Query-Sprache (eigene Implementierung):
--   Freitext          Teilstring des Itemnamens
--   a & b             beides muss zutreffen
--   a | b             eines muss zutreffen
--   !a                darf nicht zutreffen
--   ( ... )           Klammern
--   >200 <100 =150    Item-Level-Vergleich
--   200-210           Item-Level-Bereich
--   quality-Woerter   arm/poor, gewoehnlich/common, gruen/uncommon,
--                     selten/rare, episch/epic, legendaer/legendary
--   Keywords          boe, bop, soulbound, bou, junk/muell, equipment/
--                     ausruestung, reagent, essen/food, trank/potion,
--                     quest, rezept/recipe, waffe/weapon, ruestung/armor
--
-- Item-Datenformat fuer Matches: {l=Link, c=Anzahl, t=Textur, q=Qualitaet}
-- Zusatzinfos kommen lazy aus GetItemInfo(link).
---------------------------------------------------------------------------
local S = Syndicator335

S.Search = {}

---------------------------------------------------------------------------
-- Item-Infos fuer die Suche aufbereiten (mit Mini-Cache pro Link)
---------------------------------------------------------------------------
local infoCache = setmetatable({}, {__mode = "k"})

local function GetInfo(entry)
    local info = infoCache[entry]
    if info then return info end
    local link = entry.l
    local name, _, quality, iLvl, minLvl, itemType, subType,
          stack, equipLoc = GetItemInfo(link or "")
    info = {
        name     = (name or S.ItemName(link)):lower(),
        quality  = entry.q or quality or 1,
        ilvl     = iLvl or 0,
        minLvl   = minLvl or 0,
        itemType = (itemType or ""):lower(),
        subType  = (subType or ""):lower(),
        equipLoc = equipLoc or "",
    }
    infoCache[entry] = info
    return info
end

---------------------------------------------------------------------------
-- Qualitaets-Woerter: lokalisierte Blizzard-Strings + englische Namen
---------------------------------------------------------------------------
local QUALITY_WORDS = {}
do
    local english = {"poor", "common", "uncommon", "rare", "epic",
                     "legendary", "artifact", "heirloom"}
    for q = 0, 7 do
        local loc = _G["ITEM_QUALITY"..q.."_DESC"]
        if loc then QUALITY_WORDS[loc:lower()] = q end
        if english[q+1] then QUALITY_WORDS[english[q+1]] = q end
    end
    -- deutsche Kurzformen zusaetzlich
    QUALITY_WORDS["arm"] = 0
    QUALITY_WORDS["gruen"] = 2
    QUALITY_WORDS["blau"] = 3
    QUALITY_WORDS["lila"] = 4
end

---------------------------------------------------------------------------
-- Keywords: Name (mehrsprachige Aliase) -> Pruef-Funktion(info, entry)
---------------------------------------------------------------------------
local function TooltipHasLine(link, pattern)
    -- verstecktes Scan-Tooltip fuer Bind-Pruefungen
    local tt = S.scanTip
    if not tt then
        tt = CreateFrame("GameTooltip", "Syndicator335ScanTip", nil, "GameTooltipTemplate")
        tt:SetOwner(UIParent, "ANCHOR_NONE")
        S.scanTip = tt
    end
    tt:ClearLines()
    tt:SetHyperlink(link)
    for i = 1, math.min(tt:NumLines(), 5) do
        local line = _G["Syndicator335ScanTipTextLeft"..i]
        local text = line and line:GetText()
        if text and text:find(pattern, 1, true) then return true end
    end
    return false
end

local KEYWORDS = {}
local function AddKeyword(check, ...)
    for i = 1, select("#", ...) do
        local word = select(i, ...)
        if word and word ~= "" then KEYWORDS[word:lower()] = check end
    end
end

AddKeyword(function(info) return info.equipLoc ~= "" and info.equipLoc ~= "INVTYPE_BAG" end,
    "equipment", "gear", "ausruestung")
AddKeyword(function(info) return info.quality == 0 end,
    "junk", "muell", "grau")
AddKeyword(function(info) return info.itemType == (select(6, GetItemInfo(6948)) or ""):lower() end,
    nil)  -- Platzhalter, echte Typen unten ueber lokalisierte Namen
AddKeyword(function(info, entry)
    return entry.l and TooltipHasLine(entry.l, ITEM_BIND_ON_EQUIP or "Bind on Equip")
end, "boe", "bwe")
AddKeyword(function(info, entry)
    return entry.l and TooltipHasLine(entry.l, ITEM_SOULBOUND or "Soulbound")
end, "soulbound", "bop", "seelengebunden")
AddKeyword(function(info, entry)
    return entry.l and TooltipHasLine(entry.l, ITEM_BIND_ON_USE or "Bind on Use")
end, "bou")

-- Item-Typ-Keywords ueber die lokalisierten Auktionshaus-Klassen:
-- funktioniert automatisch in jeder Sprache und mit CoA-Anpassungen
do
    local classes = {GetAuctionItemClasses()}
    -- englische Aliase in Reihenfolge der 3.3.5a-Klassen-IDs
    local english = {"weapon", "armor", "container", "consumable", "glyph",
                     "trade goods", "projectile", "quiver", "recipe",
                     "gem", "miscellaneous", "quest"}
    for i, locName in ipairs(classes) do
        local target = locName:lower()
        local check = function(info) return info.itemType == target end
        AddKeyword(check, locName, english[i])
    end
    -- deutsche Kurz-Aliase
    AddKeyword(function(info) return info.itemType == (classes[1] or ""):lower() end, "waffe")
    AddKeyword(function(info) return info.itemType == (classes[2] or ""):lower() end, "ruestung")
    AddKeyword(function(info) return info.itemType == (classes[4] or ""):lower() end, "verbrauch")
    AddKeyword(function(info) return info.itemType == (classes[12] or ""):lower() end, "quest")
end

---------------------------------------------------------------------------
-- Einzel-Term auswerten
---------------------------------------------------------------------------
local function MatchTerm(entry, term)
    local info = GetInfo(entry)

    -- Item-Level: >n, <n, =n, n-m
    local op, num = term:match("^([<>=])(%d+)$")
    if op then
        num = tonumber(num)
        if op == ">" then return info.ilvl > num end
        if op == "<" then return info.ilvl < num end
        return info.ilvl == num
    end
    local lo, hi = term:match("^(%d+)%-(%d+)$")
    if lo then
        return info.ilvl >= tonumber(lo) and info.ilvl <= tonumber(hi)
    end

    -- Qualitaet
    local q = QUALITY_WORDS[term]
    if q ~= nil then return info.quality == q end

    -- Keyword
    local kw = KEYWORDS[term]
    if kw then return kw(info, entry) or false end

    -- Freitext: Name, Typ oder Untertyp
    return info.name:find(term, 1, true) ~= nil
        or info.itemType:find(term, 1, true) ~= nil
        or info.subType:find(term, 1, true) ~= nil
end

---------------------------------------------------------------------------
-- Query-Parser: rekursiver Abstieg ueber |, &, !, ( )
--   expr   := andExp { "|" andExp }
--   andExp := unary  { "&" unary }
--   unary  := "!" unary | "(" expr ")" | term
---------------------------------------------------------------------------
local function Tokenize(query)
    local tokens = {}
    local buf = ""
    local function flush()
        local w = buf:match("^%s*(.-)%s*$")
        if w ~= "" then tokens[#tokens+1] = w end
        buf = ""
    end
    for i = 1, #query do
        local ch = query:sub(i, i)
        if ch == "&" or ch == "|" or ch == "!" or ch == "(" or ch == ")" then
            flush()
            tokens[#tokens+1] = ch
        else
            buf = buf..ch
        end
    end
    flush()
    return tokens
end

local ParseExpr   -- forward

local function ParseUnary(tokens, pos, entry)
    local tok = tokens[pos]
    if tok == "!" then
        local val, np = ParseUnary(tokens, pos + 1, entry)
        return not val, np
    elseif tok == "(" then
        local val, np = ParseExpr(tokens, pos + 1, entry)
        if tokens[np] == ")" then np = np + 1 end
        return val, np
    elseif tok == nil or tok == ")" or tok == "&" or tok == "|" then
        return true, pos   -- leerer Term matcht alles
    else
        return MatchTerm(entry, tok:lower()), pos + 1
    end
end

local function ParseAnd(tokens, pos, entry)
    local val, np = ParseUnary(tokens, pos, entry)
    while tokens[np] == "&" do
        local v2
        v2, np = ParseUnary(tokens, np + 1, entry)
        val = val and v2
    end
    return val, np
end

ParseExpr = function(tokens, pos, entry)
    local val, np = ParseAnd(tokens, pos, entry)
    while tokens[np] == "|" do
        local v2
        v2, np = ParseAnd(tokens, np + 1, entry)
        val = val or v2
    end
    return val, np
end

---------------------------------------------------------------------------
-- Oeffentliche Such-API
---------------------------------------------------------------------------
-- entry = {l=Link, c=Anzahl, t=Textur, q=Qualitaet}
function S.Search.Matches(entry, query)
    if not query or query == "" then return true end
    if not entry or not entry.l then return false end
    local ok, result = pcall(function()
        local tokens = Tokenize(query)
        local val = ParseExpr(tokens, 1, entry)
        return val
    end)
    return ok and result or false
end

-- Ueberall suchen: alle Charaktere/Quellen, Ergebnis als Liste
-- { {char=..., source=..., entry=...}, ... }
function S.Search.Everywhere(query)
    local results = {}
    local function scanSet(charKey, source, set)
        for _, b in pairs(set or {}) do
            for slot, e in pairs(b) do
                if type(slot) == "number" and type(e) == "table" and e.l then
                    if S.Search.Matches(e, query) then
                        results[#results+1] = {char=charKey, source=source, entry=e}
                    end
                end
            end
        end
    end
    for key, c in pairs(S.Data().chars) do
        scanSet(key, BACKPACK_TOOLTIP or "Bags", c.bags)
        scanSet(key, BANK or "Bank", c.bank)
        for _, e in ipairs(c.mail or {}) do
            if S.Search.Matches(e, query) then
                results[#results+1] = {char=key, source=MAIL_LABEL or "Mail", entry=e}
            end
        end
        for _, e in ipairs(c.auctions or {}) do
            if S.Search.Matches(e, query) then
                results[#results+1] = {char=key, source=AUCTIONS or "Auctions", entry=e}
            end
        end
    end
    for key, g in pairs(S.Data().guilds) do
        for tabIdx, tab in pairs(g.tabs or {}) do
            for slot, e in pairs(tab) do
                if type(slot) == "number" and type(e) == "table" and e.l then
                    if S.Search.Matches(e, query) then
                        results[#results+1] = {char=key, source=(GUILD or "Guild").." "..tabIdx, entry=e}
                    end
                end
            end
        end
    end
    return results
end
