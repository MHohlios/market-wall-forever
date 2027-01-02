local addon = require("spec.helpers.addon")

local function Held(map, kind, age)
  local ladder = {}
  for _, level in ipairs(map) do ladder[#ladder + 1] = { p = level[1], q = level[2] } end
  return { ladder = ladder, total = 0, t = os.time() - (age or 0), kind = kind or "commodity" }
end

describe("a shopping list item's plan", function()
  local ns = {}
  assert(loadfile("Wall.lua"))("MarketWall", ns)
  assert(loadfile("Shopping.lua"))("MarketWall", ns)
  local S = ns.Shopping

  it("buys nothing for a stocked item, even with units under max", function()
    local plan = S.Plan(10, 12, 125, Held({ { 102, 40 } }))
    assert.same({ 0, "stocked", 0, 102 }, { plan.toBuy, plan.status, plan.cost, plan.cheapest })
  end)

  it("costs the shortfall at the cheapest levels, counting units listed at exactly max", function()
    local plan = S.Plan(20, 6, 15, Held({ { 12, 10 }, { 15, 10 }, { 16, 50 } }))
    assert.same({ 14, 14, 10 * 12 + 4 * 15 }, { plan.toBuy, plan.units, plan.cost })
  end)

  it("buys only the units under max when too few are listed under it", function()
    local plan = S.Plan(20, 4, 40, Held({ { 38, 9 }, { 41, 50 } }))
    assert.same({ 16, 9, 9 * 38, "buyable" }, { plan.toBuy, plan.units, plan.cost, plan.status })
  end)

  it("marks an item a search found nothing for as not on the auction house, with or without a max", function()
    assert.equal("notlisted", S.Plan(10, 3, nil, Held({}, "none")).status)
    assert.equal("notlisted", S.Plan(10, 3, 500, Held({}, "none")).status)
  end)

  it("skips a short item with no max", function()
    local plan = S.Plan(5, 0, nil, Held({ { 10, 5 } }))
    assert.same({ "setmax", 0, false }, { plan.status, plan.cost, S.Buyable(plan) })
  end)

  it("starts max 25% over the wall, rounded up, unless one is set", function()
    assert.equal(1251, S.MaxEach({}, 1000.5))
    assert.equal(900, S.MaxEach({ max = 900 }, 1000))
    assert.is_nil(S.MaxEach({}, nil))
  end)

  it("totals only the items with something to buy within max", function()
    local plans = { S.Plan(20, 6, 15, Held({ { 12, 14 } })), S.Plan(5, 5, 15, Held({ { 1, 9 } })),
      S.Plan(5, 0, 15, Held({ { 20, 9 } })), S.Plan(5, 0, 15, Held({}, "none")) }
    assert.same({ 1, 14 * 12 }, { S.Total(plans) })
  end)
end)

describe("the Shopping tab", function()
  local ns, fire, started, have

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    ns.ahOpen = true
    started, have = {}, {}
    _G.GetMoney = function() return 10 ^ 9 end
    _G.GetTime = function() return 0 end
    _G.C_Timer = { After = function() end, NewTimer = function() return { Cancel = function() end } end }
    _G.C_Item = { GetItemCount = function(id) return have[id] or 0 end }
    _G.C_AuctionHouse = {
      MakeItemKey = function(id) return { itemID = id } end,
      StartCommoditiesPurchase = function(id, qty) started[#started + 1] = { id, qty } end,
      ConfirmCommoditiesPurchase = function() end,
    }
  end)
  after_each(function()
    _G.GetMoney, _G.GetTime, _G.C_Timer, _G.C_Item, _G.C_AuctionHouse = nil, nil, nil, nil, nil
  end)

  local function Restock(key, keep, max, added)
    ns.R().shopping[key] = { keep = keep, restock = true, max = max, added = added }
  end

  local function Status(key)
    for _, plan in ipairs(ns.Shopping.Plans()) do
      if plan.key == key then return addon.Plain(ns.ShoppingView.StatusText(plan)) end
    end
  end

  it("labels each item as the mockup does", function()
    Restock(1, 20, 15, 1)
    ns.ladders[1] = Held({ { 12, 40 } })
    Restock(2, 10, nil, 2)
    ns.ladders[2] = Held({}, "none")
    Restock(3, 10, 125, 3)
    have[3] = 10
    Restock(4, 20, 40, 4)
    ns.ladders[4] = Held({ { 38, 9 }, { 41, 50 } })
    Restock(5, 2, 45, 5)
    ns.ladders[5] = Held({ { 42, 5 } })
    Restock(6, 3, nil, 6)
    assert.same({ "Next", "Not on the AH", "Stocked", "Only 9 under max", "", "Set a max" },
      { Status(1), Status(2), Status(3), Status(4), Status(5), Status(6) })
  end)

  it("shows how many are short, the total within max and the next purchase over the list", function()
    local page = ns.ShoppingView.Build(CreateFrame("Frame"))
    local function Keep(region) function region:SetText(text) self.text = text end end
    Keep(page.buy)
    Keep(page.sub)
    Restock(1, 20, 15, 1)
    have[1] = 6
    ns.ladders[1] = Held({ { 12, 40 } })
    Restock(2, 4, 100, 2)
    ns.ladders[2] = Held({ { 90, 1 } })
    page:Refresh()
    assert.equal("Buy next: 14 × item:1", page.buy.text)
    assert.matches("^2 short · 2s 58c to restock · prices live", addon.Plain(page.sub.text))
  end)

  it("buys only the shortfall, and only units at or under max", function()
    Restock(1, 20, 15, 1)
    have[1] = 6
    ns.ladders[1] = Held({ { 12, 10 }, { 15, 10 }, { 16, 50 } })
    ns.Shopping.BuyNext()
    assert.same({ { 1, 14 } }, started)
    -- the game's quote over what those units cost cancels; nothing is bought
    fire("COMMODITY_PRICE_UPDATED", 13, 10 * 12 + 4 * 15 + 1)
    assert.is_false(ns.HasPendingPurchase())
  end)

  it("cancels when the game quotes a unit price over max, even within the total", function()
    Restock(1, 2, 10, 1)
    ns.ladders[1] = Held({ { 10, 2 } })
    ns.Shopping.BuyNext()
    fire("COMMODITY_PRICE_UPDATED", 11, 20)
    assert.is_false(ns.HasPendingPurchase())
  end)

  it("says which items are short but not scanned, and when prices come from the full scan", function()
    local page = ns.ShoppingView.Build(CreateFrame("Frame"))
    local function Keep(region) function region:SetText(text) self.text = text end end
    Keep(page.buy)
    Keep(page.sub)
    Restock(1, 5, 100, 1)
    page:Refresh()
    assert.equal("Buy next: 5 × item:1", page.buy.text)
    assert.equal("1 short · 1 item not scanned yet · prices not scanned yet", addon.Plain(page.sub.text))
    ns.ladders[1] = Held({ { 90, 9 } }, "scan")
    page:Refresh()
    assert.matches("prices partly from the full scan", addon.Plain(page.sub.text))
  end)

  -- A page whose first row's edit boxes keep focus and text as the game's do
  local function EditPage()
    local create = _G.CreateFrame
    _G.CreateFrame = function(...)
      local frame = create(...)
      frame.HookScript = frame.SetScript
      return frame
    end
    local page = ns.ShoppingView.Build(CreateFrame("Frame"))
    _G.CreateFrame = create
    for _, box in ipairs({ page.list.rows[1].keep, page.list.rows[1].max }) do
      function box:HasFocus() return self.focus end
      function box:SetText(text) self.text = text end
      function box:GetText() return self.text end
      box.focus, box.cancelled = false, false   -- the stub frame answers any unset field with a function
    end
    return page, page.list.rows[1]
  end

  local function Leave(box)
    box.focus = false
    box.scripts.OnEditFocusLost(box)
  end

  it("saves a Keep typed before the list scrolls to the item it was typed for", function()
    local page, row = EditPage()
    for i = 1, 14 do Restock(i, 1, 100, i) end
    page:Refresh()
    row.keep.focus, row.keep.text = true, "77"
    page.list.offset = 3   -- as the mouse wheel scrolls it
    page.list:Refresh()
    Leave(row.keep)
    assert.same({ 77, 1 }, { ns.R().shopping[1].keep, ns.R().shopping[4].keep })
  end)

  it("turns Restock off when Keep is typed as All", function()
    local page, row = EditPage()
    Restock(1, 5, 100, 1)
    page:Refresh()
    row.keep.focus, row.keep.text = true, "all"
    Leave(row.keep)
    assert.same({ "all", false }, { ns.R().shopping[1].keep, ns.R().shopping[1].restock })
    ns.Shopping.SetRestock(1, true)
    assert.is_false(ns.R().shopping[1].restock)
  end)

  it("keeps a default Max each following the wall when its box is only clicked into", function()
    local page, row = EditPage()
    Restock(1, 5, nil, 1)
    ns.StoreDays(1, { [ns.Today()] = { 1000 } })
    page:Refresh()
    row.max.focus = true
    Leave(row.max)
    assert.is_nil(ns.R().shopping[1].max)
    row.max.focus, row.max.text = true, "9s"
    Leave(row.max)
    assert.equal(900, ns.R().shopping[1].max)
  end)

  it("ignores an edit to an item removed while it was typed", function()
    Restock(1, 5, 100, 1)
    ns.Shopping.Remove(1)
    ns.Shopping.SetKeep(1, 9)
    ns.Shopping.SetRestock(1, false)
    ns.Shopping.SetMax(1, 50)
    assert.is_nil(ns.R().shopping[1])
  end)

  it("buys the few units under max when not enough are listed under it", function()
    Restock(1, 20, 40, 1)
    have[1] = 4
    ns.ladders[1] = Held({ { 38, 9 }, { 41, 50 } })
    ns.Shopping.BuyNext()
    assert.same({ { 1, 9 } }, started)
  end)

  it("moves to the next item once a purchase succeeds, though the units wait in the mailbox", function()
    Restock(1, 20, 15, 1)
    ns.ladders[1] = Held({ { 12, 40 } })
    Restock(2, 5, 30, 2)
    ns.ladders[2] = Held({ { 25, 40 } })
    ns.Shopping.BuyNext()
    fire("COMMODITY_PRICE_UPDATED", 12, 20 * 12)
    fire("COMMODITY_PURCHASE_SUCCEEDED")
    ns.Shopping.BuyNext()
    assert.same({ { 1, 20 }, { 2, 5 } }, started)
  end)

  it("counts bought units until they arrive, across auction house visits", function()
    Restock(1, 20, 15, 1)
    have[1] = 6
    ns.ladders[1] = Held({ { 12, 40 } })
    Restock(2, 5, 30, 2)
    ns.ladders[2] = Held({ { 25, 40 } })
    ns.Shopping.BuyNext()
    fire("COMMODITY_PRICE_UPDATED", 12, 14 * 12)
    fire("COMMODITY_PURCHASE_SUCCEEDED")
    fire("AUCTION_HOUSE_CLOSED")
    ns.ahOpen = true   -- open again before collecting the mail
    ns.Shopping.BuyNext()
    assert.same({ { 1, 14 }, { 2, 5 } }, started)
    have[1] = 20   -- the mail is collected
    assert.equal(0, ns.Shopping.Plans()[1].toBuy)
    have[1] = 12   -- and some used since
    assert.equal(8, ns.Shopping.Plans()[1].toBuy)
  end)

  it("counts units used after the mail arrives while the tab was closed", function()
    ns.ShoppingView.Build(CreateFrame("Frame"))
    Restock(1, 20, 15, 1)
    have[1] = 6
    ns.ladders[1] = Held({ { 12, 40 } })
    ns.Shopping.BuyNext()
    fire("COMMODITY_PRICE_UPDATED", 12, 14 * 12)
    fire("COMMODITY_PURCHASE_SUCCEEDED")
    fire("AUCTION_HOUSE_CLOSED")
    have[1] = 20   -- the mail is collected
    fire("BAG_UPDATE_DELAYED")
    have[1] = 19   -- one used
    fire("BAG_UPDATE_DELAYED")
    assert.equal(1, ns.Shopping.Plans()[1].toBuy)
  end)

  it("never bids twice on the gear auction just bought before the rescan", function()
    local frames
    ns, fire, frames = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    ns.ahOpen = true
    local bids = {}
    _G.C_AuctionHouse.PlaceBid = function(id) bids[#bids + 1] = id end
    Restock(7, 2, 150, 1)
    ns.ladders[7] = Held({ { 140, 1 }, { 150, 1 } }, "item")
    ns.ladders[7].auctions = { { id = 70, price = 140, qty = 1 }, { id = 71, price = 150, qty = 1 } }
    local before = #frames
    ns.Shopping.BuyNext()
    local confirm   -- the dialog's first button
    for i = before + 1, #frames do
      if frames[i].scripts.OnClick then confirm = frames[i] break end
    end
    confirm.scripts.OnClick()
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 70)
    ns.Shopping.BuyNext()
    confirm.scripts.OnClick()
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 71)
    assert.same({ 70, 71 }, bids)
  end)

  it("skips items not on the auction house and items without a max", function()
    Restock(1, 10, 500, 1)
    ns.ladders[1] = Held({}, "none")
    Restock(2, 10, nil, 2)
    ns.ladders[2] = Held({ { 5, 40 } })
    Restock(3, 2, 50, 3)
    ns.ladders[3] = Held({ { 45, 9 } })
    ns.Shopping.BuyNext()
    assert.same({ { 3, 2 } }, started)
  end)

  it("buys one auction of gear at or under max, and none over it", function()
    Restock(7, 2, 150, 1)
    ns.ladders[7] = Held({ { 150, 3 } }, "item")
    ns.ladders[7].auctions = { { id = 70, price = 150, qty = 3 } }
    ns.Shopping.BuyNext()
    assert.is_true(ns.HasPendingPurchase())
    ns.CancelPurchase()
    ns.Shopping.SetMax(7, 149)
    ns.Shopping.BuyNext()
    assert.is_false(ns.HasPendingPurchase())
  end)

  it("searches stale listings again instead of buying from them", function()
    Restock(1, 20, 15, 1)
    ns.ladders[1] = Held({ { 12, 40 } }, "commodity", 121)
    ns.Shopping.BuyNext()
    assert.same({}, started)
    assert.is_true(ns.scanState.running)
  end)

  it("leaves Restock-off items out of Buy next, Scan list and the restock count and cost", function()
    local page = ns.ShoppingView.Build(CreateFrame("Frame"))
    local function Keep(region) function region:SetText(text) self.text = text end end
    Keep(page.buy)
    Keep(page.sub)
    ns.Shopping.SetRule(1, 10, false)   -- short, listed cheap, and added first
    ns.R().shopping[1].added = 1
    ns.ladders[1] = Held({ { 5, 40 } })
    ns.Shopping.SetRule(2, 3, false)    -- short and never searched
    ns.R().shopping[2].added = 2
    Restock(3, 4, 100, 3)
    ns.ladders[3] = Held({ { 90, 9 } })
    page:Refresh()
    assert.equal("Buy next: 4 × item:3", page.buy.text)
    assert.matches("^1 short · 3s 60c to restock · ", addon.Plain(page.sub.text))
    local scanned
    ns.StartWatchScan = function(keys) scanned = keys end
    ns.Shopping.ScanList()
    assert.same({ 3 }, scanned)
    ns.Shopping.BuyNext()
    assert.same({ { 3, 4 } }, started)
  end)

  it("lists Restock-off items under a divider, each with what Sell may take", function()
    local page = ns.ShoppingView.Build(CreateFrame("Frame"))
    ns.Shopping.SetRule(1, 10, false)
    ns.R().shopping[1].added = 1
    have[1] = 14
    ns.Shopping.SetRule(2, ns.Shopping.ALL, true)   -- Keep All is never restocked
    ns.R().shopping[2].added = 2
    Restock(3, 2, 45, 3)
    page:Refresh()
    local rows = {}
    for i, entry in ipairs(page.list.data) do
      rows[i] = entry.divider and "divider" or (entry.id .. " " .. addon.Plain(entry.cells[9]))
    end
    assert.same({ "3 Next", "divider", "1 4 extra to sell", "2 Never sold" }, rows)
  end)
end)

describe("keep rules", function()
  local ns, bags, bank

  before_each(function()
    local fire
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    bags, bank = {}, {}
    _G.C_Item = {
      GetItemCount = function(id, withBank) return (bags[id] or 0) + (withBank and bank[id] or 0) end,
    }
  end)
  after_each(function() _G.C_Item = nil end)

  it("turns a list saved with Want into Keep rules with Restock on, keeping the rest", function()
    MarketWallDB.realms[ns.RealmKey()] = { shopping = {
      [1] = { want = 20, max = 15, added = 7 },
      ["2:5"] = { want = 0, added = 8 },
    } }
    assert.same({
      [1] = { keep = 20, restock = true, max = 15, added = 7 },
      ["2:5"] = { keep = 0, restock = true, added = 8 },
    }, ns.R().shopping)
  end)

  it("sells only the bag units over Keep, with the bank counting toward Keep", function()
    bags[1], bank[1] = 8, 6
    assert.equal(8, ns.Shopping.Sellable(1))   -- no rule
    ns.Shopping.SetRule(1, 10, false)
    assert.equal(4, ns.Shopping.Sellable(1))
    ns.Shopping.SetRule(1, 2, true)            -- the bank alone covers Keep
    assert.equal(8, ns.Shopping.Sellable(1))
    ns.Shopping.SetRule(1, 20, true)           -- Keep above Have
    assert.equal(0, ns.Shopping.Sellable(1))
    ns.Shopping.SetRule(1, ns.Shopping.ALL, false)
    assert.equal(0, ns.Shopping.Sellable(1))
    assert.equal(6, ns.Shopping.InBank(1))
  end)

  it("counts bought units waiting in the mail toward Keep", function()
    bags[1] = 5
    ns.Shopping.SetRule(1, 10, true)
    ns.Shopping.Bought(1, 10)
    assert.equal(5, ns.Shopping.Sellable(1))
  end)

  it("never offers kept units once extras sold before the mail arrived", function()
    bags[1] = 10
    ns.Shopping.SetRule(1, 10, true)
    ns.Shopping.Bought(1, 10)
    bags[1] = 0          -- the 10 extras sold while the purchase waits in the mail
    ns.Shopping.BagsChanged()
    bags[1] = 10         -- the mail is collected
    ns.Shopping.BagsChanged()
    assert.equal(0, ns.Shopping.Sellable(1))
  end)

  it("offers only the extras when Keep is lowered and some sold before the mail arrived", function()
    bags[1] = 5
    ns.Shopping.SetRule(1, 20, true)
    ns.Shopping.Bought(1, 15)
    ns.Shopping.SetRule(1, 10, true)
    assert.equal(5, ns.Shopping.Sellable(1))
    bags[1] = 0          -- those 5 sold
    ns.Shopping.BagsChanged()
    bags[1] = 15         -- the 15 bought arrive
    ns.Shopping.BagsChanged()
    assert.equal(5, ns.Shopping.Sellable(1))
  end)

  describe("adding missing reagents", function()
    local function Rule(key)
      local entry = ns.R().shopping[key]
      return entry and { entry.keep, entry.restock }
    end

    it("adds a reagent you're short with Keep at its need and Restock on", function()
      local added = ns.Shopping.AddMissing({ { id = 1, need = 15, short = 11 } })
      assert.same({ 15, true }, Rule(1))
      assert.same({ 1 }, { added[1].id })
    end)

    it("raises a lower Keep to the need and turns Restock on, never lowering a higher Keep", function()
      ns.Shopping.SetRule(1, 4, false)
      ns.Shopping.SetRule(2, 40, false)
      ns.Shopping.AddMissing({ { id = 1, need = 15, short = 11 }, { id = 2, need = 10, short = 3 } })
      assert.same({ 15, true }, Rule(1))
      assert.same({ 40, true }, Rule(2))
    end)

    it("leaves a Keep All rule and reagents you aren't short alone", function()
      ns.Shopping.SetRule(1, ns.Shopping.ALL, false)
      local added = ns.Shopping.AddMissing({ { id = 1, need = 15, short = 11 }, { id = 2, need = 10, short = 0 } })
      assert.same({ ns.Shopping.ALL, false }, Rule(1))
      assert.is_nil(Rule(2))
      assert.same({}, added)
    end)
  end)

  it("reads Keep as a whole number or All", function()
    assert.same({ 12, "all", "all" }, { ns.Shopping.ParseKeep(" 12.7 "), ns.Shopping.ParseKeep("All"), ns.Shopping.ParseKeep("ALL") })
    assert.is_nil(ns.Shopping.ParseKeep("-1"))
    assert.is_nil(ns.Shopping.ParseKeep("lots"))
  end)
end)
