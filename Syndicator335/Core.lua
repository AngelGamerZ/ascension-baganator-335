---------------------------------------------------------------------------
-- Syndicator335 - Core
-- Datenschicht fuer WoW 3.3.5a / Ascension: Conquest of Azeroth.
-- Eigenstaendige Neuentwicklung nach dem Funktionsprinzip von Syndicator
-- (siehe ANALYSE.txt) -- kein fremder Code.
--
-- Speichert pro Charakter: Taschen, Bank, Post, Ausruestung, Auktionen,
-- Gold; pro Gilde: Gildenbank. Bietet Suche und Tooltip-Zeilen an.
---------------------------------------------------------------------------
local S = {}
_G["Syndicator335"] = S

S.VERSION = "1.0.0"

---------------------------------------------------------------------------
-- Log:  /syn335 log
---------------------------------------------------------------------------
local LOG_MAX = 200
S.log = {}

function S.Log(msg)
    local t = S.log
    t[#t+1] = date("%H:%M:%S").."  "..tostring(msg)
    if #t > LOG_MAX then table.remove(t, 1) end
end

function S.Guard(label, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        S.Log("FEHLER in "..label..": "..tostring(err))
        if not S.errorNotified then
            S.errorNotified = true
            print("|cffff3333[Syndicator335]|r Fehler -- |cffffcc00/syn335 log|r")
        end
    end
    return ok
end

---------------------------------------------------------------------------
-- Datenzugriff
-- Syndicator335Data = {
--   chars  = { ["Name - Realm"] = {
--       class, faction, money, lastSeen,
--       bags   = { [bagID]  = {size=n, [slot]={l,c,t,q}} },
--       bank   = { [bagID]  = {size=n, [slot]={l,c,t,q}} },
--       mail   = { {l,c,t,q}, ... },
--       equipped = { [invSlot] = {l,c,t,q} },
--       auctions = { {l,c,t,q}, ... },
--       counts = { [itemID] = {bags=n, bank=n, mail=n, equipped=n, auctions=n} },
--   } },
--   guilds = { ["Gilde - Realm"] = {
--       money, tabs = { [tab] = {name=..., [slot]={l,c,t,q}} },
--       counts = { [itemID] = n },
--   } },
-- }
---------------------------------------------------------------------------
function S.CharKey()
    return UnitName("player").." - "..GetRealmName()
end

function S.GuildKey()
    local gname = GetGuildInfo("player")
    if not gname then return nil end
    return gname.." - "..GetRealmName()
end

function S.Data()
    Syndicator335Data        = Syndicator335Data or {}
    Syndicator335Data.chars  = Syndicator335Data.chars or {}
    Syndicator335Data.guilds = Syndicator335Data.guilds or {}
    return Syndicator335Data
end

function S.Char(key)
    local d = S.Data()
    key = key or S.CharKey()
    local c = d.chars[key]
    if not c then
        c = {}
        d.chars[key] = c
    end
    return c
end

function S.Guild(key)
    key = key or S.GuildKey()
    if not key then return nil end
    local d = S.Data()
    local g = d.guilds[key]
    if not g then
        g = {tabs = {}}
        d.guilds[key] = g
    end
    return g
end

---------------------------------------------------------------------------
-- Oeffentliche API (fuer Baganator335 und andere Addons)
---------------------------------------------------------------------------
S.API = {}

-- Sortierte Liste aller bekannten Charakter-Schluessel
function S.API.GetAllCharacters()
    local keys = {}
    for key in pairs(S.Data().chars) do keys[#keys+1] = key end
    table.sort(keys)
    return keys
end

function S.API.GetCharacter(key)
    return S.Data().chars[key]
end

function S.API.GetAllGuilds()
    local keys = {}
    for key in pairs(S.Data().guilds) do keys[#keys+1] = key end
    table.sort(keys)
    return keys
end

function S.API.GetGuild(key)
    return S.Data().guilds[key]
end

function S.API.DeleteCharacter(key)
    S.Data().chars[key] = nil
end

-- Gesamtanzahl eines Items ueber alle Quellen eines Charakters
function S.API.CountsForItem(charData, itemID)
    local c = charData and charData.counts and charData.counts[itemID]
    return c
end

---------------------------------------------------------------------------
-- Item-ID aus Link
---------------------------------------------------------------------------
function S.ItemID(link)
    return link and tonumber(link:match("item:(%d+)"))
end

function S.ItemName(link)
    return link and link:match("%[(.-)%]") or ""
end

---------------------------------------------------------------------------
-- Slash
---------------------------------------------------------------------------
SLASH_SYNDICATOR3351 = "/syn335"
SLASH_SYNDICATOR3352 = "/syndicator335"
SlashCmdList["SYNDICATOR335"] = function(msg)
    msg = (msg or ""):lower()
    if msg == "log" then
        if #S.log == 0 then print("|cff33aaff[Syndicator335]|r Log leer.") end
        for _, line in ipairs(S.log) do print("  "..line) end
    elseif msg == "clearlog" then
        wipe(S.log)
        S.errorNotified = nil
        print("|cff33aaff[Syndicator335]|r Log geleert.")
    elseif msg:match("^forget ") then
        local key = msg:gsub("^forget%s+", "")
        -- Gross-/Kleinschreibung tolerant behandeln
        for k in pairs(S.Data().chars) do
            if k:lower() == key then
                S.Data().chars[k] = nil
                print("|cff33aaff[Syndicator335]|r '"..k.."' entfernt.")
                return
            end
        end
        print("|cff33aaff[Syndicator335]|r Unbekannt. Bekannte Charaktere:")
        for _, k in ipairs(S.API.GetAllCharacters()) do print("  "..k) end
    else
        print("|cff33aaff[Syndicator335]|r Befehle: /syn335 log | clearlog | forget <Name - Realm>")
    end
end
