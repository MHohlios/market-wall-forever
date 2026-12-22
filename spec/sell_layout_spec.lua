local addon = require("spec.helpers.addon")

-- The window's page area (Window.lua): the 1000 x 620 window right of its 170 px rail, between
-- its 40 px header and 25 px footer
local PAGE_WIDTH, PAGE_HEIGHT = 830, 555

describe("Sell page layout", function()
  local page, regions

  before_each(function()
    local ns, fire, frames = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    page = ns.BuildSellPage(CreateFrame("Frame"))
    regions = {}
    for _, frame in ipairs(frames) do
      if frame.parent == page then regions[#regions + 1] = frame end
    end
  end)

  -- rawget: an unset size reads as the mock's no-op
  local function Width(region) return rawget(region, "width") end
  local function Height(region) return rawget(region, "height") end

  -- A negative size pushes TOPLEFT-anchored children out of the window
  it("gives no top-level region a negative size", function()
    assert.is_true(#regions >= 4)
    for _, region in ipairs(regions) do
      if Width(region) then assert.is_true(Width(region) >= 0) end
      if Height(region) then assert.is_true(Height(region) >= 0) end
    end
  end)

  it("keeps every sized block inside the window's page area", function()
    for _, region in ipairs(regions) do
      local anchor = region.points[1]
      if Width(region) and Height(region) and anchor and anchor[1] == "TOPLEFT" then
        local x, y = anchor[2], anchor[3]
        assert.is_true(x >= 0 and x + Width(region) <= PAGE_WIDTH)
        assert.is_true(y <= 0 and -y + Height(region) <= PAGE_HEIGHT)
      end
    end
  end)

  local function Top(region) return -region.points[1][3] end
  local function Bottom(region) return Top(region) + region.height end

  it("starts the bags and listings side by side just under the cards", function()
    local gap = Top(page.bags) - Bottom(page.cards)
    assert.is_true(gap >= 0 and gap <= 12)
    assert.equal(Top(page.bags), Top(page.listings))
    assert.is_true(page.bags.points[1][2] + page.bags.width <= page.listings.points[1][2])
  end)

  it("keeps the warnings over the bags' column, where the bags make room for them", function()
    assert.equal(Top(page.bags), Top(page.warnings))
    assert.equal(page.bags.width, page.warnings.width)
  end)

  it("stacks the Price history view, the listings and their hint in the right panel without overlap", function()
    assert.is_true(Top(page.view) > 0)
    assert.is_true(Bottom(page.view) < Top(page.auctions))
    assert.is_true(Bottom(page.auctions) <= Top(page.rowHint))
    assert.is_true(Bottom(page.rowHint) <= page.listings.height)
  end)
end)
