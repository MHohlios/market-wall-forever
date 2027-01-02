local addon = require("spec.helpers.addon")

-- Live searches on the Sell page: each ladder belongs to the item searched, at its real unit price
describe("a live search", function()
  local ns, fire, frames, rows, printed

  local realPrint = print
  before_each(function()
    ns, fire, frames = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    ns.ahOpen = true
    rows, printed = {}, {}
    _G.print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    _G.GetTime = function() return 0 end
    _G.C_AuctionHouse = {
      MakeItemKey = function(id) return { itemID = id } end,
      GetItemKeyInfo = function() return {} end,
      IsThrottledMessageSystemReady = function() return true end,
      SendSearchQuery = function() end,
      HasSearchResults = function() return true end,
      HasFullItemSearchResults = function() return true end,
      HasFullCommoditySearchResults = function() return true end,
      GetItemSearchResultsQuantity = function(key) return #(rows[key.itemID] or {}) end,
      GetCommoditySearchResultsQuantity = function(id) return #(rows[id] or {}) end,
      GetNumItemSearchResults = function(key) return #(rows[key.itemID] or {}) end,
      GetNumCommoditySearchResults = function(id) return #(rows[id] or {}) end,
      GetItemSearchResultInfo = function(key, i) return rows[key.itemID][i] end,
      GetCommoditySearchResultInfo = function(id, i) return rows[id][i] end,
    }
  end)
  after_each(function()
    _G.C_AuctionHouse, _G.GetTime, _G.GetMoney, _G.C_Timer, _G.print = nil, nil, nil, nil, realPrint
  end)

  local function Search(id)
    ns.StartWatchScan({ id })
    ns.scanState.active.phase = "wait"   -- the query has gone out
  end

  -- Green Silk Pack's real rows: buyoutAmount is each bag's price, not the row's total
  it("reads an item row's buyout as the price of one unit", function()
    rows[5764] = {
      { auctionID = 1, buyoutAmount = 6123, quantity = 39 },
      { auctionID = 2, buyoutAmount = 5918, quantity = 22 },
    }
    Search(5764)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5764 })
    assert.same({ { p = 5918, q = 22 }, { p = 6123, q = 39 } }, ns.ladders[5764].ladder)
  end)

  -- as Auctionator does on WoW Forever: one bid of the row's buyout buys one unit
  it("buys one unit from the cheapest row, bidding its buyout", function()
    rows[5764] = {
      { auctionID = 1, buyoutAmount = 6123, quantity = 39 },
      { auctionID = 2, buyoutAmount = 5918, quantity = 22 },
    }
    Search(5764)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5764 })
    local bids = {}
    _G.C_AuctionHouse.PlaceBid = function(id, amount) bids[#bids + 1] = { id, amount } end
    _G.GetMoney = function() return 100000 end
    _G.C_Timer = { After = function() end, NewTimer = function() return { Cancel = function() end } end }
    local before = #frames
    ns.BuyUnder(5764, 6000)
    local confirm   -- the dialog's first button
    for i = before + 1, #frames do
      if frames[i].scripts.OnClick then confirm = frames[i] break end
    end
    confirm.scripts.OnClick()
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 2)
    assert.same({ { 2, 5918 } }, bids)
    assert.same({ qty = 1, cost = 5918 }, ns.R().pos[5764])
  end)

  it("prints its finish on the next frame with /mw timing on", function()
    MarketWallDB.timing = true
    local clock = 0
    _G.debugprofilestop = function() clock = clock + 1 return clock end
    rows[5764] = { { auctionID = 1, buyoutAmount = 6123, quantity = 39 } }
    Search(5764)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5764 })
    local timer = ns.ui.timingFrame
    timer.scripts.OnUpdate(timer, 0)
    _G.debugprofilestop = nil
    assert.truthy(printed[#printed]:find("Timing: watchlist scan finished in 1.0 ms, %-?%d+ KB, next frame after 2.0 ms"))
  end)

  -- the game's own buy frame goes by the item key: a commodity buys N in one purchase
  it("buys N of what the item key calls a commodity in one purchase, though an item search answered", function()
    _G.C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
    rows[2589] = {
      { auctionID = 1, buyoutAmount = 30, quantity = 4 },
      { auctionID = 2, buyoutAmount = 32, quantity = 20 },
    }
    Search(2589)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2589 })
    assert.equal("commodity", ns.ladders[2589].kind)
    local started = {}
    _G.C_AuctionHouse.StartCommoditiesPurchase = function(id, qty) started[#started + 1] = { id, qty } end
    _G.GetMoney = function() return 100000 end
    ns.BuyUnder(2589, 40, 10)
    assert.same({ { 2589, 10 } }, started)
  end)

  describe("for an item key whose info is still loading", function()
    local keyInfo
    before_each(function()
      keyInfo = nil
      _G.C_AuctionHouse.GetItemKeyInfo = function() return keyInfo end
      rows[20750] = { { auctionID = 1, buyoutAmount = 8890, quantity = 276 } }
      Search(20750)
      fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 20750 })
    end)

    it("records nothing until the game sends the key's info", function()
      assert.is_nil(ns.ladders[20750])
      fire("ITEM_KEY_ITEM_INFO_RECEIVED", 99)   -- another item's info
      assert.is_nil(ns.ladders[20750])
    end)

    it("records a commodity once the info says so", function()
      keyInfo = { isCommodity = true }
      fire("ITEM_KEY_ITEM_INFO_RECEIVED", 20750)
      assert.equal("commodity", ns.ladders[20750].kind)
      assert.same({ { p = 8890, q = 276 } }, ns.ladders[20750].ladder)
      assert.is_false(ns.scanState.running)
    end)

    it("records gear once the info says so", function()
      keyInfo = { isCommodity = false }
      fire("ITEM_KEY_ITEM_INFO_RECEIVED", 20750)
      assert.equal("item", ns.ladders[20750].kind)
      assert.same({ { id = 1, price = 8890, qty = 276 } }, ns.ladders[20750].auctions)
    end)

    it("buys nothing when the info never comes, and searches again, then buys by what it says", function()
      local scanner   -- the one frame waiting for key info
      for _, frame in ipairs(frames) do
        if frame.events.ITEM_KEY_ITEM_INFO_RECEIVED then scanner = frame end
      end
      _G.GetTime = function() return 9 end
      scanner.scripts.OnUpdate()
      assert.equal("unknown", ns.ladders[20750].kind)
      assert.same({ { p = 8890, q = 276 } }, ns.ladders[20750].ladder)
      assert.is_false(ns.scanState.running)
      keyInfo = { isCommodity = true }   -- arrives after the search gave up on it
      fire("ITEM_KEY_ITEM_INFO_RECEIVED", 20750)
      local bids, started = {}, {}
      _G.C_AuctionHouse.PlaceBid = function(id) bids[#bids + 1] = id end
      _G.C_AuctionHouse.StartCommoditiesPurchase = function(id, qty) started[#started + 1] = { id, qty } end
      _G.GetMoney = function() return 10 ^ 9 end
      ns.BuyUnder(20750, 9000, 5)
      assert.same({}, bids)
      assert.matches("Listings are out of date", printed[#printed])
      ns.scanState.active.phase = "wait"   -- the new search has gone out
      fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 20750 })
      assert.equal("commodity", ns.ladders[20750].kind)
      ns.BuyUnder(20750, 9000, 5)
      assert.same({ { 20750, 5 } }, started)
      assert.same({}, bids)
    end)
  end)

  it("ignores another item's results arriving while an item is searched", function()
    rows[1] = { { auctionID = 1, buyoutAmount = 157, quantity = 39 } }
    rows[2] = { { unitPrice = 30, quantity = 3 } }
    rows[5764] = { { auctionID = 2, buyoutAmount = 6123, quantity = 1 } }
    Search(5764)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 1 })
    fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2)
    assert.is_nil(ns.ladders[5764])
    assert.same({}, ns.R().newest)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5764 })
    assert.same({ { p = 6123, q = 1 } }, ns.ladders[5764].ladder)
    assert.is_nil(ns.ladders[1])
    assert.is_nil(ns.ladders[2])
  end)

  describe("/mw debug search", function()
    it("prints the next raw result for that item only, then stops", function()
      rows[1] = { { buyoutAmount = 157, quantity = 39 } }
      rows[5764] = {
        { buyoutAmount = 6123, quantity = 39 },
        { buyoutAmount = 6216, quantity = 28 },
        { buyoutAmount = 6210, quantity = 27 },
        { buyoutAmount = 5918, quantity = 22 },
      }
      SlashCmdList.MARKETWALL("debug search 5764")
      Search(5764)
      local before = #printed
      fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 1 })
      assert.equal(before, #printed)
      fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5764 })
      local out = addon.Plain(table.concat(printed, "\n", before + 1))
      assert.matches("Debug search 5764: ITEM_SEARCH_RESULTS_UPDATED, kind item, active search 5764 %(wait%)", out)
      assert.matches("row 1: buyoutAmount=6123 quantity=39", out, 1, true)
      assert.matches("row 3: buyoutAmount=6210 quantity=27", out, 1, true)
      assert.is_nil(out:find("row 4", 1, true))
      local after = #printed
      fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 5764 })
      assert.equal(after, #printed)
    end)

    it("prints commodity rows by unit price", function()
      rows[2589] = { { unitPrice = 30, quantity = 3 } }
      SlashCmdList.MARKETWALL("debug search 2589")
      fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
      local out = addon.Plain(table.concat(printed, "\n"))
      assert.matches("kind commodity, active search none (-)", out, 1, true)
      assert.matches("row 1: unitPrice=30 quantity=3", out, 1, true)
    end)
  end)
end)
