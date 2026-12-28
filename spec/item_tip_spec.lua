local addon = require("spec.helpers.addon")

-- MarketWall's item tooltips dock beside its window, and compare with equipped gear on Shift
local SWORD, CLOTH = 2488, 2589
local HINT = "Hold Shift to compare with equipped"

-- A laid-out frame: its edges in screen units at scale 1
local function Rect(left, right, top, parent)
  return {
    GetLeft = function() return left end,
    GetRight = function() return right end,
    GetTop = function() return top end,
    GetEffectiveScale = function() return 1 end,
    GetParent = function() return parent end,
  }
end

-- A shopping tooltip, width wide, remembering its one anchor
local function Shopping(width)
  local tip = { shown = true }
  function tip.IsShown(self) return self.shown end
  function tip.GetWidth() return width end
  function tip.ClearAllPoints(self) self.point = nil end
  function tip.SetPoint(self, ...) self.point = { ... } end
  return tip
end

describe("an item tooltip", function()
  local ns, tooltip, manager, shift, window, list, row

  local function Lines()
    local text = {}
    for _, line in ipairs(tooltip.lines) do text[#text + 1] = line end
    return text
  end

  before_each(function()
    manager = { AnchorShoppingTooltips = function() end }
    _G.TooltipComparisonManager = manager
    _G.hooksecurefunc = function(t, name, post)
      local original = t[name]
      t[name] = function(...) original(...) post(...) end
    end
    ns = addon.Load()
    _G.UIParent = Rect(0, 1920, 1080)
    shift = false
    _G.IsShiftKeyDown = function() return shift end
    _G.C_Item = { IsEquippableItem = function(id) return id == SWORD end }
    tooltip = { lines = {}, shoppingTooltips = { Shopping(200), Shopping(200) } }
    function tooltip.GetEffectiveScale() return 1 end
    function tooltip.ClearAllPoints(self) self.point = nil end
    function tooltip.SetPoint(self, ...) self.point = { ... } end
    function tooltip.SetOwner(self, owner)
      self.owner, self.lines, self.suppressed = owner, {}, false
    end
    function tooltip.IsOwned(self, owner) return self.owner == owner end
    function tooltip.SetItemByID(self, id) self.lines[1] = "item " .. id end
    function tooltip.AddLine(self, text) self.lines[#self.lines + 1] = text end
    function tooltip.Show() end
    function tooltip.GetItem() return "an item" end
    function tooltip.IsShown() return true end
    function tooltip.GetLeft(self) return self.point[4] - (self.point[1] == "TOPRIGHT" and 300 or 0) end
    function tooltip.GetRight(self) return self.GetLeft(self) + 300 end
    _G.GameTooltip = tooltip
    _G.GameTooltip_SuppressAutomaticCompareItem = function(tip) tip.suppressed = true end
    window = Rect(400, 1160, 900)
    window.itemTipHost = true
    list = Rect(520, 1000, 820, window)
    row = Rect(520, 1000, 700, list)
  end)

  after_each(function()
    _G.TooltipComparisonManager, _G.hooksecurefunc, _G.UIParent, _G.IsShiftKeyDown = nil, nil, nil, nil
    _G.C_Item, _G.GameTooltip, _G.GameTooltip_SuppressAutomaticCompareItem = nil, nil, nil
    _G.TooltipDataProcessor, _G.Enum = nil, nil
  end)

  describe("docks", function()
    it("just right of the window, its top level with the list's", function()
      ns.ItemTip.Show(row, CLOTH, list)
      assert.same({ "TOPLEFT", UIParent, "BOTTOMLEFT", 1162, 820 }, tooltip.point)
    end)

    it("left of the window when it would run off the screen on the right", function()
      window = Rect(1300, 1700, 900)
      window.itemTipHost = true
      list = Rect(1400, 1700, 820, window)
      ns.ItemTip.Show(Rect(1400, 1700, 700, list), CLOTH, list)
      assert.same({ "TOPRIGHT", UIParent, "BOTTOMLEFT", 1298, 820 }, tooltip.point)
    end)

    it("beside MarketWall's panel when the panel shows in another window", function()
      local professions = Rect(0, 700, 950)
      local panel = Rect(720, 1000, 950, professions)
      panel.itemTipHost = true
      local reagents = Rect(730, 990, 800, panel)
      ns.ItemTip.Show(Rect(730, 990, 780, reagents), CLOTH, reagents)
      assert.same({ "TOPLEFT", UIParent, "BOTTOMLEFT", 1002, 800 }, tooltip.point)
    end)
  end)

  describe("comparisons", function()
    it("are left to Shift, whatever alwaysCompareItems says", function()
      ns.ItemTip.Show(row, SWORD, list)
      assert.is_true(tooltip.suppressed)
    end)

    it("are hinted at for equippable gear while Shift is up", function()
      ns.ItemTip.Show(row, SWORD, list)
      assert.same({ "item " .. SWORD, HINT }, Lines())
    end)

    it("are not hinted at with Shift held, or for an item that can't be equipped", function()
      shift = true
      ns.ItemTip.Show(row, SWORD, list)
      assert.same({ "item " .. SWORD }, Lines())
      shift = false
      ns.ItemTip.Show(row, CLOTH, list)
      assert.same({ "item " .. CLOTH }, Lines())
    end)

    it("show again when Shift changes, keeping the owner's own lines", function()
      local hook
      _G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) if kind == 0 then hook = fn end end }
      _G.Enum = { TooltipDataType = { Item = 0, Unit = 2 } }
      _G.ItemRefTooltip = { IsShown = function() return false end }
      local events
      _G.CreateFrame = function()
        events = { RegisterEvent = function() end, SetScript = function(_, _, fn) events.fire = fn end }
        return events
      end
      ns.InitTooltip()
      assert.is_function(hook)
      ns.ItemTip.Show(row, SWORD, list, function(tip) tip:AddLine("Sells for 2g") end)
      shift = true
      events.fire(events, "MODIFIER_STATE_CHANGED", "LSHIFT", 1)
      assert.same({ "item " .. SWORD, "Sells for 2g" }, Lines())
      assert.is_true(tooltip.suppressed)
      shift = false
      events.fire(events, "MODIFIER_STATE_CHANGED", "LSHIFT", 0)
      assert.same({ "item " .. SWORD, "Sells for 2g", HINT }, Lines())
      _G.ItemRefTooltip = nil
    end)

    it("go on the docked tooltip's outer side, away from the window", function()
      ns.ItemTip.Show(row, SWORD, list)
      manager.tooltip = tooltip
      manager:AnchorShoppingTooltips(true, true)
      local first, second = tooltip.shoppingTooltips[1], tooltip.shoppingTooltips[2]
      assert.same({ "TOPLEFT", tooltip, "TOPRIGHT" }, first.point)
      assert.same({ "TOPLEFT", first, "TOPRIGHT" }, second.point)
    end)

    it("go left of a tooltip docked left", function()
      window = Rect(1300, 1700, 900)
      window.itemTipHost = true
      list = Rect(1400, 1700, 820, window)
      ns.ItemTip.Show(Rect(1400, 1700, 700, list), SWORD, list)
      manager.tooltip = tooltip
      manager:AnchorShoppingTooltips(true, false)
      assert.same({ "TOPRIGHT", tooltip, "TOPLEFT" }, tooltip.shoppingTooltips[1].point)
    end)

    it("stay where the game put them when the outer side has no room", function()
      _G.UIParent = Rect(0, 1720, 1080)   -- 258 right of the tooltip, two comparisons need 400
      ns.ItemTip.Show(row, SWORD, list)
      tooltip.shoppingTooltips[1].point = { "game's" }
      manager.tooltip = tooltip
      manager:AnchorShoppingTooltips(true, true)
      assert.same({ "game's" }, tooltip.shoppingTooltips[1].point)
    end)

    it("of tooltips MarketWall didn't open are left alone", function()
      ns.ItemTip.Show(row, SWORD, list)
      tooltip.owner = Rect(0, 10, 10)   -- the game's bags took the tooltip
      tooltip.shoppingTooltips[1].point = { "game's" }
      manager.tooltip = tooltip
      manager:AnchorShoppingTooltips(true, false)
      assert.same({ "game's" }, tooltip.shoppingTooltips[1].point)
    end)
  end)
end)
