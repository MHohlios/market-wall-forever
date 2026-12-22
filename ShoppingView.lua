-- MarketWall: the Shopping page in MarketWall's window. The numbers come from Shopping.lua.
local _, ns = ...
local S = ns.Shopping

local View = {}
ns.ShoppingView = View

-- The page fills the window's page area, 830 x 555: the title bar, the list at full height
-- and width, then the Add row
local ROWS, ADD_ROW_H = 22, 34
local LABEL, GAIN, WARN, GREY = ns.COLOR.LABEL, ns.COLOR.GAIN, ns.COLOR.WARN, ns.COLOR.GREY
local DASH = GREY .. "—|r"
local C = ns.FLAT

local COLUMNS = {
  { "Item", 228 },
  { "Keep", 55, "RIGHT" },
  { "Restock", 55, "CENTER" },
  { "Have", 50, "RIGHT", "What you have, in your bags and your bank." },
  { "To buy", 55, "RIGHT" },
  { "Cheapest each", 95, "RIGHT", money = true },
  { "Max each", 80, "RIGHT" },
  { "Cost", 85, "RIGHT", money = true },
  { "Status", 110 },
}
local KEEP_COL, RESTOCK_COL, MAX_COL = 2, 3, 7
local DIVIDER = "Kept, not restocked: Sell leaves these alone up to Keep"

local page

function View.StatusText(plan)
  if plan.status == "kept" then
    return GREY .. (plan.extra and (plan.extra .. " extra to sell") or "Never sold") .. "|r"
  end
  if plan.next then
    if plan.status == "buyable" and plan.units < plan.toBuy then
      return LABEL .. "Next|r" .. WARN .. " · only " .. plan.units .. "|r"
    end
    return LABEL .. "Next|r"
  end
  if plan.status == "stocked" then return GAIN .. "Stocked|r" end
  if plan.status == "notlisted" then return GREY .. "Not on the AH|r" end
  if plan.status == "setmax" then return WARN .. "Set a max|r" end
  if plan.status == "unscanned" then return GREY .. "Not scanned|r" end
  if plan.units == 0 then return WARN .. "None under max|r" end
  if plan.units < plan.toBuy then return WARN .. "Only " .. plan.units .. " under max|r" end
  return ""
end

local function Entry(plan)
  if not plan.restock then   -- nothing to buy, so no price columns
    return {
      id = plan.key, plan = plan,
      cells = { ns.ColorName(plan.key), "", "", tostring(plan.have), DASH, DASH, DASH, DASH, View.StatusText(plan) },
    }
  end
  local notListed = plan.status == "notlisted"
  return {
    id = plan.key, plan = plan, tint = plan.next and C.selected or nil,
    cells = {
      ns.ColorName(plan.key),
      "",   -- Keep, Restock and Max each are controls over the row
      "",
      tostring(plan.have),
      plan.toBuy == 0 and (GREY .. "0|r") or tostring(plan.toBuy),
      plan.cheapest or DASH,
      notListed and DASH or "",
      plan.cost > 0 and plan.cost or DASH,
      View.StatusText(plan),
    },
  }
end

-- The row between the Restock-on and Restock-off items; its text spans the row
local function DividerEntry()
  local cells = {}
  for c = 1, #COLUMNS do cells[c] = "" end
  return { divider = true, cells = cells }
end

-- The next purchase on the button: "Buy next: 14 × Light Feather". An item that is not a
-- commodity buys one auction a press.
local function BuyNextText(plan)
  if not plan then return "Buy next" end
  local held = ns.ladders[plan.key]
  local units = plan.status == "unscanned" and plan.toBuy or plan.units
  if held and held.kind == "item" then units = 1 end
  return string.format("Buy next: %d × %s", units, ns.Name(plan.key))
end

-- How old the restocked items' oldest prices are, as "prices live, 3 min ago", and whether any
-- come from a full scan rather than a live search
local function PricesAge(plans)
  local oldest, fromFullScan
  for _, plan in ipairs(plans) do
    local held = plan.restock and ns.ladders[plan.key]
    if held then
      if not oldest or held.t < oldest then oldest = held.t end
      fromFullScan = fromFullScan or held.kind == "scan"
    end
  end
  if not oldest then return "prices not scanned yet" end
  return (fromFullScan and "prices partly from the full scan, " or "prices live, ") .. ns.Ago(oldest)
end

local function Count(n)
  return n .. " item" .. (n == 1 and "" or "s")
end

-- The title bar's sub line: how many items are short and what restocking them costs at the
-- cheapest prices within max, the items short whose listings were never searched, and how old
-- the prices are
local function SubText(plans)
  if #plans == 0 then return "" end
  local short, unscanned = 0, 0
  for _, plan in ipairs(plans) do
    if plan.toBuy > 0 then short = short + 1 end
    if plan.status == "unscanned" then unscanned = unscanned + 1 end
  end
  local _, cost = S.Total(plans)
  local parts = { short .. " short" }
  if cost > 0 then parts[#parts + 1] = ns.Money(cost) .. " to restock" end
  if unscanned > 0 then parts[#parts + 1] = WARN .. Count(unscanned) .. " not scanned yet|r" end
  parts[#parts + 1] = PricesAge(plans)
  return table.concat(parts, " · ")
end

local function KeepText(keep)
  return keep == S.ALL and "All" or tostring(keep)
end

-- The controls show their row's Keep, Restock and Max each, unless you are typing in one; the
-- divider row shows its text instead
local function SyncEdits()
  local list = page.list
  for i, row in ipairs(list.rows) do
    local entry = list.data[i + list.offset]
    local plan = entry and entry.plan
    row.divider:SetShown(entry ~= nil and entry.divider == true)
    row.keep:SetShown(plan ~= nil)
    row.restock:SetShown(plan ~= nil)
    row.max:SetShown(plan ~= nil and plan.restock and plan.status ~= "notlisted")
    -- a box being typed in keeps its item, so scrolling never moves the edit to another item
    if plan and not row.keep:HasFocus() then
      row.keep.key, row.keep.shown = plan.key, KeepText(plan.keep)
      row.keep:SetText(row.keep.shown)
    end
    if plan then
      row.restock.key = plan.key
      row.restock:SetChecked(plan.restock)
      row.restock:SetEnabled(plan.keep ~= S.ALL)   -- Keep All is never restocked
    end
    if plan and not row.max:HasFocus() then
      row.max.key, row.max.shown = plan.key, plan.max and ns.MoneyText(plan.max) or ""
      row.max:SetText(row.max.shown)
    end
  end
end

local function SaveKeep(box)
  local keep = S.ParseKeep(box:GetText())
  if box.key and keep then S.SetKeep(box.key, keep) end
  ns.RefreshUI()
end

-- An empty box goes back to 25% over the wall. Text left as shown saves nothing, so a default
-- max keeps following the wall.
local function SaveMax(box)
  local text = strtrim(box:GetText())
  local max = ns.ParseMoney(text)
  local changed = text ~= box.shown
  if changed and box.key and (text == "" or (max and max > 0)) then S.SetMax(box.key, max) end
  ns.RefreshUI()
end

-- Where a column starts across the row
local function ColumnX(column)
  local x = 8
  for c = 1, column - 1 do x = x + COLUMNS[c][2] end
  return x
end

local function CellEdit(row, column, onSave)
  local w = ns.widgets
  local box = w.MakeEdit(row, COLUMNS[column][2] - 16)
  box:SetHeight(16)
  box:SetPoint("RIGHT", row, "LEFT", ColumnX(column) + COLUMNS[column][2] - 8, 0)
  box:SetJustifyH("RIGHT")
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEscapePressed", function(self)
    self.cancelled = true
    self:ClearFocus()
  end)
  box:HookScript("OnEditFocusLost", function(self)   -- the template's own focus handling stays
    if self.cancelled then
      self.cancelled = false
      ns.RefreshUI()
    else
      onSave(self)
    end
  end)
  return box
end

local function RestockBox(row)
  local box = ns.widgets.MakeToggle(row, function(self, on)
    S.SetRestock(self.key, on)
    ns.RefreshUI()
  end)
  box:SetPoint("CENTER", row, "LEFT", ColumnX(RESTOCK_COL) + (COLUMNS[RESTOCK_COL][2] - 8) / 2, 0)
  return box
end

local function DividerText(row)
  local text = ns.widgets.MakeText(row, "GameFontDisableSmall")
  text:SetPoint("LEFT", 8, 0)
  text:SetText(DIVIDER)
  return text
end

local function AddItem(key)
  if not key then return end
  S.Add(key)
  page.addBox:SetText("")
  page.addBox:ClearFocus()
  ns.RefreshUI()
end

local function AddFromBox()
  local key, err = ns.ResolveItem(page.addBox:GetText())
  if key then AddItem(key) else ns.Print(err or "Item not found.") end
end

function View.Refresh()
  local plans = S.Plans()
  local entries, divided = {}, false
  for _, plan in ipairs(plans) do   -- Restock-on plans come first
    if not plan.restock and not divided then
      entries[#entries + 1] = DividerEntry()
      divided = true
    end
    entries[#entries + 1] = Entry(plan)
  end
  page.list:SetData(entries, ns.widgets.EmptyText("Your shopping and keep list is empty.",
    "Add the items you keep on you, set how many to keep, and buy the shortfall here."))
  page.sub:SetText(SubText(plans))
  local nextPlan = S.Next(plans)
  page.buy:SetText(BuyNextText(nextPlan))
  page.buy:SetEnabled(nextPlan ~= nil)
end

function View.Build(parent)
  local w = ns.widgets
  page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -ns.Window.PAGE_TOP)
  page:SetPoint("BOTTOMRIGHT")
  page.Refresh = View.Refresh

  -- the title bar: what is short and its cost, then Scan list and the gold Buy next
  local bar = w.TitleBar(page, "Shopping")
  page.sub = bar.sub
  page.buy = w.MakeButton(bar, "Buy next", 240, true)
  bar:AddRight(page.buy)
  page.buy:SetScript("OnClick", S.BuyNext)
  page.buy:SetMotionScriptsWhileDisabled(true)
  page.buy:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Buy next", "Buys the first item still short, up to its To buy and never over its Max each. The game quotes the price and you confirm each purchase. Press again for the next item.")
  end)
  page.buy:SetScript("OnLeave", w.HideTip)
  local scan = w.MakeButton(bar, "Scan list", 90)
  bar:AddRight(scan)
  scan:SetScript("OnClick", S.ScanList)
  scan:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Scan list", "Loads live listings for every item still short.")
  end)
  scan:SetScript("OnLeave", w.HideTip)
  page.sub:SetPoint("RIGHT", scan, "LEFT", -12, 0)

  page.list = w.CreateList(page, ROWS)
  page.list:SetPoint("TOPLEFT", 0, -w.TITLE_BAR_H)
  page.list:SetPoint("RIGHT", -w.SCROLLBAR_W, 0)
  page.list:SetHeight(w.ListHeight(ROWS))
  page.list:SetColumns(COLUMNS)
  page.list.onRightClick = function(entry)
    if entry.divider then return end
    S.Remove(entry.id)
    ns.RefreshUI()
  end
  for _, row in ipairs(page.list.rows) do
    row.keep = CellEdit(row, KEEP_COL, SaveKeep)
    row.restock = RestockBox(row)
    row.max = CellEdit(row, MAX_COL, SaveMax)
    row.divider = DividerText(row)
  end
  local refresh = page.list.Refresh   -- scrolling redraws the rows, so the boxes follow
  function page.list.Refresh(list)
    refresh(list)
    SyncEdits()
  end

  -- the Add row along the bottom
  local add = CreateFrame("Frame", nil, page)
  add:SetPoint("BOTTOMLEFT")
  add:SetPoint("BOTTOMRIGHT")
  add:SetHeight(ADD_ROW_H)
  w.Fill(add, C.bar)
  w.Edge(add, "TOP")
  local addLabel = w.ColorText(add, "GameFontHighlightSmall", C.dim)
  addLabel:SetPoint("LEFT", 14, 0)
  addLabel:SetText("Add item")
  page.addBox = w.MakeEdit(add, 300)
  page.addBox:SetPoint("LEFT", addLabel, "RIGHT", 10, 0)
  page.addBox:SetScript("OnEnterPressed", AddFromBox)
  w.SetPlaceholder(page.addBox, "Type a name or shift-click an item")
  w.OnLinkInsert(page.addBox, function(link) AddItem(ns.PriceKey(link)) end)
  local removeHint = w.ColorText(add, "GameFontHighlightSmall", C.faint, "RIGHT")
  removeHint:SetPoint("RIGHT", -14, 0)
  removeHint:SetText("Right-click a row to remove it.")

  -- Have changes as bags and the bank change
  page:RegisterEvent("BAG_UPDATE_DELAYED")
  page:SetScript("OnEvent", function()
    S.BagsChanged()
    ns.ui.dirty = true
  end)
  return page
end
