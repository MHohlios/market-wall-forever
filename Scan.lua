-- MarketWall: watchlist scans (targeted searches) and full market scans (replicate)
local _, ns = ...
local W = ns.Wall

local COMMODITY_SORTS = { { sortOrder = 0, reverseSort = false } }
local SEARCH_TIMEOUT = 8
local MAX_TRIES = 3
local MAX_MORE = 8

local scanner = CreateFrame("Frame")
local state = { queue = {}, active = nil, total = 0, done = 0 }
ns.scanState = state

local function Status(text, fraction)
  ns.statusText = text
  ns.statusTime = GetTime()
  ns.progress = fraction
  if ns.UpdateStatus then ns.UpdateStatus() end
end

local function FinishWatchScan(aborted)
  scanner:SetScript("OnUpdate", nil)
  scanner:UnregisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
  scanner:UnregisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
  scanner:UnregisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED")
  state.active = nil
  state.queue = {}
  state.running = false
  if aborted then
    Status("Scan stopped")
  else
    local r = ns.R()
    local deals = 0
    for id in pairs(r.watch) do
      if ns.WatchStatus(id) == "buy" then deals = deals + 1 end
    end
    if state.alert then r.lastWatch = time() end
    if deals > 0 and state.alert then
      Status(deals .. " watched item(s) under your buy price")
      ns.Print(deals .. " watched item(s) are under your buy price.")
      if ns.Cfg("sound") and PlaySound then
        PlaySound((SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master")
      end
    else
      Status("Scan complete")
    end
  end
  ns.Mobs.Invalidate()   -- new walls and supply change what drops are worth
  if ns.RefreshUI then ns.RefreshUI() end
  local cb = state.onDone
  state.onDone = nil
  if cb then cb(not aborted and state.answered) end
end

local function NextItem()
  local id = table.remove(state.queue, 1)
  if not id then
    ns.Timed("watchlist scan finished", 0, FinishWatchScan, false)
    return
  end
  state.active = {
    id = id,
    key = ns.SearchKey(id),
    phase = "send",
    tries = 0,
    more = 0,
    started = GetTime(),
  }
  Status(string.format("Scanning %d of %d: %s", state.done + 1, state.total, ns.Name(id)), state.done / state.total)
end

local function CompleteItem(ladderMap, kind, auctions)
  local a = state.active
  if not a then return end
  -- a single-try search that got no answer proves nothing about the listings: record nothing
  if kind ~= "none" or not state.once then
    local ladder, total = W.SortLadder(ladderMap)
    local now = time()
    ns.ladders[a.id] = { ladder = ladder, total = total, t = now, kind = kind, auctions = auctions }
    ns.R().supplied[a.id] = total >= ns.Cfg("minSupply") or nil   -- the latest search decides, until the next full scan
    local wall = ns.Record(a.id, ladder, total, now)
    ns.UpdateBait(a.id, ladder, wall, ns.StatsFor(a.id), now, kind == "commodity")
    state.answered = true
  end
  state.done = state.done + 1
  state.active = nil
  if ns.RefreshUI then ns.RefreshUI() end
  NextItem()
end

local function ReadCommodity(id)
  local map = {}
  local n = C_AuctionHouse.GetNumCommoditySearchResults(id) or 0
  for i = 1, n do
    local info = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
    if info and info.unitPrice and info.quantity and info.quantity > 0 then
      map[info.unitPrice] = (map[info.unitPrice] or 0) + info.quantity
    end
  end
  return map
end

-- An item search row groups auctions of one unit each at one price: buyoutAmount is that
-- price, and quantity counts the units. A row of 39 bags at 61s reads buyoutAmount 61s,
-- quantity 39, and a bid of buyoutAmount on its auctionID buys one bag. (A full scan's buyout
-- is the whole auction's.) auctions: { id, price, qty } per row, cheapest first.
-- Only rows of priceKey count: whether the server keeps a search to the suffix it was sent with
-- is unknown, so each row's own link or item key says which suffix it is. For a suffix key the
-- item key comes first: this client's links don't carry the suffix where ns.PriceKey reads it,
-- so its full scans and bags key suffix gear by the bare item ID, which goes by the link.
local function RowKey(info, key, priceKey)
  if type(priceKey) ~= "number" and info.itemKey then return ns.ItemKeyPriceKey(info.itemKey) end
  return ns.PriceKey(info.itemLink) or ns.ItemKeyPriceKey(info.itemKey or key)
end

local function ReadItems(key, priceKey)
  local map, auctions = {}, {}
  local n = C_AuctionHouse.GetNumItemSearchResults(key) or 0
  for i = 1, n do
    local info = C_AuctionHouse.GetItemSearchResultInfo(key, i)
    local rowKey = info and RowKey(info, key, priceKey)
    if rowKey == priceKey and info.buyoutAmount and info.buyoutAmount > 0 then
      local qty = math.max(info.quantity or 1, 1)
      map[info.buyoutAmount] = (map[info.buyoutAmount] or 0) + qty
      auctions[#auctions + 1] = { id = info.auctionID, price = info.buyoutAmount, qty = qty }
    end
  end
  table.sort(auctions, function(x, y) return x.price < y.price end)
  return map, auctions
end

-- Records an item search's rows (a.map, a.auctions) as the kind its item key says. The game
-- sells what its key calls a commodity by quantity in one purchase, as its own buy frame does,
-- whichever search event answered. A key whose info never came is "unknown": its prices count,
-- and Buy searches again before buying.
local function CompleteItems(a)
  scanner:UnregisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED")
  local info = C_AuctionHouse.GetItemKeyInfo(a.key)
  if not info then
    CompleteItem(a.map, "unknown")
  elseif info.isCommodity then
    CompleteItem(a.map, "commodity")
  else
    CompleteItem(a.map, "item", a.auctions)
  end
end

local function Retry()
  local a = state.active
  a.tries = a.tries + 1
  if state.once or a.tries >= MAX_TRIES then
    -- nothing listed, or the server never answered: record as empty and move on
    CompleteItem({}, "none")
  else
    a.phase = "send"
    a.started = GetTime()
  end
end

-- Gear of the shown Disenchant list whose item data was still loading when its deals were
-- priced, by the item ID GET_ITEM_INFO_RECEIVED names: { [item ID] = { [price key] = price } }
local loadingGear = {}

-- A full scan's deals while its batches price them, so gear whose data arrives meanwhile joins
-- them: { deals =, waiting = (as loadingGear), cut =, depositOf = }; nil between scans
local pricing

local function ListenForGear()
  if next(loadingGear) or (pricing and next(pricing.waiting)) then
    scanner:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  else
    scanner:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
  end
end

-- Adds gear still loading, { [price key] = price }, to waiting by item ID
local function AwaitGear(waiting, loading)
  for key, price in pairs(loading) do
    local id = ns.BaseID(key)
    waiting[id] = waiting[id] or {}
    waiting[id][key] = price
  end
  ListenForGear()
end

-- Slots a deal into the Disenchant list by profit
local function InsertDeal(deal)
  local at = #ns.disenchants + 1
  for i, d in ipairs(ns.disenchants) do
    if deal.profit > d.profit then at = i break end
  end
  table.insert(ns.disenchants, at, deal)
end

-- Prices every suffix of item id that waited for its data, and slots any deal into the
-- Disenchant list, or into the deals of the full scan still pricing them. MarketWall's window
-- redraws on the same event.
local function AddLoadedGear(id)
  local loaded = loadingGear[id]
  if loaded then
    loadingGear[id] = nil
    for _, deal in ipairs(ns.FindDisenchantDeals(loaded, ns.Cfg("ahCut"), ns.Mobs.GamePrices().deposit)) do
      InsertDeal(deal)
    end
  end
  local scanned = pricing and pricing.waiting[id]
  if scanned then
    pricing.waiting[id] = nil
    for _, deal in ipairs(ns.FindDisenchantDeals(scanned, pricing.cut, pricing.depositOf)) do
      pricing.deals[#pricing.deals + 1] = deal
    end
  end
  ListenForGear()
end

-- The last full scan's gear buyouts, kept to reprice its deals when the deposits change.
-- depositChanges counts the changes, so a full scan can tell one came while it priced deals.
local scannedGear, dealsStale, depositChanges = {}, false, 0

-- Sets the Disenchant list from gear buyouts at today's walls and fees, and waits for the data
-- of any gear still loading
local function FindDeals(gearPrices)
  local loading
  ns.disenchants, loading = ns.FindDisenchantDeals(gearPrices, ns.Cfg("ahCut"), ns.Mobs.GamePrices().deposit)
  loadingGear = {}
  AwaitGear(loadingGear, loading)
end

-- The Sell duration or a learned deposit rate changed: the deals are repriced when next shown
function ns.DisenchantDepositsChanged()
  dealsStale = true
  depositChanges = depositChanges + 1
end

-- The Disenchant list, repriced first if the deposits changed since
function ns.DisenchantDeals()
  if dealsStale then
    dealsStale = false
    FindDeals(scannedGear)
  end
  return ns.disenchants
end

-------------------------------------------------------------------------------
-- /mw debug search <itemID>: print the next search result the game sends for one item
-------------------------------------------------------------------------------
local DEBUG_ROWS = 3
local debugID
local debugger = CreateFrame("Frame")

local function DebugRows(event, id, itemKey)
  local rows = {}
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    for i = 1, math.min(DEBUG_ROWS, C_AuctionHouse.GetNumCommoditySearchResults(id) or 0) do
      local info = C_AuctionHouse.GetCommoditySearchResultInfo(id, i) or {}
      rows[i] = string.format("unitPrice=%s quantity=%s", tostring(info.unitPrice), tostring(info.quantity))
    end
  else
    for i = 1, math.min(DEBUG_ROWS, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0) do
      local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i) or {}
      -- the row's suffix and price key show whether the server keeps a search to one suffix
      rows[i] = string.format("buyoutAmount=%s quantity=%s itemSuffix=%s key=%s", tostring(info.buyoutAmount),
        tostring(info.quantity), tostring(info.itemKey and info.itemKey.itemSuffix), tostring(ns.PriceKey(info.itemLink)))
    end
  end
  return rows
end

-- Prints a search result for the item being debugged, once, with the search active when it came
local function DebugResult(event, arg1)
  local id = type(arg1) == "table" and arg1.itemID or arg1
  if not debugID or id ~= debugID then return end
  debugID = nil
  debugger:UnregisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
  debugger:UnregisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
  local a = state.active
  local item = type(arg1) == "table"
  ns.Print(string.format("Debug search %d: %s, kind %s, active search %s (%s)%s", id, event,
    item and "item" or "commodity", a and tostring(a.id) or "none", a and a.phase or "-",
    item and ", suffix " .. tostring(arg1.itemSuffix) or ""))
  for i, row in ipairs(DebugRows(event, id, arg1)) do print(string.format("  row %d: %s", i, row)) end
end

-- While a scan runs, the scanner prints first, before it acts on the result
debugger:SetScript("OnEvent", function(_, event, arg1)
  if not state.running then DebugResult(event, arg1) end
end)

-- Waits, sending nothing, for the next search result for item id
function ns.DebugSearch(id)
  debugID = id
  debugger:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
  debugger:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
  ns.Print("Waiting for the next search result for item " .. id .. ". Select it on the Sell page or press refresh.")
end

scanner:SetScript("OnEvent", function(_, event, arg1)
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_UPDATED" then
    DebugResult(event, arg1)
  end
  if event == "REPLICATE_ITEM_LIST_UPDATE" then
    ns.OnReplicateReady()
    return
  end
  if event == "GET_ITEM_INFO_RECEIVED" then
    AddLoadedGear(arg1)
    return
  end
  local a = state.active
  if event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
    if a and a.phase == "keyInfo" and arg1 == a.key.itemID and C_AuctionHouse.GetItemKeyInfo(a.key) then
      CompleteItems(a)
    end
    return
  end
  if not a or a.phase ~= "wait" then return end
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    if arg1 ~= a.id then return end
    local has = C_AuctionHouse.HasSearchResults(a.key)
    local full = C_AuctionHouse.HasFullCommoditySearchResults(a.id)
    local qty = C_AuctionHouse.GetCommoditySearchResultsQuantity(a.id) or 0
    if (not has) or (not full and qty == 0) then
      Retry()
    elseif not full and a.more < MAX_MORE then
      a.more = a.more + 1
      a.deadline = GetTime() + SEARCH_TIMEOUT
      C_AuctionHouse.RequestMoreCommoditySearchResults(a.id)
    else
      CompleteItem(ReadCommodity(a.id), "commodity")
    end
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    if type(arg1) ~= "table" or arg1.itemID == nil then return end
    -- the searched suffix, or none if the server drops it; never another suffix's result
    local eventKey = ns.ItemKeyPriceKey(arg1)
    if eventKey ~= a.id and eventKey ~= ns.BaseID(a.id) then return end
    local has = C_AuctionHouse.HasSearchResults(arg1)
    local full = C_AuctionHouse.HasFullItemSearchResults(arg1)
    local qty = C_AuctionHouse.GetItemSearchResultsQuantity(arg1) or 0
    if (not has) or (not full and qty == 0) then
      Retry()
    elseif not full and a.more < MAX_MORE then
      a.more = a.more + 1
      a.deadline = GetTime() + SEARCH_TIMEOUT
      C_AuctionHouse.RequestMoreItemSearchResults(arg1)
    else
      a.map, a.auctions = ReadItems(arg1, a.id)
      if C_AuctionHouse.GetItemKeyInfo(a.key) then
        CompleteItems(a)
      else
        -- the call above asked the game for the key's info: wait for it to say which kind
        a.phase = "keyInfo"
        a.deadline = GetTime() + SEARCH_TIMEOUT
        scanner:RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED")
      end
    end
  end
end)

local Step
local function OnUpdate()
  -- one failure must never repeat every frame: stop the scan and report it once
  local ok, err = pcall(Step)
  if not ok then
    FinishWatchScan(true)
    ns.Print("Scan stopped by an error: " .. tostring(err))
  end
end

Step = function()
  if not ns.ahOpen then
    FinishWatchScan(true)
    return
  end
  local a = state.active
  if not a then return end
  local now = GetTime()
  if a.phase == "send" then
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then return end
    -- searches for items whose key info is not cached yet get dropped by the client
    if not C_AuctionHouse.GetItemKeyInfo(a.key) and now - a.started < 4 then return end
    -- price-ascending works for both stackable goods and single items; results are re-sorted locally anyway
    C_AuctionHouse.SendSearchQuery(a.key, COMMODITY_SORTS, false)
    a.phase = "wait"
    a.deadline = now + SEARCH_TIMEOUT
  elseif a.phase == "wait" and now > a.deadline then
    Retry()
  elseif a.phase == "keyInfo" and now > a.deadline then
    CompleteItems(a)
  end
end

-- Whether an item's listings (ns.ladders) need a live search before a page shows them: none
-- loaded, only the full scan's, or over 30 seconds old
function ns.ListingsStale(held)
  return not held or held.kind == "scan" or time() - held.t > 30
end

-- ids: optional list of item IDs. Default is the whole watchlist.
-- onDone(answered): answered is false when the scan was stopped or a single-try search got no answer.
-- once: send one search per item, never retry, and record nothing when it gets no answer.
function ns.StartWatchScan(ids, onDone, once)
  local blocked = ns.TradeBlocked()
  if blocked then
    ns.Print(blocked)
    return
  end
  if state.running or ns.fullScanRunning then
    ns.Print("A scan is already running.")
    return
  end
  local queue = {}
  if ids then
    for i = 1, #ids do queue[i] = ids[i] end
  else
    for id in pairs(ns.R().watch) do queue[#queue + 1] = id end
    table.sort(queue, ns.KeyLess)
  end
  if #queue == 0 then
    ns.Print("Your watchlist is empty. Add an item first.")
    return
  end
  state.queue = queue
  state.total = #queue
  state.done = 0
  state.running = true
  state.onDone = onDone
  state.once = once
  state.answered = false
  state.alert = (ids == nil)
  scanner:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
  scanner:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
  scanner:SetScript("OnUpdate", OnUpdate)
  NextItem()
end

-- One search for one item, sent during this press or not at all, so nothing waits to go out
-- later. Returns false, sending nothing, while the game throttles searches or the item's key
-- info is still loading. Otherwise Step sends the query before this returns.
function ns.SearchNow(id, onDone)
  if not ns.CanTrade() then return false end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then return false end
  if not C_AuctionHouse.GetItemKeyInfo(ns.SearchKey(id)) then return false end
  ns.StartWatchScan({ id }, onDone, true)
  Step()
  return true
end

function ns.OnAuctionHouseClosed()
  if state.running then FinishWatchScan(true) end
  if ns.fullScanRunning then
    ns.fullScanRunning = false
    scanner:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
    Status("Full scan stopped: auction house closed")
  end
  if ns.CancelPurchase then ns.CancelPurchase() end
end

-------------------------------------------------------------------------------
-- Full market scan
-------------------------------------------------------------------------------
local REPLICATE_COOLDOWN = 15 * 60

function ns.FullScanCooldown()
  local last = MarketWallDB.lastReplicate or 0
  local left = REPLICATE_COOLDOWN - (time() - last)
  if left < 0 then left = 0 end
  return left
end

-- Turn accumulated { [price key] = { [unitPrice] = units } } into records, snipes, dips and
-- disenchant deals. gear: the set of keys that are weapons or armor.
local function Finalize(maps, names, gear, stamp)
  local r = ns.R()
  -- gear last: its disenchant deals are priced as it is recorded, so they find their
  -- materials at today's walls, a batch a frame instead of all on the last one
  local ids, gearIDs = {}, {}
  for id in pairs(maps) do
    if gear[id] then gearIDs[#gearIDs + 1] = id else ids[#ids + 1] = id end
  end
  local firstGear = #ids + 1
  for _, id in ipairs(gearIDs) do ids[#ids + 1] = id end
  for id, name in pairs(names) do r.names[id] = name end
  local snipes, dips = {}, {}
  local gearPrices = {}   -- cheapest buyout of each weapon and armor item, for disenchant deals
  local supplied = {}     -- items with at least minSupply units listed; the rest are thin markets
  local cut = ns.Cfg("ahCut")
  pricing = { deals = {}, waiting = {}, cut = cut, depositOf = ns.Mobs.GamePrices().deposit }
  local changesBefore = depositChanges
  local minSupply = ns.Cfg("minSupply")
  local index = 1
  local STEP = 200
  local function Publish()
    ns.ClearStaleBait(stamp)
    ns.snipes, ns.dips = snipes, dips
    -- gear still loading now waits to join the list shown, so its deals are sorted here
    table.sort(pricing.deals, function(a, b) return a.profit > b.profit end)
    ns.disenchants, loadingGear, pricing = pricing.deals, pricing.waiting, nil
    ListenForGear()
    -- deposits that changed while the deals were priced reprice them when next shown
    scannedGear, dealsStale = gearPrices, depositChanges ~= changesBefore
    ns.lastFullScan = stamp
    r.lastFull = stamp
    r.supplied = supplied
    ns.Mobs.Invalidate()
    ns.fullScanRunning = false
    local shownSnipes, shownDips = #ns.PassingSnipes(), #ns.PassingDips()
    Status(string.format("Full scan complete: %d items, %d snipes, %d dips", #ids, shownSnipes, shownDips))
    ns.Print(string.format("Full scan complete: %d items recorded, %d snipes, %d dips.", #ids, shownSnipes, shownDips))
    if shownSnipes > 0 and ns.Cfg("sound") and PlaySound then
      PlaySound((SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master")
    end
    if ns.RefreshUI then ns.RefreshUI() end
  end
  local ticker, sorted
  ticker = C_Timer.NewTicker(0, function()
    -- after the last batch, one frame sorts the lists and the next sets them
    if index > #ids and not sorted then
      table.sort(snipes, function(a, b) return a.profit > b.profit end)
      table.sort(dips, function(a, b) return a.under > b.under end)
      sorted = true
      return
    end
    if index > #ids then
      ticker:Cancel()
      ns.Timed("full scan finished", 0, Publish)
      return
    end
    local last = math.min(index + STEP - 1, #ids)
    local batchGear = {}
    for i = index, last do
      local id = ids[i]
      local ladder, total = W.SortLadder(maps[id])
      -- recorded first, so an item's first scan has today's wall to fall back on
      local wall, minPrice = ns.Record(id, ladder, total, stamp)
      local stats = ns.StatsFor(id)
      ns.UpdateBait(id, ladder, wall, stats, stamp)
      if i >= firstGear then gearPrices[id], batchGear[id] = ladder[1].p, ladder[1].p end
      if total >= minSupply then supplied[id] = true end
      if wall then
        if r.watch[id] then
          ns.ladders[id] = { ladder = ladder, total = total, t = stamp, kind = "scan" }
        end
        local snipe, dip = ns.FullScanDeals(id, ladder, total, wall, minPrice, stats, cut)
        if snipe then snipes[#snipes + 1] = snipe end
        if dip then dips[#dips + 1] = dip end
      end
    end
    if next(batchGear) then
      local found, loading = ns.FindDisenchantDeals(batchGear, cut, pricing.depositOf)
      for _, deal in ipairs(found) do pricing.deals[#pricing.deals + 1] = deal end
      AwaitGear(pricing.waiting, loading)
    end
    index = last + 1
    Status(string.format("Full scan: analysing %d of %d items", math.min(index - 1, #ids), #ids), 0.6 + 0.4 * math.min(index - 1, #ids) / math.max(1, #ids))
  end)
end

local LINK_TRIES = 10   -- seconds a full scan waits for uncached gear's links

-- Adds auction i to maps and names, and its key to gear when it is weapons or armor. False,
-- adding nothing, for gear whose link is still loading: only the link tells its random suffix,
-- so it never goes under the bare item ID.
local function ReadAuction(i, maps, names, gear)
  local name, _, qty, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
  if not (itemID and qty and qty > 0 and buyout and buyout > 0) then return true end
  local link = C_AuctionHouse.GetReplicateItemLink(i)
  if not link and ns.IsGear(itemID) then
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    return false
  end
  -- the name already reads "... of the Bear"
  local key = ns.PriceKey(link) or itemID
  local unit = math.ceil(buyout / qty)
  local map = maps[key]
  if not map then
    map = {}
    maps[key] = map
    gear[key] = ns.IsGear(itemID) or nil
  end
  map[unit] = (map[unit] or 0) + qty
  if name and name ~= "" and not names[key] then names[key] = name end
  return true
end

-- Reads the auctions left waiting for their links once a second, then calls done. Gear still
-- without a link after LINK_TRIES is left out of the scan.
local function ReadWaiting(waiting, maps, names, gear, done)
  if #waiting == 0 then return done() end
  local tries = 0
  local ticker
  ticker = C_Timer.NewTicker(1, function()
    if not ns.fullScanRunning then ticker:Cancel() return end
    local still = {}
    for _, i in ipairs(waiting) do
      if not ReadAuction(i, maps, names, gear) then still[#still + 1] = i end
    end
    waiting, tries = still, tries + 1
    Status(string.format("Full scan: waiting for %d auctions' item data", #waiting), 0.6)
    if #waiting == 0 or tries >= LINK_TRIES then
      ticker:Cancel()
      done()
    end
  end)
end

function ns.OnReplicateReady()
  scanner:UnregisterEvent("REPLICATE_ITEM_LIST_UPDATE")
  if not ns.fullScanRunning then return end
  local count = C_AuctionHouse.GetNumReplicateItems() or 0
  local maps, names, gear, waiting = {}, {}, {}, {}
  local index = 0
  local STEP = 1000
  local stamp = time()
  local ticker
  ticker = C_Timer.NewTicker(0, function()
    if not ns.fullScanRunning then ticker:Cancel() return end
    local last = math.min(index + STEP, count)
    for i = index, last - 1 do
      if not ReadAuction(i, maps, names, gear) then waiting[#waiting + 1] = i end
    end
    index = last
    Status(string.format("Full scan: reading %d of %d auctions", index, count), 0.1 + 0.5 * index / math.max(1, count))
    if index >= count then
      ticker:Cancel()
      ReadWaiting(waiting, maps, names, gear, function() Finalize(maps, names, gear, stamp) end)
    end
  end)
end

function ns.StartFullScan()
  local blocked = ns.TradeBlocked()
  if blocked then
    ns.Print(blocked)
    return
  end
  if state.running or ns.fullScanRunning then
    ns.Print("A scan is already running.")
    return
  end
  local left = ns.FullScanCooldown()
  if left > 0 then
    ns.Print(string.format("The game allows one full scan every 15 minutes. Next one in %d min %d sec.", math.floor(left / 60), left % 60))
    return
  end
  ns.fullScanRunning = true
  MarketWallDB.lastReplicate = time()
  scanner:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE")
  Status("Full scan: waiting for the server (this can take a minute)", 0.05)
  C_AuctionHouse.ReplicateItems()
end

-- Start today's full scan when the auction house opens, if none has run today
function ns.MaybeAutoScan()
  if not ns.Cfg("autoScan") or not ns.CanTrade() then return end
  local r = ns.R()
  if r.lastFull and ns.DayOf(r.lastFull) == ns.Today() then return end
  if ns.FullScanCooldown() > 0 then return end
  C_Timer.After(3, function()
    if ns.ahOpen and not ns.fullScanRunning and not state.running then
      ns.Print("Starting today's full scan.")
      ns.StartFullScan()
    end
  end)
end
