local addon = require("spec.helpers.addon")

local CUT = 0.05

describe("VendorMarks", function()
  local ns, fire, O

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    O = ns.Outlet
  end)

  -- Whether an open merchant marks an item at these prices
  local function Marked(p)
    p.cut = CUT
    return ns.VendorMarks.Marked(true, O.Values(p), 1)
  end

  it("marks an item the vendor pays most for", function()
    assert.is_true(Marked({ vendor = 200, wall = 100, supplied = true }))
  end)

  it("marks a tie between the vendor and the auction house after the cut and deposit", function()
    assert.is_true(Marked({ vendor = 90, wall = 100, supplied = true, deposit = 5 }))
  end)

  it("leaves an item the auction house pays more for", function()
    assert.is_false(Marked({ vendor = 90, wall = 100, supplied = true, deposit = 4 }))
  end)

  it("leaves an item disenchanting pays more for, when it is counted", function()
    assert.is_false(Marked({ vendor = 200, wall = 100, supplied = true, disenchant = 500 }))
    assert.is_true(Marked({ vendor = 200, wall = 100, supplied = true, disenchant = nil }))
  end)

  it("leaves an item never priced", function()
    assert.is_false(Marked({ vendor = 200 }))
  end)

  it("leaves an item with no vendor price, even when the market nets nothing", function()
    assert.is_false(Marked({ vendor = nil, wall = 0, supplied = true }))
  end)

  it("marks nothing while no merchant is open", function()
    local values = O.Values({ vendor = 200, wall = 100, supplied = true, cut = CUT })
    assert.is_false(ns.VendorMarks.Marked(false, values, 1))
  end)

  it("leaves an item with no units beyond its keep rule", function()
    local values = O.Values({ vendor = 200, wall = 100, supplied = true, cut = CUT })
    assert.is_false(ns.VendorMarks.Marked(true, values, 0))
  end)

  it("marks only the bag items with units beyond their keep rule in Baganator's bags", function()
    local isMarked
    _G.Baganator = { API = { RequestItemButtonsRefresh = function() end,
      RegisterCornerWidget = function(_, _, onUpdate) isMarked = onUpdate end } }
    _G.C_Item = { GetItemCount = function(id, withBank) return id == 1 and (withBank and 9 or 4) or 3 end,
      GetItemInfo = function() return "Item", "link", 1, 1, 1, "", "", 20, "", 0, 200 end }
    finally(function() _G.Baganator, _G.C_Item = nil, nil end)
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    ns.R().days[1] = { [ns.Today()] = { 100 } }
    ns.R().days[2] = { [ns.Today()] = { 100 } }
    fire("MERCHANT_SHOW")
    ns.Shopping.SetRule(1, 9, false)   -- 4 in bags and 5 in the bank: all kept
    assert.is_false(isMarked(nil, { itemID = 1 }))
    assert.is_true(isMarked(nil, { itemID = 2 }))
  end)

  it("redraws Baganator's marks when prices or settings change at an open merchant", function()
    local refreshes = 0
    _G.Baganator = { API = { RegisterCornerWidget = function() end,
      RequestItemButtonsRefresh = function() refreshes = refreshes + 1 end } }
    finally(function() _G.Baganator = nil end)
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)

    ns.Mobs.Invalidate()
    assert.equal(0, refreshes)   -- no merchant, nothing to redraw
    fire("MERCHANT_SHOW")
    ns.Mobs.Invalidate()
    assert.equal(2, refreshes)
  end)

  it("opens and closes a merchant without Baganator or the game's bags", function()
    assert.is_nil(_G.Baganator)
    assert.has_no.errors(function()
      fire("MERCHANT_SHOW")
      fire("BAG_UPDATE_DELAYED")
      fire("MERCHANT_CLOSED")
    end)
  end)
end)
