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
  local ns, tooltip, manager, shift, compareKey, window, list, row

  local function Lines()
    local text = {}
    for _, line in ipairs(tooltip.lines) do text[#text + 1] = line end
    return text
  end

  -- MarketWall's window from left to right, with its list and a row in it
  local function Window(left, right)
    window = Rect(left, right, 900)
    window.itemTipHost = true
    list = Rect(left + 120, right - 160, 820, window)
    row = Rect(left + 120, right - 160, 700, list)
  end

  before_each(function()
    manager = { AnchorShoppingTooltips = function() end }
    function manager.Clear(_, tip) tip.compared = false end
    _G.TooltipComparisonManager = manager
    _G.hooksecurefunc = function(t, name, post)
      local original = t[name]
      t[name] = function(...) original(...) post(...) end
    end
    ns = addon.Load()
    _G.UIParent = Rect(0, 1920, 1080)
    shift = false
    _G.IsShiftKeyDown = function() return shift end
    compareKey = function() return shift end   -- the COMPAREITEMS modifier, Shift unless rebound
    _G.C_Item = { IsEquippableItem = function(id) return id == SWORD end }
    -- the game compares and anchors the comparisons as the item is set
    _G.GameTooltip_ShowCompareItem = function(tip)
      tip.compared = true
      manager.tooltip = tip
      manager:AnchorShoppingTooltips(true, true)
    end
    tooltip = { lines = {}, shoppingTooltips = { Shopping(200), Shopping(200) } }
    function tooltip.GetEffectiveScale() return 1 end
    function tooltip.ClearAllPoints(self) self.point = nil end
    function tooltip.SetPoint(self, ...) self.point = { ... } end
    function tooltip.SetOwner(self, owner)
      self.owner, self.lines, self.suppressed, self.compared = owner, {}, false, false
    end
    function tooltip.IsOwned(self, owner) return self.owner == owner end
    function tooltip.SetItemByID(self, id)
      self.lines[1] = "item " .. id
      if id == SWORD and compareKey() then GameTooltip_ShowCompareItem(self) end
    end
    function tooltip.AddLine(self, text) self.lines[#self.lines + 1] = text end
    function tooltip.Show() end
    function tooltip.GetItem() return "an item" end
    function tooltip.IsShown() return true end
    _G.GameTooltip = tooltip
    _G.GameTooltip_SuppressAutomaticCompareItem = function(tip) tip.suppressed = true end
    Window(400, 1160)
  end)

  after_each(function()
    _G.TooltipComparisonManager, _G.hooksecurefunc, _G.UIParent, _G.IsShiftKeyDown = nil, nil, nil, nil
    _G.C_Item, _G.GameTooltip, _G.GameTooltip_SuppressAutomaticCompareItem = nil, nil, nil
    _G.GameTooltip_ShowCompareItem, _G.TooltipDataProcessor, _G.Enum = nil, nil, nil
  end)

  describe("docks", function()
    it("just right of the window, its top level with the list's", function()
      ns.ItemTip.Show(row, CLOTH, list)
      assert.same({ "TOPLEFT", UIParent, "BOTTOMLEFT", 1162, 820 }, tooltip.point)
    end)

    it("left of the window when it would run off the screen on the right", function()
      Window(1300, 1700)
      ns.ItemTip.Show(row, CLOTH, list)
      assert.same({ "TOPRIGHT", UIParent, "BOTTOMLEFT", 1298, 820 }, tooltip.point)
    end)

    it("right of a wide window at the left edge, where the left has even less room", function()
      _G.UIParent = Rect(0, 1280, 1080)
      Window(0, 1000)
      ns.ItemTip.Show(row, CLOTH, list)
      assert.same({ "TOPLEFT", UIParent, "BOTTOMLEFT", 1002, 820 }, tooltip.point)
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
    it("show with Shift held", function()
      shift = true
      ns.ItemTip.Show(row, SWORD, list)
      assert.is_true(tooltip.compared)
    end)

    it("stay hidden without Shift, whatever alwaysCompareItems says", function()
      ns.ItemTip.Show(row, SWORD, list)
      assert.is_true(tooltip.suppressed)
      assert.is_false(tooltip.compared)
    end)

    it("go by Shift when the game's compare modifier is bound to another key", function()
      local alt = true
      compareKey = function() return alt end
      ns.ItemTip.Show(row, SWORD, list)
      assert.is_false(tooltip.compared)
      alt, shift = false, true
      ns.ItemTip.Show(row, SWORD, list)
      assert.is_true(tooltip.compared)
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
      assert.is_true(tooltip.compared)
      shift = false
      events.fire(events, "MODIFIER_STATE_CHANGED", "LSHIFT", 0)
      assert.same({ "item " .. SWORD, "Sells for 2g", HINT }, Lines())
      assert.is_false(tooltip.compared)
      _G.ItemRefTooltip = nil
    end)

    it("go on the docked tooltip's outer side, away from the window, on its first showing", function()
      shift = true
      ns.ItemTip.Show(row, SWORD, list)
      local first, second = tooltip.shoppingTooltips[1], tooltip.shoppingTooltips[2]
      assert.same({ "TOPLEFT", tooltip, "TOPRIGHT" }, first.point)
      assert.same({ "TOPLEFT", first, "TOPRIGHT" }, second.point)
    end)

    it("go on the outer side of the row hovered next with Shift held", function()
      shift = true
      ns.ItemTip.Show(row, SWORD, list)
      Window(1300, 1700)
      ns.ItemTip.Show(row, SWORD, list)
      assert.same({ "TOPRIGHT", tooltip, "TOPLEFT" }, tooltip.shoppingTooltips[1].point)
    end)

    it("stay on the outer side when it has no room, rather than cover the window", function()
      _G.UIParent = Rect(0, 1720, 1080)   -- 258 right of a 300 wide tooltip, two comparisons need 400
      Window(160, 1160)
      shift = true
      ns.ItemTip.Show(row, SWORD, list)
      assert.same({ "TOPLEFT", tooltip, "TOPRIGHT" }, tooltip.shoppingTooltips[1].point)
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
