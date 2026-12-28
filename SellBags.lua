-- MarketWall: the Sell page's item slots and its bag grid, grouped by best outlet.
local _, ns = ...
local P, Outlet = ns.SellPricing, ns.Outlet

local GREY = ns.COLOR.GREY
local C = ns.FLAT
local ICON, GAP, HEADER, PAD = 34, 4, 26, 8
local RING = 2   -- room for the selected slot's outline, which the scroll frame would clip
local LOCK, LOCK_SIZE = "Interface\\Buttons\\LockButton-Locked-Up", 14
local LOCK_ICON = "|T" .. LOCK .. ":12|t"
local KEPT_ALPHA = 0.45

local GROUP_TITLES = {
  [Outlet.AUCTION] = "Auction house",
  [Outlet.DISENCHANT] = "Disenchant",
  [Outlet.VENDOR] = "Vendor",
  [Outlet.NO_DATA] = "No reliable price",
}

local SellBags = {}
ns.SellBags = SellBags

-- The item tooltip, docked beside the window, with MarketWall's lines, then one unit through each outlet
local function ShowItemTip(self)
  if not (self.item and GameTooltip and GameTooltip.SetItemByID) then return end
  local values = self.item.values
  ns.ItemTip.Show(self, self.item.id, self.tipTop, values and function(tooltip)
    tooltip:AddLine(" ")
    tooltip:AddLine(P.OutletLine(values), 1, 1, 1, true)
  end)
end

-- An item icon with its units to sell, a lock when it has a keep rule, and a border in its
-- quality colour. slot:SetItem(item, selected) with item = { id, sellable, rule = its keep rule
-- or nil, values = Outlet.Values }. Its tooltip's top is level with tipTop's, or its own.
function SellBags.ItemSlot(parent, size, tipTop)
  local slot = CreateFrame("Button", nil, parent)
  slot.tipTop = tipTop or slot
  slot:SetSize(size, size)
  slot.icon = slot:CreateTexture(nil, "ARTWORK")
  slot.icon:SetAllPoints()
  slot.border = slot:CreateTexture(nil, "OVERLAY")
  slot.border:SetTexture("Interface\\Common\\WhiteIconFrame")
  slot.border:SetAllPoints()
  -- the selected slot's gold outline, 2 px just outside the icon
  slot.selected = CreateFrame("Frame", nil, slot)
  slot.selected:SetPoint("TOPLEFT", -2, 2)
  slot.selected:SetPoint("BOTTOMRIGHT", 2, -2)
  ns.widgets.Border(slot.selected, C.accent)
  local inner = CreateFrame("Frame", nil, slot.selected)
  inner:SetPoint("TOPLEFT", 1, -1)
  inner:SetPoint("BOTTOMRIGHT", -1, 1)
  ns.widgets.Border(inner, C.accent)
  slot.count = slot:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  slot.count:SetPoint("BOTTOMRIGHT", -2, 2)
  slot.lock = slot:CreateTexture(nil, "OVERLAY", nil, 2)
  slot.lock:SetTexture(LOCK)
  slot.lock:SetSize(LOCK_SIZE, LOCK_SIZE)
  slot.lock:SetPoint("TOPLEFT", 1, -1)
  local hl = slot:CreateTexture(nil, "HIGHLIGHT")
  hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
  hl:SetBlendMode("ADD")
  hl:SetAllPoints()
  slot:SetScript("OnEnter", ShowItemTip)
  slot:SetScript("OnLeave", ns.widgets.HideTip)

  function slot:SetItem(item, selected)
    self.item = item
    self.icon:SetTexture(ns.Icon(item.id))
    self.count:SetText(item.sellable > 1 and tostring(item.sellable) or "")
    self.lock:SetShown(item.rule ~= nil)
    local quality = C_Item.GetItemInfo and select(3, C_Item.GetItemInfo(ns.BaseID(item.id)))
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    self.border:SetShown(color ~= nil and quality > 1)
    if color then self.border:SetVertexColor(color.r, color.g, color.b) end
    self.selected:SetShown(selected == true)
  end
  return slot
end

-- A group's title, in the gold capitals of a panel title: its outlet, then in grey its item
-- count and worth, or for kept items "KEPT 🔒 · not for sale (N)"
local function HeaderText(group)
  if group.outlet == P.KEPT then
    return "KEPT " .. LOCK_ICON .. GREY .. "  ·  not for sale (" .. #group.items .. ")|r"
  end
  local worth = group.value > 0 and ("  ·  " .. ns.Money(group.value)) or ""
  return GROUP_TITLES[group.outlet]:upper() .. GREY .. "  ·  " .. #group.items .. worth .. "|r"
end

-- Bags as icons under one title per group (SellPricing.Groups), scrolled when they do not fit,
-- with kept items dimmed. Fills its parent. onPick(id) runs when an icon is clicked, and
-- onMenu(item) when it is right-clicked.
function SellBags.Grid(parent, width, onPick, onMenu)
  local w = ns.widgets
  local gridWidth = width - 2 * PAD - w.SCROLLBAR_W
  local scroll = CreateFrame("ScrollFrame", nil, parent)
  scroll:SetPoint("TOPLEFT", PAD, 0)
  scroll:SetPoint("BOTTOMRIGHT", -(PAD + w.SCROLLBAR_W), 4)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(gridWidth, 1)
  scroll:SetScrollChild(content)
  local slots, headers = {}, {}
  local columns = math.floor((gridWidth - 2 * RING + GAP) / (ICON + GAP))
  scroll.empty = w.ColorText(parent, "GameFontHighlight", C.faint, "CENTER")
  scroll.empty:SetPoint("TOP", 0, -60)
  scroll.empty:SetWidth(width - 20)
  scroll.empty:SetText("Nothing in your bags can be sold here.")

  -- scrolled in pixels by the kit's scroll bar, at the right, and the mouse wheel a row at a time
  scroll.offset, scroll.maxOffset = 0, 0
  scroll.scrollBar = w.CreateScrollBar(scroll, 0)
  function scroll:Refresh() self:SetVerticalScroll(self.offset) end
  local function ScrollTo(offset)
    scroll.offset = math.max(0, math.min(scroll.maxOffset, offset))
    scroll:Refresh()
    scroll.scrollBar:Sync(scroll.offset, scroll.maxOffset)
  end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta) ScrollTo(self.offset - delta * (ICON + GAP)) end)

  local function Header(i)
    local header = headers[i]
    if header then return header end
    header = w.PanelTitle(content)
    headers[i] = header
    return header
  end

  local function Slot(i)
    local slot = slots[i]
    if slot then return slot end
    slot = SellBags.ItemSlot(content, ICON, scroll)
    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot:SetScript("OnClick", function(self, button)
      if button == "RightButton" then onMenu(self.item) else onPick(self.item.id) end
    end)
    slots[i] = slot
    return slot
  end

  function scroll:SetGroups(groups, selectedID)
    local y, used = 0, 0
    for g, group in ipairs(groups) do
      local header = Header(g)
      header:SetPoint("TOPLEFT", RING, -(y + HEADER - 14))
      header:SetText(HeaderText(group))
      header:Show()
      y = y + HEADER
      for i, item in ipairs(group.items) do
        used = used + 1
        local slot = Slot(used)
        local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
        slot:SetPoint("TOPLEFT", RING + col * (ICON + GAP), -(y + row * (ICON + GAP)))
        slot:SetItem(item, item.id == selectedID)
        slot:SetAlpha(group.outlet == P.KEPT and KEPT_ALPHA or 1)
        slot:Show()
      end
      y = y + math.ceil(#group.items / columns) * (ICON + GAP) + 4
    end
    for i = #groups + 1, #headers do headers[i]:Hide() end
    for i = used + 1, #slots do slots[i]:Hide() end
    self.contentHeight = y
    content:SetHeight(math.max(1, y))
    self.empty:SetShown(used == 0)
    self:Fit(self.parentHeight)
  end

  -- The scroll range for parent's height, given here rather than read back, so it is right as
  -- soon as the warnings resize the parent. 4 is the margin under the grid.
  scroll.contentHeight, scroll.parentHeight = 0, parent:GetHeight()
  function scroll:Fit(parentHeight)
    self.parentHeight = parentHeight
    self.maxOffset = math.max(0, self.contentHeight - (parentHeight - 4))
    ScrollTo(self.offset)
  end
  return scroll
end
