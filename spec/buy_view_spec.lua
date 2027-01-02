local addon = require("spec.helpers.addon")

local function Ladder(levels)
  local ladder = {}
  for i, level in ipairs(levels) do ladder[i] = { p = level[1], q = level[2] } end
  return ladder
end

local function Result(id, suffix, minPrice, quantity)
  return { itemKey = { itemID = id, itemSuffix = suffix }, minPrice = minPrice, totalQuantity = quantity }
end

-- The game's category list, as Blizzard_AuctionData.lua builds it: a top-level category holds
-- its subcategories' filters, and each subcategory only its own
local CLOTH, HERB = { classID = 7, subClassID = 5 }, { classID = 7, subClassID = 9 }
local function Categories()
  return {
    { name = "Weapons", filters = { { classID = 2 } } },
    { name = "Trade Goods", filters = { CLOTH, HERB }, subCategories = {
      { name = "Cloth", filters = { CLOTH } },
      { name = "Herb", filters = { HERB } },
    } },
  }
end

describe("the Buy tab", function()
  local ns, fire, V, printed

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    V = ns.BuyView
    printed = {}
    ns.Print = function(text) printed[#printed + 1] = text end
    _G.C_Item = { GetItemCount = function() return 0 end }
  end)
  after_each(function()
    _G.C_Item, _G.C_AuctionHouse, _G.Enum, _G.C_Timer, _G.GetMoney, _G.AuctionCategories = nil, nil, nil, nil, nil, nil
  end)

  describe("search results", function()
    it("makes one row per price key, so each random suffix is its own row", function()
      local rows = V.ResultRows({
        Result(14256, 0, 3800, 1240),
        Result(9910, 1199, 19000, 2),   -- of the Bear
        Result(9910, 1200, 24000, 1),   -- of the Monkey
        Result(9910, 1199, 18000, 3),   -- the Bear again, at another item level
      })
      assert.same({
        { key = 14256, cheapest = 3800, listed = 1240 },
        { key = "9910:1199", cheapest = 18000, listed = 5 },
        { key = "9910:1200", cheapest = 24000, listed = 1 },
      }, rows)
    end)

    it("shows the wall, \"no wall\" for an item with only older history, and a dash for one never recorded", function()
      ns.StoreDays(1, { [ns.Today()] = { 4200 } })
      ns.R().weeks[2] = "packed weeks"
      assert.equal(4200, V.WallCell(1))
      assert.equal("no wall", addon.Plain(V.WallCell(2)))
      assert.equal("—", addon.Plain(V.WallCell(3)))
    end)

    it("prefers the live wall over the recorded one", function()
      ns.StoreDays(1, { [ns.Today()] = { 4200 } })
      ns.ladders[1] = { ladder = Ladder({ { 4000, 500 } }), total = 500, t = os.time(), kind = "commodity" }
      assert.equal(4000, V.WallCell(1))
    end)
  end)

  describe("Buy N at most X each", function()
    local ladder = Ladder({ { 36, 4 }, { 38, 60 }, { 40, 120 }, { 42, 400 } })

    it("defaults N to 1 and highlights only the cheapest level", function()
      local plan = V.Plan(ladder, 40)
      assert.same({ 1, 1, 36, 1 }, { plan.n, plan.units, plan.cost, plan.levels })
    end)

    it("defaults N to 0 when nothing is listed at or under max", function()
      local plan = V.Plan(ladder, 30)
      assert.same({ 0, 0, 0 }, { plan.n, plan.units, plan.levels })
    end)

    it("reads one unit in the singular", function()
      assert.equal("Buys 1 unit, total 36c, average 36c", addon.Plain(V.PlanText(V.Plan(ladder, 40))))
    end)

    it("buys a typed N from the cheapest levels, highlighting only the levels it reaches", function()
      local plan = V.Plan(ladder, 40, 50)
      assert.same({ 50, 50, 4 * 36 + 46 * 38, 2 }, { plan.n, plan.units, plan.cost, plan.levels })
    end)

    it("caps a typed N at what is listed, and buys nothing over max", function()
      local plan = V.Plan(ladder, 40, 9999)
      assert.same({ 584, 184, 3 }, { plan.n, plan.units, plan.levels })
    end)

    it("buys nothing without listings or a max", function()
      assert.same({ 0, 0, 0 }, { V.Plan(nil, 40).units, V.Plan(ladder, nil).units, V.Plan(ladder, 30).levels })
    end)

    it("keeps a typed N without listings, for Add to Shopping", function()
      assert.same({ 25, 0 }, { V.Plan(nil, 40, 25).n, V.Plan(nil, 40, 25).units })
    end)

    it("plans gear by its rows' units, as one bid buys one of a row's units", function()
      local plan = V.Plan(Ladder({ { 5918, 22 }, { 6123, 39 } }), 6200, 10)
      assert.same({ 10, 10, 59180 }, { plan.n, plan.units, plan.cost })
      assert.equal("Buys 10 units, total 5g 91s 80c, average 59s 18c", addon.Plain(V.PlanText(plan)))
    end)

    it("hovers its listing notes without Price each's \"your price\"", function()
      local rows = ns.SellPricing.ListingRows(Ladder({ { 40, 5 } }), 40, nil)
      assert.is_nil(rows[1].cellTips[4]:find("Your price", 1, true))
      rows = ns.SellPricing.ListingRows(Ladder({ { 40, 5 } }), 40, nil, 40)
      assert.truthy(rows[1].cellTips[4]:find("Your price", 1, true))
    end)

    it("starts Max each at the wall, else the cheapest listing", function()
      local held = { ladder = ladder, total = 584, t = os.time(), kind = "commodity" }
      assert.equal(36, V.DefaultMax(5, { ladder = Ladder({ { 36, 1 } }), total = 0 }))
      ns.ladders[5] = held
      local wall = ns.PriceView.LiveWall(5)
      assert.is_true(wall > 36)
      assert.equal(wall, V.DefaultMax(5, held))
    end)

    it("buys through BuyUnder, under max + 1, for N units", function()
      local calls = {}
      ns.BuyUnder = function(...) calls[#calls + 1] = { ... } end
      V.Buy(7, 40, 100)
      assert.same({ { 7, 41, 100 } }, calls)
    end)

    it("starts the game's purchase for N units, and cancels a quote over max", function()
      ns.ahOpen = true
      local started = {}
      _G.GetMoney = function() return 10 ^ 9 end
      _G.C_Timer = { After = function() end }
      _G.C_AuctionHouse = {
        StartCommoditiesPurchase = function(id, qty) started[#started + 1] = { id, qty } end,
        CancelCommoditiesPurchase = function() end,
      }
      ns.ladders[7] = { ladder = ladder, total = 584, t = os.time(), kind = "commodity" }
      V.Buy(7, 40, 100)
      assert.same({ { 7, 100 } }, started)
      fire("COMMODITY_PRICE_UPDATED", 41, 4 * 36 + 60 * 38 + 36 * 40)
      assert.is_false(ns.HasPendingPurchase())
    end)
  end)

  describe("Buy N of gear, one unit a Confirm click", function()
    local frames, bids, rescans, money, confirm, dialogText, timers
    local handedOver   -- { shown, searched }: the game's window, once a bid is handed over to it

    -- rows: { price, qty } per item search row, cheapest first, auction IDs 1, 2, ...
    local function Gear(rows)
      local auctions, levels = {}, {}
      for i, row in ipairs(rows) do auctions[i] = { id = i, price = row[1], qty = row[2] } end
      for i, row in ipairs(rows) do levels[i] = row end
      ns.ladders[7] = { ladder = Ladder(levels), t = os.time(), kind = "item", auctions = auctions }
    end

    -- Buy N at most max each, holding on to the dialog's Confirm button and its text
    local function Buy(max, n)
      local before = #frames
      V.Buy(7, max, n)
      for i = before + 1, #frames do
        if frames[i].scripts.OnClick and not confirm then
          confirm = frames[i]
          function confirm:Enable() self.enabled = true end
          function confirm:Disable() self.enabled = false end
        end
        if rawget(frames[i], "text") then frames[i].text.SetText = function(_, text) dialogText = addon.Plain(text) end end
      end
    end

    -- Confirm, and the game completes the bid
    local function Bought()
      confirm.scripts.OnClick()
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", bids[#bids][1])
    end

    local function Last() return addon.Plain(printed[#printed]) end

    before_each(function()
      ns, fire, frames = addon.Load()
      V = ns.BuyView
      fire("ADDON_LOADED", addon.ADDON)
      ns.Print = function(text) printed[#printed + 1] = text end
      ns.ahOpen = true
      bids, rescans, money, confirm, dialogText, timers = {}, 0, 10 ^ 9, nil, nil, {}
      _G.GetMoney = function() return money end
      _G.C_Timer = {
        After = function() rescans = rescans + 1 end,
        -- timers[i]: { seconds, fire, cancelled }
        NewTimer = function(seconds, fn)
          local timer = { seconds, fn }
          timers[#timers + 1] = timer
          return { Cancel = function() timer[3] = true end }
        end,
      }
      _G.C_AuctionHouse = { PlaceBid = function(id, amount) bids[#bids + 1] = { id, amount } end }
      handedOver = nil
      ns.Window.ShowGame = function() handedOver = { shown = true } end   -- the switch has its own specs
      _G.AuctionHouseFrame = { SearchBar = {
        shown = true,   -- false on the game's Sell and Auctions tabs
        IsShown = function(self) return self.shown end,
        SetSearchText = function(_, text) handedOver.searched = text end,
      } }
    end)
    after_each(function() _G.AuctionHouseFrame = nil end)

    it("bids on the cheapest row each click, shows progress, and stops at N", function()
      Gear({ { 100, 1 }, { 110, 1 }, { 120, 1 }, { 130, 1 } })
      Buy(200, 3)
      Bought()
      assert.matches("Bought 1 of 3  ·  next: 1s 10c", dialogText, 1, true)
      Bought()
      assert.equal(0, rescans)   -- no rescan between bids
      Bought()
      assert.same({ { 1, 100 }, { 2, 110 }, { 3, 120 } }, bids)
      assert.is_false(ns.HasPendingPurchase())
      assert.matches("^Bought 3 x .* for 3s 30c%.$", Last())
      assert.same({ { id = 4, price = 130, qty = 1 } }, ns.ladders[7].auctions)
      assert.equal(1, rescans)
      assert.same({ qty = 3, cost = 330 }, ns.R().pos[7])
    end)

    it("buys a grouped row's units one bid each, then the next row's, and never past N", function()
      Gear({ { 100, 2 }, { 110, 5 } })
      Buy(200, 4)
      for _ = 1, 4 do Bought() end
      assert.same({ { 1, 100 }, { 1, 100 }, { 2, 110 }, { 2, 110 } }, bids)
      assert.is_false(ns.HasPendingPurchase())
      assert.same({ { id = 2, price = 110, qty = 3 } }, ns.ladders[7].auctions)
      assert.same({ qty = 4, cost = 420 }, ns.R().pos[7])
    end)

    it("reaches N on the Green Silk Pack's grouped rows", function()
      Gear({ { 5918, 22 }, { 6123, 39 } })
      Buy(6200, 10)
      for _ = 1, 10 do Bought() end
      assert.equal(10, #bids)
      assert.matches("^Bought 10 x ", Last())
    end)

    it("buys one with N at its default of 1", function()
      Gear({ { 100, 3 } })
      Buy(200, 1)
      Bought()
      assert.same({ { 1, 100 } }, bids)
      assert.is_false(ns.HasPendingPurchase())
    end)

    it("never bids over max each", function()
      Gear({ { 100, 1 }, { 110, 1 }, { 300, 1 } })
      Buy(200, 10)
      Bought()
      Bought()
      assert.same({ { 1, 100 }, { 2, 110 } }, bids)
      assert.is_false(ns.HasPendingPurchase())
      assert.matches("^Bought 2 x .* for 2s 10c%.$", Last())
    end)

    it("stops when the gold left cannot pay for the next, though the game's gold lags", function()
      money = 250
      Gear({ { 100, 1 }, { 110, 1 }, { 120, 1 } })
      Buy(200, 3)
      Bought()
      Bought()
      assert.same({ { 1, 100 }, { 2, 110 } }, bids)
      assert.is_false(ns.HasPendingPurchase())
      assert.matches("Bought 2 x .* Stopped: not enough gold for the next at 1s 20c%.$", Last())
    end)

    it("counts only completed bids, and drops an auction the game refused", function()
      Gear({ { 100, 3 }, { 110, 1 } })
      Buy(200, 2)
      confirm.scripts.OnClick()
      confirm.scripts.OnClick()   -- clicked again while the bid waits: no second bid
      assert.equal(1, #bids)
      fire("AUCTION_HOUSE_SHOW_ERROR", 1)
      assert.is_nil(ns.R().pos[7])
      Bought()
      assert.same({ { 1, 100 }, { 2, 110 } }, bids)
      assert.is_false(ns.HasPendingPurchase())
      assert.matches("^Bought 1 x .* for 1s 10c%. 1 bid failed%. Stopped: nothing else under", Last())
      assert.same({ qty = 1, cost = 110 }, ns.R().pos[7])
    end)

    it("ignores another auction's completed purchase", function()
      Gear({ { 100, 1 }, { 110, 1 } })
      Buy(200, 2)
      confirm.scripts.OnClick()
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 99)
      assert.is_nil(ns.R().pos[7])
      assert.is_true(ns.HasPendingPurchase())
    end)

    it("stops on Cancel with a summary of what it bought", function()
      Gear({ { 100, 1 }, { 110, 1 }, { 120, 1 } })
      Buy(200, 3)
      Bought()
      ns.CancelPurchase()
      assert.same({ { 1, 100 } }, bids)
      assert.matches("Bought 1 x .* for 1s%. Stopped: cancelled%.$", Last())
      assert.equal(1, rescans)
    end)

    it("still records a bid the game completes after Cancel, and starts nothing new meanwhile", function()
      Gear({ { 100, 1 }, { 110, 1 }, { 120, 1 } })
      Buy(200, 3)
      confirm.scripts.OnClick()
      ns.CancelPurchase()
      assert.is_true(ns.HasPendingPurchase())
      V.Buy(7, 200, 3)
      confirm.scripts.OnClick()
      assert.equal(1, #bids)
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      assert.same({ qty = 1, cost = 100 }, ns.R().pos[7])
      assert.is_false(ns.HasPendingPurchase())
      assert.matches("^Bought 1 x .* for 1s%. Stopped: cancelled%.$", Last())
    end)

    it("ends a purchase when cancelled again, as the auction house closes, and still records its bid", function()
      Gear({ { 100, 1 } })
      Buy(200, 1)
      confirm.scripts.OnClick()
      ns.CancelPurchase()
      fire("AUCTION_HOUSE_CLOSED")
      assert.is_false(ns.HasPendingPurchase())
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      assert.same({ qty = 1, cost = 100 }, ns.R().pos[7])
      assert.matches("^Bought 1 more x .* for 1s: a bid sent before the purchase ended%.$", Last())
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)   -- answered once only
      assert.same({ qty = 1, cost = 100 }, ns.R().pos[7])
    end)

    it("ends a purchase at once when the auction house closes, and still records its bid", function()
      Gear({ { 100, 1 } })
      Buy(200, 1)
      confirm.scripts.OnClick()
      fire("AUCTION_HOUSE_CLOSED")
      assert.is_false(ns.HasPendingPurchase())
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      assert.same({ qty = 1, cost = 100 }, ns.R().pos[7])
    end)

    it("records two ended purchases' late bids, each by its own auction", function()
      Gear({ { 100, 1 }, { 110, 1 } })
      Buy(200, 1)
      confirm.scripts.OnClick()
      fire("AUCTION_HOUSE_CLOSED")
      ns.ahOpen = true
      Gear({ { 110, 1 } })
      ns.ladders[7].auctions[1].id = 2
      Buy(200, 1)
      confirm.scripts.OnClick()
      fire("AUCTION_HOUSE_CLOSED")
      assert.same({ { 1, 100 }, { 2, 110 } }, bids)
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 2)
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      assert.same({ qty = 2, cost = 210 }, ns.R().pos[7])
    end)

    it("forgets a late bid the game refused", function()
      Gear({ { 100, 2 } })
      Buy(200, 1)
      confirm.scripts.OnClick()
      ns.CancelPurchase()
      ns.CancelPurchase()
      fire("AUCTION_HOUSE_SHOW_ERROR", 1)
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      assert.is_nil(ns.R().pos[7])
    end)

    it("leaves Confirm working for the next commodity quote after a bid disabled it", function()
      Gear({ { 100, 1 } })
      Buy(200, 1)
      confirm.scripts.OnClick()
      assert.is_false(confirm.enabled)
      fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)   -- the last bid: the loop ends
      local confirmed = {}
      _G.C_AuctionHouse.StartCommoditiesPurchase = function() end
      _G.C_AuctionHouse.ConfirmCommoditiesPurchase = function(id, qty) confirmed[#confirmed + 1] = { id, qty } end
      ns.ladders[8] = { ladder = Ladder({ { 40, 10 } }), total = 10, t = os.time(), kind = "commodity" }
      V.Buy(8, 40, 5)
      fire("COMMODITY_PRICE_UPDATED", 40, 200)
      assert.is_true(confirm.enabled)
      confirm.scripts.OnClick()
      assert.same({ { 8, 5 } }, confirmed)
    end)

    describe("a bid the game never answers", function()
      -- the last bid's answer timer runs out
      local function TimeOut()
        local timer = timers[#timers]
        assert.equal(10, timer[1])
        timer[2]()
      end

      it("ends its purchase after 10 seconds, so Confirm and Buy work again, and opens the game's window", function()
        Gear({ { 100, 1 }, { 110, 1 } })
        Buy(200, 2)
        Bought()
        confirm.scripts.OnClick()
        TimeOut()
        assert.is_false(ns.HasPendingPurchase())
        assert.is_true(confirm.enabled)
        assert.matches("^Bought 1 x .* for 1s%. Stopped: the game didn't answer a bid%.$", addon.Plain(printed[#printed - 1]))
        assert.matches("^The game didn't answer the bid on .* within 10 seconds; .* press Buyout there, then the MarketWall button", Last())
        assert.same({ shown = true, searched = ns.Name(7) }, handedOver)
        Gear({ { 120, 1 } })
        ns.ladders[7].auctions[1].id = 3
        Buy(200, 1)
        assert.is_true(ns.HasPendingPurchase())
        confirm.scripts.OnClick()
        assert.same({ 3, 120 }, bids[#bids])
      end)

      it("still records the bid if it completes later", function()
        Gear({ { 100, 1 } })
        Buy(200, 1)
        confirm.scripts.OnClick()
        TimeOut()
        fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
        assert.same({ qty = 1, cost = 100 }, ns.R().pos[7])
        assert.matches("^Bought 1 more x .* a bid sent before the purchase ended%.$", Last())
      end)

      it("ends a cancelled purchase still waiting on it", function()
        Gear({ { 100, 1 } })
        Buy(200, 1)
        confirm.scripts.OnClick()
        ns.CancelPurchase()
        assert.is_true(ns.HasPendingPurchase())
        TimeOut()
        assert.is_false(ns.HasPendingPurchase())
      end)

      it("is not timed out once answered, or once the auction house closes", function()
        Gear({ { 100, 1 }, { 110, 1 } })
        Buy(200, 2)
        Bought()
        assert.is_true(timers[1][3])
        confirm.scripts.OnClick()
        fire("AUCTION_HOUSE_CLOSED")
        assert.is_true(timers[2][3])
      end)
    end)

    describe("a bid the game blocks", function()
      -- the game refuses PlaceBid while it runs, as BugGrabber caught on WoW Forever
      before_each(function()
        _G.C_AuctionHouse.PlaceBid = function(id, amount)
          bids[#bids + 1] = { id, amount }
          fire("ADDON_ACTION_BLOCKED", addon.ADDON, "UNKNOWN()")
        end
      end)

      it("ends its purchase and opens the game's window searched for the item", function()
        Gear({ { 100, 1 }, { 110, 1 } })
        Buy(200, 2)
        confirm.scripts.OnClick()
        assert.is_false(ns.HasPendingPurchase())
        assert.is_true(confirm.enabled)
        assert.is_true(timers[1][3])   -- no timeout to follow
        assert.same({ shown = true, searched = ns.Name(7) }, handedOver)
        assert.matches("^The game blocked MarketWall's bid on .* press Buyout there, then the MarketWall button to come back%.$", Last())
        fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)   -- never sent: nothing to record
        assert.is_nil(ns.R().pos[7])
      end)

      it("sends the next gear Buy straight to the game's window, with no bid", function()
        Gear({ { 100, 1 } })
        Buy(200, 1)
        confirm.scripts.OnClick()
        handedOver = nil
        local line = Last()
        Gear({ { 110, 1 } })
        Buy(200, 1)
        assert.equal(1, #bids)
        assert.is_false(ns.HasPendingPurchase())
        assert.same({ shown = true, searched = ns.Name(7) }, handedOver)
        assert.equal(line, Last())
      end)

      it("says to open the Buy tab and search when the game's window was left on another tab", function()
        _G.AuctionHouseFrame.SearchBar.shown = false
        Gear({ { 100, 1 } })
        Buy(200, 1)
        confirm.scripts.OnClick()
        assert.same({ shown = true }, handedOver)
        assert.matches("on another tab: click its Buy tab, search for .*, pick the listing and press Buyout there", Last())
      end)

      it("ignores another addon's block", function()
        _G.C_AuctionHouse.PlaceBid = function(id, amount) bids[#bids + 1] = { id, amount } end
        Gear({ { 100, 1 } })
        Buy(200, 1)
        confirm.scripts.OnClick()
        fire("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "UNKNOWN()")
        assert.is_true(ns.HasPendingPurchase())
        assert.is_nil(handedOver)
      end)

      it("leaves a commodity purchase as it was", function()
        local started, confirmed = {}, {}
        _G.C_AuctionHouse.StartCommoditiesPurchase = function(id, qty) started[#started + 1] = { id, qty } end
        _G.C_AuctionHouse.ConfirmCommoditiesPurchase = function(id, qty) confirmed[#confirmed + 1] = { id, qty } end
        ns.ladders[8] = { ladder = Ladder({ { 40, 10 } }), total = 10, t = os.time(), kind = "commodity" }
        Gear({ { 100, 1 } })
        Buy(200, 1)
        confirm.scripts.OnClick()   -- blocked: handed over
        V.Buy(8, 40, 5)
        fire("ADDON_ACTION_BLOCKED", addon.ADDON, "UNKNOWN()")
        fire("COMMODITY_PRICE_UPDATED", 40, 200)
        confirm.scripts.OnClick()
        fire("COMMODITY_PURCHASE_SUCCEEDED")
        assert.same({ { 8, 5 } }, started)
        assert.same({ { 8, 5 } }, confirmed)
        assert.same({ qty = 5, cost = 200 }, ns.R().pos[8])
      end)
    end)

    it("prints nothing and rescans nothing when cancelled before a bid", function()
      Gear({ { 100, 1 } })
      Buy(200, 3)
      local before = #printed
      ns.CancelPurchase()
      assert.same({ before, 0 }, { #printed, rescans })
    end)

    it("keeps bidding on its own listings when a rescan replaces them mid-way", function()
      Gear({ { 100, 1 }, { 110, 1 } })
      Buy(200, 2)
      Bought()
      Gear({ { 100, 1 }, { 110, 1 } })   -- a rescan that still lists the auction just bought
      Bought()
      assert.same({ { 1, 100 }, { 2, 110 } }, bids)
    end)
  end)

  describe("the verdict on the cheapest listing", function()
    local month = { median = 10000, low = 8000, high = 13000 }

    local function Says(cheapest, m, days)
      local verdict = V.Verdict(cheapest, m, days)
      return verdict.kind, verdict.word .. " · " .. verdict.detail
    end

    it("calls more than 10% under the 30 d median a good price, near the bottom of its range", function()
      assert.same({ "good", "Good price · 18% under its 30 d median, near the bottom of its 30 d range" }, { Says(8200, month, 14) })
    end)

    it("calls within 10% of the median normal, exactly 10% either way included", function()
      assert.same({ "normal", "Normal price · 2% under its 30 d median" }, { Says(9800, month, 14) })
      assert.same({ "normal", "Normal price · 10% under its 30 d median, near the bottom of its 30 d range" }, { Says(9000, month, 14) })
      assert.equal("normal", (Says(11000, month, 14)))
    end)

    it("judges the exact share, so just over 10% is good or high though it shows as 10%", function()
      assert.same({ "good", "Good price · 10% under its 30 d median, near the bottom of its 30 d range" }, { Says(8990, month, 14) })
      assert.equal("high", (Says(11010, month, 14)))
    end)

    it("judges nothing while nothing is listed", function()
      assert.same({ "unlisted", "Nothing listed · no price to judge right now" }, { Says(nil, month, 14) })
    end)

    it("calls more than 10% over the median high, near the top of its range", function()
      assert.same({ "high", "High · 24% over its 30 d median, near the top of its 30 d range" }, { Says(12400, month, 14) })
    end)

    it("says when there is too little history, by the low-data flag's threshold", function()
      local reliable = ns.ReliableDays()
      assert.same({ "history", "Not enough history · only 2 days recorded" }, { Says(8200, month, 2) })
      assert.same({ "history", "Not enough history · only 1 day recorded" }, { Says(8200, month, 1) })
      assert.same({ "history", "Not enough history · only 0 days recorded" }, { Says(8200, nil, 0) })
      assert.equal("good", (Says(8200, month, reliable)))
      assert.equal("history", (Says(8200, month, reliable - 1)))
    end)
  end)

  describe("the picked result's cards", function()
    it("show the same 30 d median and range as the chart's stats line", function()
      local today = ns.Today()
      local days = {}
      for i, wall in ipairs({ 100000, 90000, 120000, 110000, 105000, 95000 }) do days[today - i] = { wall } end
      ns.StoreDays(7, days)
      ns.ladders[7] = { ladder = Ladder({ { 98000, 3 } }), total = 3, t = os.time(), kind = "commodity" }
      _G.C_Timer = { After = function() end }
      local page = V.Build(CreateFrame("Frame"))
      for _, value in pairs(page.cards) do value.SetText = function(self, text) self.text = text end end
      page.view.SetItem = function() end   -- the chart needs real frames to draw
      ns.RefreshUI = function() page:Refresh() end
      page.results.onClick({ id = 7 })

      local stats = {}
      for _, stat in ipairs(ns.PriceView.Stats(ns.PriceView.Facts(7, time(), nil, true), ns.PriceView.MONTH_STATS)) do
        stats[stat.label] = stat.value
      end
      assert.equal("10g 25s", addon.Plain(stats.Median))
      assert.equal(stats.Median, page.cards.median.text:sub(1, #stats.Median))
      assert.equal(stats.Range, page.cards.range.text)
      assert.equal("9g – 12g", addon.Plain(page.cards.range.text))

      -- live listings that come back empty leave nothing to quote, not the search's old price
      ns.ladders[7] = { ladder = {}, total = 0, t = os.time(), kind = "commodity" }
      page:Refresh()
      assert.equal("—", addon.Plain(page.cards.cheapest.text))
      assert.equal("10g 25s", addon.Plain(page.cards.median.text))
    end)
  end)

  describe("Add to Shopping", function()
    it("keeps what you have plus N, restocked", function()
      _G.C_Item = { GetItemCount = function() return 6 end }
      V.AddToShopping(1, 100)
      local rule = ns.R().shopping[1]
      assert.same({ 106, true }, { rule.keep, rule.restock })
      assert.equal(1, #printed)
    end)

    it("leaves a Keep All rule, or any other rule, as it is", function()
      ns.Shopping.SetRule(1, ns.Shopping.ALL, false)
      ns.Shopping.SetRule(2, 5, false)
      V.AddToShopping(1, 100)
      V.AddToShopping(2, 100)
      assert.same({ "all", false }, { ns.R().shopping[1].keep, ns.R().shopping[1].restock })
      assert.same({ 5, false }, { ns.R().shopping[2].keep, ns.R().shopping[2].restock })
      assert.equal(2, #printed)
    end)
  end)

  describe("searching", function()
    local page, sent, results, empty, ready

    before_each(function()
      page = V.Build(CreateFrame("Frame"))
      page.box.GetText = function() return " runecloth " end
      page.results.SetData = function(_, entries, emptyText) results, empty = entries, emptyText end
      sent, ready = {}, true
      _G.Enum = { AuctionHouseFilter = { PoorQuality = 6, CommonQuality = 7 } }
      _G.C_Timer = { After = function() end }
      _G.C_AuctionHouse = {
        IsThrottledMessageSystemReady = function() return ready end,
        SendBrowseQuery = function(query) sent[#sent + 1] = query end,
        GetBrowseResults = function() return { Result(14256, 0, 3800, 1240), Result(9910, 1199, 19000, 2) } end,
        MakeItemKey = function(id, _, suffix) return { itemID = id, itemSuffix = suffix } end,
        GetItemKeyInfo = function() end,
      }
      ns.RefreshUI = function() page:Refresh() end
    end)

    local function PressEnter() page.box.scripts.OnEnterPressed(page.box) end

    it("sends the game's browse query and lists what it answers", function()
      ns.ahOpen = true
      PressEnter()
      assert.equal(1, #sent)
      assert.same({ "runecloth", { 6, 7 } }, { sent[1].searchString, sent[1].filters })
      assert.equal("Searching...", empty)
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
      page:Refresh()
      assert.same({ 14256, "9910:1199" }, { results[1].id, results[2].id })
      assert.same({ "runecloth" }, ns.R().buySearches)
    end)

    it("sends nothing while the auction house is closed or throttling", function()
      PressEnter()
      ns.ahOpen = true
      ready = false
      PressEnter()
      assert.same({}, sent)
      assert.equal(2, #printed)
    end)

    it("keeps its results when another query's results update and grow", function()
      ns.ahOpen = true
      PressEnter()
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")   -- the game's Browse tab searched
      fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { Result(2592, 0, 10, 5) })
      page:Refresh()
      assert.same({ 14256, "9910:1199" }, { results[1].id, results[2].id, results[3] and results[3].id })
    end)

    it("buys nothing while Max each reads zero", function()
      ns.ahOpen = true
      local enabled
      page.buy.SetEnabled = function(_, on) enabled = on end
      ns.ladders[7] = { ladder = Ladder({ { 300, 2 } }), total = 2, t = os.time(), kind = "commodity" }
      page.results.onClick({ id = 7 })
      assert.is_true(enabled)
      page.max.GetText = function() return "0" end
      page.max.scripts.OnTextChanged(page.max, true)
      assert.is_false(enabled)
    end)

    it("drops a search still waiting when the auction house closes", function()
      local header
      page.header.SetText = function(_, text) header = text end
      ns.ahOpen = true
      PressEnter()
      fire("AUCTION_HOUSE_CLOSED")
      page:Refresh()
      assert.equal("SEARCH ANY ITEM LISTED, BY NAME.", addon.Plain(header))
    end)

    it("says when nothing matches", function()
      ns.ahOpen = true
      _G.C_AuctionHouse.GetBrowseResults = function() return {} end
      PressEnter()
      fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
      page:Refresh()
      assert.same({}, results)
      assert.equal("Nothing listed matches \"runecloth\".", empty)
    end)

    describe("a random suffix's full name", function()
      local WAND = 15282
      local names = { [14315] = "Lunar Wand of Healing", [14310] = "Lunar Wand of Spirit" }
      local browsed

      before_each(function()
        ns.ahOpen = true
        page.box.GetText = function() return "Lunar Wand of Healing" end
        browsed = {}
        _G.C_AuctionHouse.SendBrowseQuery = function(query) sent[#sent + 1] = query.searchString end
        _G.C_AuctionHouse.GetBrowseResults = function() return browsed[#sent] end
        _G.C_AuctionHouse.GetItemKeyInfo = function(itemKey) return { itemName = names[itemKey.itemSuffix] } end
      end)

      local function Answer(answer)
        browsed[#sent] = answer
        fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
      end

      it("sends one search for the base name, and lists only the full name's suffix", function()
        PressEnter()
        assert.same({ "Lunar Wand" }, sent)
        Answer({ Result(WAND, 14310, 700, 1), Result(WAND, 14315, 730, 2), Result(WAND, 14315, 735, 1) })
        page:Refresh()
        assert.same({ "Lunar Wand" }, sent)
        assert.same({ "15282:14315" }, { results[1].id, results[2] and results[2].id })
        assert.equal("Lunar Wand of Healing", addon.Plain(results[1].cells[1]))
      end)

      it("filters nothing for a name without \"of\"", function()
        assert.is_nil(V.BaseText("lunar wand"))
        assert.equal("Hide", V.BaseText("Hide of the Wild"))
        assert.equal("lunar wand", V.BaseText("lunar wand of healing"))
      end)
    end)

    describe("by category", function()
      local header, treeShown

      local function Click(frame) frame.scripts.OnClick(frame) end
      local function TreeRow(name)
        for _, row in ipairs(page.tree.rows) do
          if row.entry and row.entry.name == name then return row end
        end
      end

      before_each(function()
        _G.AuctionCategories = Categories()
        ns.ahOpen = true
        page.box.GetText = function() return "" end
        page.header.SetText = function(_, text) header = text end
        page.tree.SetShown = function(_, shown) treeShown = shown end
        page:Refresh()
      end)

      it("lists a picked category's items without a name", function()
        Click(TreeRow("Trade Goods"))
        assert.same({ "", { CLOTH, HERB } }, { sent[1].searchString, sent[1].itemClassFilters })
        fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        page:Refresh()
        assert.equal("TRADE GOODS · 2 ITEMS · LIVE", addon.Plain(header))
        assert.same({}, ns.R().buySearches)   -- no name to remember
      end)

      it("searches a typed name inside the picked subcategory", function()
        Click(TreeRow("Trade Goods"))
        Click(TreeRow("Cloth"))
        page.box.GetText = function() return "runecloth" end
        PressEnter()
        assert.same({ "runecloth", { CLOTH } }, { sent[3].searchString, sent[3].itemClassFilters })
        assert.equal("\"RUNECLOTH\" IN TRADE GOODS › CLOTH · SEARCHING...", addon.Plain(header))
      end)

      it("goes back to how it opened when the picked category is picked again without a name", function()
        Click(TreeRow("Weapons"))
        Click(TreeRow("Weapons"))
        assert.equal(1, #sent)
        assert.equal("PICK A CATEGORY, OR SEARCH BY NAME.", addon.Plain(header))
      end)

      describe("with a result picked", function()
        before_each(function()
          Click(TreeRow("Trade Goods"))
          fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
          page:Refresh()
          assert.is_true(treeShown)
          ns.ladders[14256] = { ladder = Ladder({ { 3800, 1240 } }), total = 1240, t = os.time(), kind = "commodity" }   -- fresh: no scan
          page.results.onClick({ id = 14256 })
        end)

        it("folds the tree away and moves the Wall out of the results", function()
          assert.is_false(treeShown)
          assert.equal(3, #results[1].cells)   -- Item, Cheapest, Listed
        end)

        it("brings the tree back with Categories", function()
          Click(page.categories)
          assert.is_true(treeShown)
          assert.equal(4, #results[1].cells)
        end)

        it("brings the tree back with a category pick", function()
          Click(TreeRow("Weapons"))
          assert.is_true(treeShown)
        end)

        it("brings the tree back with a new search", function()
          page.box.GetText = function() return "runecloth" end
          PressEnter()
          assert.is_true(treeShown)
        end)
      end)

      it("hides the tree and still searches by name without the game's category list", function()
        _G.AuctionCategories = nil
        page:Refresh()
        assert.is_false(treeShown)
        page.box.GetText = function() return "runecloth" end
        PressEnter()
        assert.same({ "runecloth", nil }, { sent[1].searchString, sent[1].itemClassFilters })
      end)
    end)
  end)

  describe("the category tree", function()
    local categories

    local function Names(state)
      local names = {}
      for _, row in ipairs(V.TreeRows(categories, state)) do
        names[#names + 1] = (row.depth == 1 and "  " or "") .. row.name .. (row.selected and " *" or "")
      end
      return names
    end

    before_each(function() categories = Categories() end)

    it("shows only the top-level categories at first", function()
      assert.same({ "Weapons", "Trade Goods" }, Names({}))
      assert.is_nil(V.Picked(categories, {}))
      local rows = V.TreeRows(categories, {})
      assert.same({ false, true }, { rows[1].expands, rows[2].expands })   -- only Trade Goods gets an arrow
    end)

    it("leaves out the WoW Token category, which the game never browses", function()
      categories[3] = { name = "WoW Token", filters = {}, flags = { WOW_TOKEN_FLAG = true } }
      assert.same({ "Weapons", "Trade Goods" }, Names({}))
    end)

    it("opens a picked top-level category onto its subcategories, one at a time", function()
      local state = {}
      V.Pick(state, 2)
      assert.same({ "Weapons", "Trade Goods *", "  Cloth", "  Herb" }, Names(state))
      V.Pick(state, 1)
      assert.same({ "Weapons *", "Trade Goods" }, Names(state))
    end)

    it("picks a subcategory, and steps back to its parent, then to none, on a second click", function()
      local state = {}
      V.Pick(state, 2)
      V.Pick(state, 2, 1)
      assert.same({ "Weapons", "Trade Goods", "  Cloth *", "  Herb" }, Names(state))
      assert.same({ categories[2].subCategories[1], "Trade Goods › Cloth" }, { V.Picked(categories, state) })
      V.Pick(state, 2, 1)
      assert.same({ categories[2], "Trade Goods" }, { V.Picked(categories, state) })
      V.Pick(state, 2)
      assert.same({ "Weapons", "Trade Goods" }, Names(state))
      assert.is_nil(V.Picked(categories, state))
    end)
  end)

  describe("the browse query for a category", function()
    before_each(function() _G.Enum = { AuctionHouseFilter = { PoorQuality = 6, CommonQuality = 7 } } end)

    it("sends a subcategory's own class filters, with an empty name", function()
      local cloth = Categories()[2].subCategories[1]
      local query = V.Query("", cloth)
      assert.same({ "", { 6, 7 }, { CLOTH } }, { query.searchString, query.filters, query.itemClassFilters })
    end)

    it("sends a top-level category's filters, which hold its subcategories'", function()
      assert.same({ CLOTH, HERB }, V.Query("cloth", Categories()[2]).itemClassFilters)
    end)

    it("adds a category's implicit filter to the quality filters", function()
      assert.same({ 6, 7, 99 }, V.Query("", { name = "Miscellaneous", filters = {}, implicitFilter = 99 }).filters)
    end)

    it("sends a name alone without class filters, and nothing with neither", function()
      local query = V.Query("runecloth")
      assert.same({ "runecloth", { 6, 7 } }, { query.searchString, query.filters })
      assert.is_nil(query.itemClassFilters)
      assert.is_nil(V.Query(""))
    end)
  end)
end)
