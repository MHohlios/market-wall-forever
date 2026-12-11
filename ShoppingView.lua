-- MarketWall: the Shopping tab on the Market tab. The numbers come from Shopping.lua.
local _, ns = ...
local S = ns.Shopping

local View = {}
ns.ShoppingView = View

local ROWS = 12
local TITLE_Y, LIST_TOP = -52, -68   -- from the page's top, which sits under the status line
local LABEL, GAIN, WARN, GREY = ns.COLOR.LABEL, ns.COLOR.GAIN, ns.COLOR.WARN, ns.COLOR.GREY
local DASH = GREY .. "—|r"
local NEXT_TINT = { 1, 0.82, 0, 0.12 }

local COLUMNS = {
  { "Item", 190 },
  { "Want", 60, "RIGHT" },
  { "Have", 55, "RIGHT" },
  { "To buy", 60, "RIGHT" },
  { "Cheapest each", 95, "RIGHT", money = true },
  { "Max each", 85, "RIGHT" },
  { "Cost", 90, "RIGHT", money = true },
  { "Status", 115 },
}
local WANT_COL, MAX_COL = 2, 6

local page

function View.StatusText(plan)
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
  local notListed = plan.status == "notlisted"
  return {
    id = plan.key, plan = plan, tint = plan.next and NEXT_TINT or nil,
    cells = {
      ns.ColorName(plan.key),
      "",   -- Want and Max each are edit boxes over the row
      tostring(plan.have),
      plan.toBuy == 0 and (GREY .. "0|r") or tostring(plan.toBuy),
      plan.cheapest or DASH,
      notListed and DASH or "",
      plan.cost > 0 and plan.cost or DASH,
      View.StatusText(plan),
    },
  }
end
View.Entry = Entry   -- for specs

-- The next purchase on the button: "Buy next: 14 × Light Feather". An item that is not a
-- commodity buys one auction a press.
local function BuyNextText(plan)
  if not plan then return "Buy next" end
  local held = ns.ladders[plan.key]
  local units = plan.status == "unscanned" and plan.toBuy or plan.units
  if held and held.kind == "item" then units = 1 end
  return string.format("Buy next: %d × %s", units, ns.Name(plan.key))
end

-- The oldest live listings on the list, as "prices live, 3 min ago"
local function PricesAge(plans)
  local oldest
  for _, plan in ipairs(plans) do
    local held = ns.ladders[plan.key]
    if held and held.kind ~= "scan" and (not oldest or held.t < oldest) then oldest = held.t end
  end
  return oldest and ("prices live, " .. ns.Ago(oldest)) or "prices not scanned yet"
end

local function Footer(plans)
  if #plans == 0 then return "" end
  local items, cost = S.Total(plans)
  if items == 0 then return GREY .. "Nothing to buy within your max.|r" end
  return string.format("To buy: %s%d item%s, about %s|r %sat the cheapest prices within your max|r",
    ns.COLOR.VALUE, items, items == 1 and "" or "s", ns.Money(cost), GREY)
end

-- The edit boxes show their row's Want and Max each, unless you are typing in one
local function SyncEdits()
  local list = page.list
  for i, row in ipairs(list.rows) do
    local entry = list.data[i + list.offset]
    local plan = entry and entry.plan
    row.want:SetShown(plan ~= nil)
    row.max:SetShown(plan ~= nil and plan.status ~= "notlisted")
    -- a box being typed in keeps its item, so scrolling never moves the edit to another item
    if plan and not row.want:HasFocus() then
      row.want.key = plan.key
      row.want:SetText(tostring(plan.want))
    end
    if plan and not row.max:HasFocus() then
      row.max.key = plan.key
      row.max:SetText(plan.max and ns.MoneyText(plan.max) or "")
    end
  end
end

local function SaveWant(box)
  local want = tonumber(box:GetText())
  if box.key and want and want >= 0 then S.SetWant(box.key, math.floor(want)) end
  ns.RefreshUI()
end

-- An empty box goes back to 25% over the wall
local function SaveMax(box)
  local text = strtrim(box:GetText())
  local max = ns.ParseMoney(text)
  if box.key and (text == "" or (max and max > 0)) then S.SetMax(box.key, max) end
  ns.RefreshUI()
end

local function CellEdit(row, column, onSave)
  local w = ns.widgets
  local x = 8
  for c = 1, column - 1 do x = x + COLUMNS[c][2] end
  local box = w.MakeEdit(row, COLUMNS[column][2] - 16)
  box:SetHeight(16)
  box:SetPoint("RIGHT", row, "LEFT", x + COLUMNS[column][2] - 8, 0)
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
  local entries = {}
  for i, plan in ipairs(plans) do entries[i] = Entry(plan) end
  page.list:SetData(entries, ns.widgets.EmptyText("Your shopping list is empty.",
    "Add the items you keep on you, set how many you want, and buy the shortfall here."))
  page.note:SetText(GREY .. "·  Have counts your bags and bank  ·  " .. PricesAge(plans) .. "|r")
  page.footer:SetText(Footer(plans))
  local nextPlan = S.Next(plans)
  page.buy:SetText(BuyNextText(nextPlan))
  page.buy:SetEnabled(nextPlan ~= nil)
end

function View.Build(parent)
  local w = ns.widgets
  page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -w.CONTENT_DROP)
  page:SetPoint("BOTTOMRIGHT")
  page.Refresh = View.Refresh

  local title = w.MakeText(page, "GameFontNormal")
  title:SetPoint("TOPLEFT", 8, TITLE_Y)
  title:SetText("Base loadout")
  page.note = w.MakeText(page, "GameFontHighlightSmall")
  page.note:SetPoint("LEFT", title, "RIGHT", 8, 0)
  local scan = w.MakeButton(page, "Scan list", 90)
  scan:SetPoint("RIGHT", page, "TOPRIGHT", -8, TITLE_Y - 6)
  scan:SetScript("OnClick", S.ScanList)
  scan:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Scan list", "Loads live listings for every item still short.")
  end)
  scan:SetScript("OnLeave", w.HideTip)

  page.list = w.CreateList(page, ROWS)
  page.list:SetPoint("TOPLEFT", 0, LIST_TOP)
  page.list:SetPoint("RIGHT", -8, 0)
  page.list:SetHeight(w.ListHeight(ROWS))
  page.list:SetColumns(COLUMNS)
  page.list.onRightClick = function(entry)
    S.Remove(entry.id)
    ns.RefreshUI()
  end
  for _, row in ipairs(page.list.rows) do
    row.want = CellEdit(row, WANT_COL, SaveWant)
    row.max = CellEdit(row, MAX_COL, SaveMax)
  end
  local refresh = page.list.Refresh   -- scrolling redraws the rows, so the boxes follow
  function page.list.Refresh(list)
    refresh(list)
    SyncEdits()
  end

  local addLabel = w.MakeText(page, "GameFontDisableSmall")
  addLabel:SetPoint("TOPLEFT", page.list, "BOTTOMLEFT", 8, -8)
  addLabel:SetText("Add an item: Shift-click it from your bags or a link, or type its name. Right-click a row to remove it.")
  page.addBox = w.MakeEdit(page, 200)
  page.addBox:SetPoint("LEFT", addLabel, "RIGHT", 10, 0)
  page.addBox:SetScript("OnEnterPressed", AddFromBox)
  w.OnLinkInsert(page.addBox, function(link) AddItem(ns.PriceKey(link)) end)

  page.buy = w.MakeButton(page, "Buy next", 240)
  page.buy:SetPoint("BOTTOMRIGHT", -8, 8)
  page.buy:SetScript("OnClick", S.BuyNext)
  page.buy:SetMotionScriptsWhileDisabled(true)
  page.buy:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Buy next", "Buys the first item still short, up to its To buy and never over its Max each. The game quotes the price and you confirm each purchase. Press again for the next item.")
  end)
  page.buy:SetScript("OnLeave", w.HideTip)
  page.footer = w.MakeText(page, "GameFontHighlightSmall")
  page.footer:SetPoint("LEFT", page, "BOTTOMLEFT", 12, 19)
  page.footer:SetPoint("RIGHT", page.buy, "LEFT", -12, 0)

  -- Have changes as bags and the bank change
  page:RegisterEvent("BAG_UPDATE_DELAYED")
  page:SetScript("OnEvent", function() ns.ui.dirty = true end)
  return page
end
