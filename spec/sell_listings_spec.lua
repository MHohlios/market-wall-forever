local addon = require("spec.helpers.addon")

-- The Sell page's Lowest listings: the five cheapest price levels, and a count of the rest
describe("Sell page listings", function()
  local ITEM = 7001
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
    for _, box in ipairs({ page.gold, page.silver, page.copper, page.quantity }) do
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

  it("shows the five cheapest levels and counts the rest", function()
    Listed(11)
    assert.equal(5, #shown)
    assert.equal(1001, shown[1].price)
    assert.equal(1005, shown[5].price)
    assert.truthy(hint:find("+ 6 more price levels", 1, true))
  end)

  it("says one more level in the singular", function()
    Listed(6)
    assert.truthy(hint:find("+ 1 more price level ", 1, true))
  end)

  -- Price each as typed: silver and copper
  local function Priced(copper)
    page.silver.GetText = function() return tostring(math.floor(copper / 100)) end
    page.copper.GetText = function() return tostring(copper % 100) end
  end

  it("keeps your price in view as the last row when it sits past the cheapest levels", function()
    Priced(1008)
    Listed(11)
    assert.equal(5, #shown)
    assert.same({ 1001, 1002, 1003, 1004, 1008 }, { shown[1].price, shown[2].price, shown[3].price, shown[4].price, shown[5].price })
    assert.is_true(shown[5].highlight)
    assert.truthy(hint:find("+ 6 more price levels", 1, true))
  end)

  it("leaves the cheapest five as they are when your price sits among them", function()
    Priced(1003)
    Listed(11)
    assert.equal(1005, shown[5].price)
    assert.is_true(shown[3].highlight)
  end)

  it("shows every level, with no count, when five or fewer are listed", function()
    Listed(3)
    assert.equal(3, #shown)
    assert.equal("Click a row to price at it.", hint)
  end)
end)
