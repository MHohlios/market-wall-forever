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
    return ns.VendorMarks.Marked(true, O.Values(p))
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
    assert.is_false(ns.VendorMarks.Marked(false, values))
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
