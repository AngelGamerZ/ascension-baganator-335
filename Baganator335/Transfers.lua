---------------------------------------------------------------------------
-- Baganator335 - Transfers
-- Kontextabhaengiger Transfer-Button (im Fenster-Titel):
--   beim Haendler:   verkauft alle Items, die zur aktuellen Suche passen
--                    (leere Suche = nur grauen Muell), mit Gewinnmeldung
--   an der Bank:     lagert alle passenden Taschen-Items in die Bank ein
--                    (Bankfenster: holt passende Items aus der Bank)
-- Asynchron, ein Zug pro Tick, wartet auf Locks.
---------------------------------------------------------------------------
local B = Baganator335
local S = Syndicator335
local Log = B.Log

local atMerchant = false
local atBank     = false

---------------------------------------------------------------------------
-- Passende Items einer Taschenmenge einsammeln
---------------------------------------------------------------------------
local function MatchingItems(bags, query, junkOnly)
    local list = {}
    for _, bag in ipairs(bags) do
        for slot = 1, GetContainerNumSlots(bag) or 0 do
            local link = GetContainerItemLink(bag, slot)
            if link then
                local _, count, locked, quality = GetContainerItemInfo(bag, slot)
                if not locked then
                    local matches
                    if junkOnly then
                        matches = (quality == 0)
                    else
                        matches = S.Search.Matches({l=link, c=count, q=quality}, query)
                    end
                    if matches then
                        list[#list+1] = {bag=bag, slot=slot, link=link, count=count or 1}
                    end
                end
            end
        end
    end
    return list
end

local function FirstEmptySlot(bags)
    for _, bag in ipairs(bags) do
        for slot = 1, GetContainerNumSlots(bag) or 0 do
            if not GetContainerItemLink(bag, slot) then
                return bag, slot
            end
        end
    end
end

---------------------------------------------------------------------------
-- Asynchroner Transfer-Laeufer
---------------------------------------------------------------------------
local runner = CreateFrame("Frame")
runner:Hide()

runner:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) + (elapsed or 0)
    if self.t < 0.2 then return end
    self.t = 0
    if CursorHasItem() then return end

    local job = self.job
    if not job then self:Hide() return end

    local items = MatchingItems(job.srcBags, job.query, job.junkOnly)
    if #items == 0 then
        self:Hide()
        if job.mode == "vendor" then
            local profit = GetMoney() - (job.startMoney or GetMoney())
            if profit > 0 then
                print("|cff33aaff[Baganator335]|r Verkauft: +"..B.MoneyString(profit))
            end
        end
        Log("Transfer beendet")
        return
    end

    local it = items[1]
    if job.mode == "vendor" then
        UseContainerItem(it.bag, it.slot)   -- beim Haendler = verkaufen
    else
        local tBag, tSlot = FirstEmptySlot(job.dstBags)
        if not tBag then
            print("|cff33aaff[Baganator335]|r Kein Platz im Ziel.")
            self:Hide()
            return
        end
        PickupContainerItem(it.bag, it.slot)
        PickupContainerItem(tBag, tSlot)
    end
end)

local function StartJob(job)
    if runner:IsShown() then return end
    runner.job = job
    runner.t = 0
    runner:Show()
    Log("Transfer gestartet ("..job.mode..")")
end

---------------------------------------------------------------------------
-- Oeffentlich: vom Transfer-Button in der Titelzeile aufgerufen
---------------------------------------------------------------------------
function B.DoTransfer(view)
    local query = (view.searchStr or ""):lower()
    local isBankView = (view == B.bankView)

    if atMerchant and not isBankView then
        -- Verkaufen: Suche leer -> nur Muell; sonst alles Passende
        StartJob({
            mode = "vendor", srcBags = B.PLAYER_BAGS,
            query = query, junkOnly = (query == ""),
            startMoney = GetMoney(),
        })
    elseif atBank then
        if isBankView then
            -- aus der Bank in die Taschen
            StartJob({mode="move", srcBags=B.BANK_BAGS, dstBags=B.PLAYER_BAGS, query=query})
        else
            -- aus den Taschen in die Bank
            StartJob({mode="move", srcBags=B.PLAYER_BAGS, dstBags=B.BANK_BAGS, query=query})
        end
    end
end

---------------------------------------------------------------------------
-- Sichtbarkeit der Transfer-Buttons je Kontext
---------------------------------------------------------------------------
function B.UpdateTransferButtons()
    local function set(view, shown, tip)
        if view and view.transferBtn then
            if shown then
                view.transferBtn:Show()
                view.transferBtn.tooltipText = tip
            else
                view.transferBtn:Hide()
            end
        end
    end
    set(B.bagView, atMerchant or atBank,
        atMerchant and "Passende Items verkaufen (leere Suche = Muell)"
                    or "Passende Items in die Bank einlagern")
    set(B.bankView, atBank, "Passende Items in die Taschen holen")
end

local evt = CreateFrame("Frame")
evt:RegisterEvent("MERCHANT_SHOW")
evt:RegisterEvent("MERCHANT_CLOSED")
evt:RegisterEvent("BANKFRAME_OPENED")
evt:RegisterEvent("BANKFRAME_CLOSED")
evt:SetScript("OnEvent", function(self, event)
    if event == "MERCHANT_SHOW" then
        atMerchant = true
    elseif event == "MERCHANT_CLOSED" then
        atMerchant = false
        runner:Hide()
    elseif event == "BANKFRAME_OPENED" then
        atBank = true
    elseif event == "BANKFRAME_CLOSED" then
        atBank = false
        runner:Hide()
    end
    B.UpdateTransferButtons()
end)
