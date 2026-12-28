-- MarketWall: its item tooltips, docked beside its window so they never cover a list, with the
-- game's "Equipped" comparisons only while Shift is held.
local _, ns = ...

local ItemTip = {}
ns.ItemTip = ItemTip

local GAP = 2      -- between the window and the tooltip
local ROOM = 320   -- the width an item tooltip may take; with less room on the right it may dock left
local HINT = "Hold Shift to compare with equipped"

local shown   -- the open tooltip's { owner, key, top, extend, side }, redrawn when Shift changes

-- The side of the window a tooltip docks on: the right, unless it would run off the screen there
-- and the left has more room
function ItemTip.DockSide(hostLeft, hostRight, screenRight)
  local right = screenRight - hostRight - GAP
  return (right >= ROOM or right >= hostLeft - GAP) and "right" or "left"
end

-- The MarketWall frame holding owner: its window, or the panel it shows in another host's frame
local function Host(owner)
  local frame = owner
  while frame and not frame.itemTipHost do frame = frame:GetParent() end
  return frame or owner
end

-- A frame edge in the tooltip's coordinates
local function Edge(frame, edge, scale)
  return frame[edge](frame) * frame:GetEffectiveScale() / scale
end

-- Places the tooltip just outside host, its top level with top's; returns the side it took
local function Dock(tooltip, host, top)
  local scale = tooltip:GetEffectiveScale()
  local side = ItemTip.DockSide(Edge(host, "GetLeft", scale), Edge(host, "GetRight", scale), Edge(UIParent, "GetRight", scale))
  local y = Edge(top, "GetTop", scale)
  tooltip:ClearAllPoints()
  if side == "right" then
    tooltip:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", Edge(host, "GetRight", scale) + GAP, y)
  else
    tooltip:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", Edge(host, "GetLeft", scale) - GAP, y)
  end
  return side
end

-- GameTooltip for price key, docked beside the MarketWall frame holding owner, its top level
-- with top's. extend(tooltip), when given, adds the owner's own lines.
function ItemTip.Show(owner, key, top, extend)
  local tooltip = GameTooltip
  local side = Dock(tooltip, Host(owner), top)
  tooltip:SetOwner(owner, "ANCHOR_PRESERVE")
  -- before the item is set: the game anchors its comparisons while setting it
  shown = { owner = owner, key = key, top = top, extend = extend, side = side }
  -- the game compares when alwaysCompareItems is on or the COMPAREITEMS modifier is held; this
  -- turns off the first for this showing only, as the game's OnHide clears it. The modifier may
  -- be bound to another key, so Shift alone decides once the item is set.
  GameTooltip_SuppressAutomaticCompareItem(tooltip)
  ns.SetTooltipItem(tooltip, key)
  if IsShiftKeyDown() then GameTooltip_ShowCompareItem(tooltip) else TooltipComparisonManager:Clear(tooltip) end
  if extend then extend(tooltip) end
  if not IsShiftKeyDown() and C_Item.IsEquippableItem(ns.BaseID(key)) then
    tooltip:AddLine(HINT, 0.6, 0.6, 0.6)
  end
  tooltip:Show()
end

-- Shows the open MarketWall item tooltip again, for a Shift change: true when tooltip is one.
-- Refreshing its data instead would drop the lines it added.
function ItemTip.Redraw(tooltip)
  if not (shown and tooltip == GameTooltip and tooltip:IsOwned(shown.owner)) then return false end
  ItemTip.Show(shown.owner, shown.key, shown.top, shown.extend)
  return true
end

-- The game puts comparisons on the side of the tooltip with more room, which beside a docked
-- tooltip is over the window. They go on its outer side instead; short of room there, the
-- screen's clamp pushes them back over the docked tooltip first.
local function OuterComparisons(manager)
  local tooltip = manager.tooltip
  if not (shown and tooltip == GameTooltip and tooltip:IsOwned(shown.owner)) then return end
  local first, second = tooltip.shoppingTooltips[1], tooltip.shoppingTooltips[2]
  local point, relative = "TOPLEFT", "TOPRIGHT"
  if shown.side == "left" then point, relative = "TOPRIGHT", "TOPLEFT" end
  first:ClearAllPoints()
  first:SetPoint(point, tooltip, relative)
  second:ClearAllPoints()
  second:SetPoint(point, first, relative)
end

if TooltipComparisonManager then
  hooksecurefunc(TooltipComparisonManager, "AnchorShoppingTooltips", OuterComparisons)
end
