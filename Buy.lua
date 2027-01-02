-- MarketWall: buying. Every purchase is confirmed by a click, as the game requires.
local ADDON, ns = ...
local W = ns.Wall

local pending
local buyer = CreateFrame("Frame")
local dialog

local PURCHASE_EVENTS = {
  "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PRICE_UNAVAILABLE",
  "COMMODITY_PURCHASE_SUCCEEDED",
  "COMMODITY_PURCHASE_FAILED",
}
-- a gear bid's answer, which the game's own buyout dialog waits for too, and the game refusing
-- to send it
local BID_EVENTS = { "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR", "ADDON_ACTION_BLOCKED" }
-- seconds a gear bid waits for that answer before its purchase ends without it
local BID_TIMEOUT = 10

-- gear bids still unanswered when their purchase was ended, oldest first: { id, auction } each.
-- A completion is still recorded, whenever it comes.
local late = {}

-- Set once the game blocks a MarketWall bid: gear then goes straight to the game's window for
-- the rest of the session, so it blocks one bid a session, not one an item
local bidsBlocked = false

local function Unregister()
  for i = 1, #PURCHASE_EVENTS do buyer:UnregisterEvent(PURCHASE_EVENTS[i]) end
  if #late > 0 then return end
  for i = 1, #BID_EVENTS do buyer:UnregisterEvent(BID_EVENTS[i]) end
end

local function GetDialog()
  if dialog then return dialog end
  dialog = CreateFrame("Frame", "MarketWallConfirm", UIParent)
  dialog:SetSize(360, 150)
  dialog:SetPoint("CENTER", 0, 80)
  dialog:SetFrameStrata("DIALOG")
  dialog:EnableMouse(true)
  local bg = dialog:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.05, 0.07, 0.07, 0.97)
  local edge = dialog:CreateTexture(nil, "BORDER")
  edge:SetPoint("TOPLEFT", -1, 1)
  edge:SetPoint("BOTTOMRIGHT", 1, -1)
  edge:SetColorTexture(0.96, 0.77, 0.09, 0.9)
  bg:SetDrawLayer("ARTWORK")
  dialog.text = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  dialog.text:SetPoint("TOPLEFT", 16, -16)
  dialog.text:SetPoint("TOPRIGHT", -16, -16)
  dialog.text:SetJustifyH("LEFT")
  dialog.text:SetSpacing(4)
  dialog.confirm = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
  dialog.confirm:SetSize(140, 26)
  dialog.confirm:SetPoint("BOTTOMLEFT", 16, 14)
  dialog.confirm:SetText("Confirm purchase")
  dialog.cancel = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
  dialog.cancel:SetSize(100, 26)
  dialog.cancel:SetPoint("BOTTOMRIGHT", -16, 14)
  dialog.cancel:SetText("Cancel")
  dialog.cancel:SetScript("OnClick", function() ns.CancelPurchase() end)
  dialog:Hide()
  return dialog
end

local function AfterPurchase(id)
  -- refresh the listings for this item so the screen shows what is left
  C_Timer.After(1, function()
    if ns.CanTrade() and not ns.scanState.running then ns.StartWatchScan({ id }) end
  end)
end

-- Gear's bids have ended: a one-line summary of what they bought, and a rescan of what is left.
-- The rescan waits until here, so it can never change the listings between two bids.
local function EndAuctions(purchase, stopped)
  if dialog then dialog.confirm:Enable() end   -- a bid disabled it, and the next purchase shares it
  if purchase.bought == 0 and purchase.failed == 0 then return end
  local line = string.format("Bought %d x %s for %s.", purchase.bought, ns.Name(purchase.id), ns.Money(purchase.spent))
  if purchase.failed > 0 then
    line = line .. string.format(" %d %s failed.", purchase.failed, purchase.failed == 1 and "bid" or "bids")
  end
  if purchase.bought < purchase.wanted then line = line .. " Stopped: " .. stopped .. "." end
  ns.Print(line)
  AfterPurchase(purchase.id)
end

-- note: why, passed to the purchase's onEnd so its owner knows nothing was bought
function ns.CancelPurchase(note)
  local purchase = pending
  -- a gear bid already sent may still buy: it stays pending, so nothing else starts, and ends
  -- once the game answers it or the answer times out. A second cancel, or the auction house
  -- closing, ends it now, and the bid's completion is still recorded when it comes.
  if purchase and purchase.kind == "item" and purchase.bidding and not purchase.cancelled and ns.ahOpen then
    purchase.cancelled = true
    dialog:Hide()
    return
  end
  if purchase and purchase.kind == "item" and purchase.bidding then
    purchase.answerTimer:Cancel()
    late[#late + 1] = { id = purchase.id, auction = purchase.bidding }
  end
  local onEnd = pending and pending.onEnd
  if pending and pending.kind == "commodity" and C_AuctionHouse.CancelCommoditiesPurchase then
    C_AuctionHouse.CancelCommoditiesPurchase()
  end
  pending = nil
  Unregister()
  if dialog then dialog:Hide() end
  if purchase and purchase.kind == "item" then EndAuctions(purchase, "cancelled") end
  if onEnd then onEnd(false, note or "Purchase cancelled") end
end

-- A purchase that ended without buying. Callers with their own onEnd decide what happens next.
local function EndUnbought(message, note)
  local id, onEnd = pending.id, pending.onEnd
  ns.CancelPurchase(note)
  if not onEnd then
    ns.Print(message .. " Rescanning.")
    AfterPurchase(id)
  end
end

function ns.HasPendingPurchase()
  return pending ~= nil
end

-- purchase: what ns.StartCommodityPurchase returned. Confirms only that purchase, once quoted;
-- returns false when it is no longer the one waiting.
function ns.ConfirmPurchase(purchase)
  if not pending or pending ~= purchase or not pending.total then return false end
  C_AuctionHouse.ConfirmCommoditiesPurchase(pending.id, pending.qty)
  if dialog then dialog:Hide() end
  return true
end

local function ShowQuote(totalPrice)
  local d = GetDialog()
  local purchase = pending
  d.text:SetText(string.format("Buy %d x %s\nTotal: %s  (about %s each)\nResale break-even after the cut: %s each",
    pending.qty, ns.Name(pending.id), ns.Money(totalPrice), ns.Money(totalPrice / pending.qty),
    ns.Money(math.ceil((totalPrice / pending.qty) / (1 - ns.Cfg("ahCut"))))))
  d.confirm:SetScript("OnClick", function() ns.ConfirmPurchase(purchase) end)
  d.confirm:Enable()
  d:Show()
end

local OnBidAnswer

-- The oldest late bid on auctionID, taken off the list; nil when there is none
local function TakeLate(auctionID)
  for i, bid in ipairs(late) do
    if bid.auction.id == auctionID then return table.remove(late, i) end
  end
end

-- A late bid's completion: recorded, with a line of its own, as its purchase already summed up
local function OnLateCompletion(bid)
  if not pending then Unregister() end
  ns.AddPosition(bid.id, 1, bid.auction.price)
  ns.Print(string.format("Bought 1 more x %s for %s: a bid sent before the purchase ended.",
    ns.Name(bid.id), ns.Money(bid.auction.price)))
  AfterPurchase(bid.id)
end

buyer:SetScript("OnEvent", function(_, event, ...)
  local bid = event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and TakeLate(...)
  if bid then
    OnLateCompletion(bid)
    return
  end
  -- an error with no bid of a live purchase waiting answers the oldest late bid: it bought nothing
  if #late > 0 and event == "AUCTION_HOUSE_SHOW_ERROR" and not (pending and pending.bidding) then
    table.remove(late, 1)
    if not pending then Unregister() end
    return
  end
  if not pending then return end
  if pending.kind == "item" then OnBidAnswer(event, ...) return end
  local unitPrice, totalPrice = ...
  if event == "COMMODITY_PRICE_UPDATED" then
    if pending.onQuote then
      pending.total = totalPrice
      pending.onQuote(unitPrice, totalPrice)
      return
    end
    local overLimit = pending.unitLimit and unitPrice and unitPrice >= pending.unitLimit
    if not totalPrice or totalPrice > pending.maxTotal or overLimit then
      EndUnbought("The price moved before the purchase. Nothing was bought.")
      return
    end
    pending.total = totalPrice
    ShowQuote(totalPrice)
  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    EndUnbought("Those units are no longer available.", "No longer available")
  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    local id, qty, total, onEnd = pending.id, pending.qty, pending.total or pending.maxTotal, pending.onEnd
    ns.AddPosition(id, qty, total)
    ns.Print(string.format("Bought %d x %s for %s.", qty, ns.Name(id), ns.Money(total)))
    pending = nil
    Unregister()
    if dialog then dialog:Hide() end
    if onEnd then onEnd(true, string.format("Bought %d for %s", qty, ns.Money(total)), total) else AfterPurchase(id) end
  elseif event == "COMMODITY_PURCHASE_FAILED" then
    ns.Print("The purchase failed. Nothing was bought.")
    local id, onEnd = pending.id, pending.onEnd
    pending = nil
    Unregister()
    if dialog then dialog:Hide() end
    if onEnd then onEnd(false, "Purchase failed") else AfterPurchase(id) end
  end
end)

-- Start buying the qty cheapest units of a commodity. The game answers with a price quote.
-- onQuote(unitPrice, totalPrice): optional; replaces the confirm dialog, and the caller then
-- calls ns.ConfirmPurchase or ns.CancelPurchase. onEnd(bought, note, total): optional; replaces the
-- automatic rescan, and also runs when the purchase is cancelled. Returns the purchase, to pass
-- to ns.ConfirmPurchase, or nil when another purchase is still waiting.
function ns.StartCommodityPurchase(id, qty, maxTotal, onQuote, onEnd)
  if pending then return nil end
  pending = { id = id, qty = qty, maxTotal = maxTotal, kind = "commodity", onQuote = onQuote, onEnd = onEnd }
  for i = 1, #PURCHASE_EVENTS do buyer:RegisterEvent(PURCHASE_EVENTS[i]) end
  C_AuctionHouse.StartCommoditiesPurchase(id, qty)
  return pending
end

local BidOnNextAuction

-- Gear buys one unit a Confirm click, since every bid needs its own click. One bid of an item
-- row's price buys one of its units (Scan.lua's ReadItems), so the dialog bids on the cheapest
-- row under limit until its units are used up, then on the next. Each bid waits up to BID_TIMEOUT
-- for the game's answer, and only a completed one counts toward wanted. It ends when wanted are bought, none
-- is left under limit, the gold runs out or Cancel is clicked.
local function ShowNextAuction()
  local purchase = pending
  local auction = purchase.auctions[1]
  local stopped = (purchase.bought >= purchase.wanted and "done")
    or ((not auction or auction.price >= purchase.limit) and "nothing else under " .. ns.Money(purchase.limit))
    -- the gold the game shows may lag the bids just placed
    or (math.min(GetMoney(), purchase.money - purchase.spent) < auction.price
      and "not enough gold for the next at " .. ns.Money(auction.price))
  if stopped then
    pending = nil
    Unregister()
    if dialog then dialog:Hide() end
    EndAuctions(purchase, stopped)
    return
  end
  local d = GetDialog()
  d.text:SetText(string.format("Buy %s\nBought %d of %d  ·  next: %s\nEach Confirm buys one at the cheapest price left.",
    ns.Name(purchase.id), purchase.bought, purchase.wanted, ns.Money(auction.price)))
  d.confirm:SetScript("OnClick", BidOnNextAuction)
  d.confirm:Enable()
  d:Show()
end

-- Opens the game's own window with item id's name in its search box, where the game's Buyout
-- buys it. Only the box's text is set, so the game's search, listing and Buyout run none of our code.
local function BuyInGame(id, reason)
  local name = ns.Name(ns.BaseID(id))
  local find = ns.Window.ShowGameSearch(name) and string.format("with %s in its search box: press Search", name)
    or string.format("on another tab: click its Buy tab, search for %s", name)
  ns.Print(string.format("%s The game's window is open %s, pick the listing and press Buyout there,"
    .. " then the MarketWall button to come back.", reason, find))
end

local function BlockedReason(id)
  return string.format("The game blocked MarketWall's bid on %s.", ns.Name(id))
end

-- A bid the game blocked or never answered: its purchase ends, so Buy works again, and the game's
-- window takes over
local function HandOver(purchase, reason, stopped)
  pending = nil
  Unregister()
  dialog:Hide()
  EndAuctions(purchase, stopped)
  BuyInGame(purchase.id, reason)
end

-- A bid the game never answered also joins the late ones, still recorded if it completes
local function EndUnanswered(purchase)
  late[#late + 1] = { id = purchase.id, auction = purchase.bidding }
  HandOver(purchase, string.format("The game didn't answer the bid on %s within %d seconds; it is still recorded if it goes through.",
    ns.Name(purchase.id), BID_TIMEOUT), "the game didn't answer a bid")
end

function BidOnNextAuction()
  local purchase = pending
  if not purchase or purchase.kind ~= "item" or purchase.bidding then return end
  purchase.bidding = purchase.auctions[1]
  dialog.confirm:Disable()
  -- before the bid: the game may block it while PlaceBid runs
  purchase.answerTimer = C_Timer.NewTimer(BID_TIMEOUT, function() EndUnanswered(purchase) end)
  C_AuctionHouse.PlaceBid(purchase.bidding.id, purchase.bidding.price)
end

-- arg: the completed purchase's auction ID, which must be the bid's, or for ADDON_ACTION_BLOCKED
-- the addon whose call the game blocked
function OnBidAnswer(event, arg)
  local purchase, auction = pending, pending.bidding
  if not auction then return end
  if event == "ADDON_ACTION_BLOCKED" then
    if arg == ADDON then
      bidsBlocked = true
      purchase.answerTimer:Cancel()
      HandOver(purchase, BlockedReason(purchase.id), "the game blocked a bid")
    end
    return
  end
  if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and arg ~= auction.id then return end
  purchase.bidding = nil
  purchase.answerTimer:Cancel()
  if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
    ns.AddPosition(purchase.id, 1, auction.price)
    purchase.bought, purchase.spent = purchase.bought + 1, purchase.spent + auction.price
    auction.qty = auction.qty - 1
  else
    purchase.failed = purchase.failed + 1
    auction.qty = 0   -- sold to someone else, or not buyable: never bid on it again
  end
  -- out of the listings once used up, so no later bid lands on it before the rescan
  if auction.qty <= 0 then table.remove(purchase.auctions, 1) end
  if purchase.cancelled then ns.CancelPurchase() else ShowNextAuction() end
end

-- Buy every unit priced under limit, or the maxUnits cheapest of them when given. An item that
-- is not a commodity buys them one unit a Confirm click. Needs listings scanned within the last two minutes.
function ns.BuyUnder(id, limit, maxUnits)
  local blocked = ns.TradeBlocked()
  if blocked then ns.Print(blocked) return end
  if pending then ns.Print("A purchase is already waiting for confirmation.") return end
  local held = ns.ladders[id]
  -- "unknown": the game hadn't said whether it sells by quantity; a new search asks again
  if not held or held.kind == "scan" or held.kind == "unknown" or time() - held.t > 120 then
    ns.Print("Listings are out of date. Rescanning, then press Buy again.")
    if not ns.scanState.running then ns.StartWatchScan({ id }) end
    return
  end
  if not limit then ns.Print("Set a buy price first.") return end

  if held.kind == "commodity" then
    local units, cost = W.UnitsUnder(held.ladder, limit, maxUnits)
    if units == 0 then ns.Print("Nothing is listed under " .. ns.Money(limit) .. ".") return end
    if GetMoney() < cost then
      ns.Print("Not enough gold: that costs " .. ns.Money(cost) .. ".")
      return
    end
    local purchase = ns.StartCommodityPurchase(id, units, cost)
    if purchase then purchase.unitLimit = limit end   -- the quote's unit price must stay under limit too
  elseif held.kind == "item" then
    local auctions = held.auctions or {}
    local auction = auctions[1]
    if not auction or auction.price >= limit then
      ns.Print("Nothing is listed under " .. ns.Money(limit) .. ".")
      return
    end
    if GetMoney() < auction.price then
      ns.Print("Not enough gold: that costs " .. ns.Money(auction.price) .. ".")
      return
    end
    if bidsBlocked then BuyInGame(id, BlockedReason(id)) return end
    local under = 0
    for i = 1, #auctions do
      if auctions[i].price < limit then under = under + auctions[i].qty end
    end
    pending = { id = id, kind = "item", auctions = auctions, limit = limit,
      wanted = math.min(maxUnits or under, under), bought = 0, failed = 0, spent = 0, money = GetMoney() }
    for i = 1, #BID_EVENTS do buyer:RegisterEvent(BID_EVENTS[i]) end
    ShowNextAuction()
  else
    ns.Print("Nothing is listed for this item right now.")
  end
end
