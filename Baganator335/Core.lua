---------------------------------------------------------------------------
-- Baganator335 - Core
-- UI-Schicht fuer WoW 3.3.5a / Ascension: Conquest of Azeroth.
-- Eigenstaendige Neuentwicklung nach dem Funktionsprinzip von Baganator
-- (siehe ANALYSE.txt) -- kein fremder Code. Datenschicht: Syndicator335.
---------------------------------------------------------------------------
local B = {}
_G["Baganator335"] = B

B.VERSION = "1.0.0"

---------------------------------------------------------------------------
-- Log:  /bag335 log
---------------------------------------------------------------------------
local LOG_MAX = 200
B.log = {}

function B.Log(msg)
    local t = B.log
    t[#t+1] = date("%H:%M:%S").."  "..tostring(msg)
    if #t > LOG_MAX then table.remove(t, 1) end
end

function B.Guard(label, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        B.Log("FEHLER in "..label..": "..tostring(err))
        if not B.errorNotified then
            B.errorNotified = true
            print("|cffff3333[Baganator335]|r Fehler -- |cffffcc00/bag335 log|r")
        end
    end
    return ok
end

---------------------------------------------------------------------------
-- Konfiguration mit Defaults
---------------------------------------------------------------------------
local DEFAULTS = {
    viewType     = "category",   -- "category" | "single"
    cols         = 12,           -- Spalten (6..24)
    iconSize     = 37,           -- Icon-Groesse (24..56)
    showBagRow   = false,        -- Taschenleiste sichtbar
    greyJunk     = true,         -- Muell ausgrauen
    showILvl     = true,         -- Item-Level auf Ausruestung
    recentSecs   = 120,          -- "Neu"-Kategorie: Dauer in Sekunden
    sortMethod   = "type",       -- "type" | "quality" | "ilvl"
    replaceBags  = true,         -- Blizzard-Taschen ersetzen
    replaceGuildBank = true,     -- Blizzard-Gildenbank ersetzen
    gbCategoryView = false,      -- Gildenbank in Kategorien-Ansicht
    showTmogDot  = true,         -- lila Punkt: Transmog noch nicht gesammelt
    pos          = {},           -- Fensterpositionen
    rules        = {},           -- Custom-Kategorien {name, tags={}, query}
    hiddenCats   = {},           -- {[katName]=true}
    sectionCollapsed = {},       -- {[Sectionname]=true} eingeklappt
    profiles     = {},           -- {[Profilname] = {Einstellungen}}
}

---------------------------------------------------------------------------
-- Profile: Momentaufnahme der Anzeige-Einstellungen unter einem Namen
-- speichern, anwenden, loeschen, als String teilen (Import/Export).
---------------------------------------------------------------------------
local PROFILE_KEYS = {
    "viewType", "cols", "iconSize", "showBagRow", "greyJunk",
    "showILvl", "recentSecs", "sortMethod", "gbCategoryView",
}

function B.ProfileNames()
    local names = {}
    for name in pairs(B.Config().profiles) do names[#names+1] = name end
    table.sort(names)
    return names
end

function B.SaveCurrentAsProfile(name)
    local cfg = B.Config()
    local p = {}
    for _, k in ipairs(PROFILE_KEYS) do p[k] = cfg[k] end
    cfg.profiles[name] = p
end

function B.ApplyProfile(name)
    local cfg = B.Config()
    local p = cfg.profiles[name]
    if not p then return false end
    for _, k in ipairs(PROFILE_KEYS) do
        if p[k] ~= nil then cfg[k] = p[k] end
    end
    if B.RefreshAll then B.RefreshAll() end
    return true
end

function B.DeleteProfile(name)
    B.Config().profiles[name] = nil
end

function B.ExportProfile(name)
    local p = B.Config().profiles[name]
    if not p then return "" end
    local parts = {}
    for _, k in ipairs(PROFILE_KEYS) do
        if p[k] ~= nil then parts[#parts+1] = k.."="..tostring(p[k]) end
    end
    return table.concat(parts, ";")
end

function B.ImportProfile(name, str)
    local p = {}
    for pair in (str or ""):gmatch("[^;]+") do
        local k, v = pair:match("^%s*(%w+)%s*=%s*(.-)%s*$")
        if k and v then
            if v == "true" then p[k] = true
            elseif v == "false" then p[k] = false
            elseif tonumber(v) then p[k] = tonumber(v)
            else p[k] = v end
        end
    end
    if next(p) == nil then return false end
    B.Config().profiles[name] = p
    return true
end

function B.Config()
    Baganator335Config = Baganator335Config or {}
    local c = Baganator335Config
    for k, v in pairs(DEFAULTS) do
        if c[k] == nil then
            if type(v) == "table" then c[k] = {} else c[k] = v end
        end
    end
    return c
end

---------------------------------------------------------------------------
-- Gemeinsame Helfer
---------------------------------------------------------------------------
B.PLAYER_BAGS = {0, 1, 2, 3, 4}
B.BANK_BAGS   = {-1, 5, 6, 7, 8, 9, 10, 11}

B.PANEL_BD = {
    bgFile="Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
    tile=true, tileSize=16, edgeSize=12,
    insets={left=3,right=3,top=3,bottom=3},
}

function B.MoneyString(money)
    money = money or 0
    if GetCoinTextureString then return GetCoinTextureString(money) end
    local g = math.floor(money / 10000)
    local s = math.floor((money % 10000) / 100)
    return g.."|cffffd700g|r "..s.."|cffc7c7cfs|r "..(money % 100).."|cffeda55fc|r"
end

-- Standard-Fensterrahmen (Retail-Look: flach, dunkel, duenner Rand)
function B.StyleWindow(f)
    f:SetBackdrop(B.PANEL_BD)
    f:SetBackdropColor(0.08, 0.08, 0.10, 0.93)
    f:SetBackdropBorderColor(0.35, 0.35, 0.38, 1)
end

-- Beweglich machen + Position speichern/laden
function B.MakeMovable(f, name)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        B.Config().pos[name] = {p, rp, x, y}
    end)
end

function B.RestorePosition(f, name, defaultPoint)
    local p = B.Config().pos[name]
    f:ClearAllPoints()
    if p then
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        f:SetPoint(unpack(defaultPoint))
    end
end

-- Kleiner Icon-Button fuer Titelzeilen.
-- WICHTIG (3.3.5a): GetNormalTexture() liefert nach SetNormalTexture(pfad)
-- nil -> eigene Textur verwenden.
function B.TitleIconButton(parent, icon, tooltip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(20); b:SetHeight(20)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexture(icon)
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon = tex
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(tooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", onClick)
    return b
end

---------------------------------------------------------------------------
-- Slash
---------------------------------------------------------------------------
SLASH_BAGANATOR3351 = "/bag335"
SLASH_BAGANATOR3352 = "/bgn335"
SLASH_BAGANATOR3353 = "/baganator335"
SlashCmdList["BAGANATOR335"] = function(msg)
    msg = (msg or ""):lower()
    if msg == "log" then
        if #B.log == 0 then print("|cff33aaff[Baganator335]|r Log leer.") end
        for _, line in ipairs(B.log) do print("  "..line) end
    elseif msg == "clearlog" then
        wipe(B.log)
        B.errorNotified = nil
        print("|cff33aaff[Baganator335]|r Log geleert.")
    elseif msg == "options" or msg == "optionen" then
        if B.ToggleOptions then B.ToggleOptions() end
    else
        if B.ToggleBags then B.ToggleBags() end
    end
end
