local addon = require("spec.helpers.addon")

-- The Sell page's Lowest listings, the nine cheapest price levels with a count of the rest, and
-- the cards and title bar over them
describe("Sell page listings", function()
  local ITEM, ROWS = 7001, 9
  local ns, page, pick, shown, hint

  before_each(function()
    local fire
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    local Grid = ns.SellBags.Grid
    ns.SellBags.Grid = function(parent, width, onPick)
      pick = onPick
      return Grid(parent, width, onPick)
    end
    page = ns.BuildSellPage(CreateFrame("Frame"))
    page.auctions.SetData = function(_, rows) shown = rows end
    page.rowHint.SetText = function(_, text) hint = text end
    for _, box in ipairs({ page.price, page.quantity }) do
      box.GetText = function() return "" end
    end
    ns.RefreshUI = ns.RefreshSell
    _G.C_Container = {
      GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
      GetContainerItemInfo = function() return { itemID = ITEM, stackCount = 1 } end,
    }
    _G.ItemLocation = { CreateFromBagAndSlot = function() return {} end }
    _G.Enum = { ItemCommodityStatus = { Commodity = 1, Item = 2 } }
    _G.C_AuctionHouse = {
      IsSellItemValid = function() return true end,
      GetItemCommodityStatus = function() return 2 end,
      CalculateItemDeposit = function() return 50 end,
      GetAvailablePostCount = function() return 1 end,
    }
    _G.C_Item = { GetItemInfo = function() return "Vest", "link", 2, 18, 1, "", "", 1, "", 0, 1000, 4 end }
    MarketWallDB.cfg.mobDisenchant = "never"
  end)

  after_each(function()
    _G.C_Container, _G.ItemLocation, _G.Enum, _G.C_AuctionHouse, _G.C_Item = nil, nil, nil, nil, nil
  end)

  local function Listed(levels)
    local ladder, total = {}, 0
    for i = 1, levels do
      ladder[i] = { p = 1000 + i, q = 2 }
      total = total + 2
    end
    ns.ladders[ITEM] = { ladder = ladder, total = total, t = time(), kind = "live" }
    pick(ITEM)
  end

  local function Prices()
    local prices = {}
    for i, row in ipairs(shown) do prices[i] = row.price end
    return prices
  end

  it("shows the nine cheapest levels and counts the rest", function()
    Listed(15)
    assert.equal(ROWS, #shown)
    assert.equal(1001, shown[1].price)
    assert.equal(1009, shown[ROWS].price)
    assert.truthy(hint:find("+ 6 more price levels", 1, true))
  end)

  it("says one more level in the singular", function()
    Listed(ROWS + 1)
    assert.truthy(hint:find("+ 1 more price level ", 1, true))
  end)

  -- Price each as typed
  local function Priced(copper)
    page.price.GetText = function() return ns.MoneyText(copper) end
  end

  it("keeps your price in view as the last row when it sits past the cheapest levels", function()
    Priced(1012)
    Listed(15)
    assert.same({ 1001, 1002, 1003, 1004, 1005, 1006, 1007, 1008, 1012 }, Prices())
    assert.is_true(shown[ROWS].selected)
    assert.truthy(hint:find("+ 6 more price levels", 1, true))
  end)

  it("leaves the cheapest levels as they are when your price sits among them", function()
    Priced(1003)
    Listed(15)
    assert.equal(1009, shown[ROWS].price)
    assert.is_true(shown[3].selected)
  end)

  it("shows every level, with no count, when nine or fewer are listed", function()
    Listed(3)
    assert.equal(3, #shown)
    assert.equal("Click a row to price at it.", hint)
  end)

  it("reads Price each's coins, and nothing from a price half typed", function()
    page.price.GetText = function() return "10s 3c" end
    Listed(15)
    assert.is_true(shown[3].selected)
    page.price.GetText = function() return "1g 6" end
    ns.RefreshSell()
    for _, row in ipairs(shown) do assert.is_nil(row.selected) end
  end)

  it("titles the listings with the units listed", function()
    local title
    page.listingsTitle.SetTitle = function(_, text) title = text end
    Listed(4)
    assert.equal("Lowest listings · 8 units", title)
  end)

  describe("cards and title bar", function()
    local texts

    before_each(function()
      texts = {}
      for _, key in ipairs({ "net", "deposit", "versus", "info" }) do
        page[key].SetText = function(_, text) texts[key] = text end
      end
      page.bar.sub.SetText = function(_, text) texts.sub = text end
    end)

    it("show the existing pricing's answer, deposit, vendor comparison and status", function()
      Priced(1001)
      page.quantity.GetText = function() return "1" end
      Listed(4)
      local P, cut = ns.SellPricing, ns.Cfg("ahCut")
      local answer = P.Answer(P.Totals(1001, 1, 50, 1000, cut), 1, 1001, cut)
      assert.same({ answer.net, answer.deposit, answer.versus },
        { texts.net, texts.deposit, texts.versus })
      assert.equal(P.InfoLine(1001, P.StartingPrice(ITEM), P.Wall(ITEM)), texts.info)
    end)

    it("price a bare number in Price each as gold, as the old gold box did", function()
      page.price.GetText = function() return "12" end
      page.quantity.GetText = function() return "1" end
      Listed(4)
      local P, cut = ns.SellPricing, ns.Cfg("ahCut")
      assert.equal(P.Answer(P.Totals(120000, 1, 50, 1000, cut), 1, 120000, cut).net, texts.net)
    end)

    it("end a long name before Quantity, and drop the sub line it leaves no room for", function()
      page.slot.GetRight = function() return 100 end
      page.quantityLabel.GetLeft = function() return 400 end
      page.bar.title.GetStringWidth = function() return 500 end
      local subShown
      page.bar.sub.SetShown = function(_, on) subShown = on end
      Listed(1)
      assert.equal(400 - 100 - 8 - 14, page.bar.title.width)
      assert.is_false(subShown)
      page.bar.title.GetStringWidth = function() return 120 end
      ns.RefreshSell()
      assert.equal(120, page.bar.title.width)
      assert.is_true(subShown)
    end)

    it("fit the bag grid's scroll range to the bags as the warnings resize them", function()
      local fitted
      local Fit = page.grid.Fit
      page.grid.Fit = function(grid, height)
        fitted = height
        Fit(grid, height)
      end
      page.quantity.GetText = function() return "1" end
      Listed(4)
      local full = page.bags.height
      assert.equal(full, fitted)
      page.price.GetText = function() return "1c" end   -- a vendor pays more: a warning shows
      page.price.scripts.OnTextChanged(page.price, true)
      assert.is_true(page.bags.height < full)
      assert.equal(page.bags.height, fitted)
    end)

    it("show dashes and ask for a price without one", function()
      Listed(4)
      assert.equal("—", addon.Plain(texts.net))
      assert.equal("—", addon.Plain(texts.deposit))
      assert.truthy(addon.Plain(texts.info):find("Enter a price", 1, true))
    end)

    it("say how many you have and can sell, with the keep rule", function()
      Listed(1)
      assert.equal("you have 1", texts.sub)
      _G.C_Item.GetItemCount = function() return 1 end   -- the one in the bags, none in the bank
      ns.R().shopping[ITEM] = { keep = ns.Shopping.ALL }
      ns.RefreshSell()
      assert.equal("you have 1 · keep all · 0 to sell", texts.sub)
    end)
  end)
end)
