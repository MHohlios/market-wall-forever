-- MarketWall: the Bait Detect page.
-- Title bar: Bait and its count. Left: commodities that look baited, at full height. Right: the
-- selected item's live listings and one gold action button. Each press of the button (or its
-- key binding) does exactly one search or one buy.
local _, ns = ...
local W, B = ns.Wall, ns.Bait
local widgets = ns.widgets
local MakeButton, MakeEdit = widgets.MakeButton, widgets.MakeEdit
local C = ns.FLAT

local WARN, GREY = ns.COLOR.WARN, ns.COLOR.GREY
-- The page fills the window's page area: the title bar, then the two panels under it
local BODY_TOP = -widgets.TITLE_BAR_H
local BODY_HEIGHT = ns.Window.PAGE_H - widgets.TITLE_BAR_H
local LEFT_WIDTH = 470
local LIST_WIDTH = LEFT_WIDTH - widgets.SCROLLBAR_W
local RIGHT_WIDTH = ns.Window.PAGE_W - LEFT_WIDTH
local FOOT_H, LIST_ROWS = 34, 22   -- the list fills the panel above its hint
local LADDER_ROWS = 9
-- The right panel from the top: the item, its stats, the listings and their "1–9 of N", then
-- the controls
local LADDER_TOP, CONTROLS_TOP = -72, -296
local SEARCHES_SHOWN_LIMIT = 100
local BINDING = "MARKETWALL_BAIT_ACTION"

-- Names shown in Key Bindings for the binding in Bindings.xml
BINDING_HEADER_MARKETWALL = "MarketWall"
BINDING_NAME_MARKETWALL_BAIT_ACTION = "Bait Detect: search or buy"

local COLUMNS = {
  { "Item", 112, nil, "Commodities whose cheapest price level looks like bait: thin supply under the wall, below the item's normal range. Dimmed until a second scan or a live search sees it again." },
  { "Bait", 75, "RIGHT", "The bait price. Hover a cell for how many units were first seen at it.", cellTip = true, money = true },
  { "Wall", 75, "RIGHT", "The item's real price: the lowest price level with meaningful supply behind it. Hover a cell for the item's days of data.", cellTip = true, money = true, grey = true },
  { "Under", 50, "RIGHT", "How far the bait price is under the wall." },
  { "Copies", 52, "RIGHT", "Units posted at the bait price since it first appeared. Green: copies are piling up; those are the cheap units worth buying.", answer = true },
  { "Seen", 56, "RIGHT", "How long ago the bait price first appeared, or \"seen once\" until a second sighting confirms it.", grey = true },
}
local SEEN_ONCE_HINT = "Seen once: one scan found it. Click to search it live and confirm."
local COPIES_HINT = "Green copies: units piling up at the bait price, the ones worth buying."
ns.BaitColumns = COLUMNS   -- for specs

local page
local selectedID
local button = B.NewButton()
local thresholds, buyBait, spent = {}, {}, {}   -- per item, this session
local searched = {}                              -- per item: B.Snapshot of its last live search
local searches = {}                              -- GetTime() of each search, last minute only
local lastSearch                                 -- GetTime() of the last search, for any item

local function Gap()
  return math.max(1, ns.Cfg("baitSearchGap"))
end

local function SearchesThisMinute()
  local now = GetTime()
  while searches[1] and now - searches[1] > 60 do table.remove(searches, 1) end
  return #searches
end

local function Record(id)
  return ns.R().bait[id]
end

-- Plans come from the item's last live search, never from the saved record a full scan may change.
-- Only bait that search confirmed is bought against: without it the plan is empty.
local function Plan(id)
  local seen = searched[id]
  if not (seen and seen.bait) then return B.Plan({}, nil) end
  return B.Plan(seen.ladder, thresholds[id], seen.bait, not buyBait[id])
end

local function Action()
  local action, wait = B.NextAction(button, GetTime(), Gap(), C_AuctionHouse.IsThrottledMessageSystemReady(), lastSearch)
  if action == "search" and (ns.scanState.running or ns.fullScanRunning) then return "scan" end
  return action, wait
end

local function UpdateButton()
  if not page or not selectedID then return end
  local action, wait = Action()
  local label
  if action == "scan" then
    label = "Waiting for the current scan"
  else
    label = B.Label(button, ns.Name(selectedID), action, wait)
  end
  page.action:SetText(label)
  page.action:SetEnabled(ns.CanTrade())
  local key = GetBindingKey and GetBindingKey(BINDING)
  local keyText = key and ("Key binding: " .. key .. " works like the button.")
    or "Set a key in Key Bindings > AddOns > MarketWall."
  page.readout:SetText(string.format("%s   Spent on this item this session: %s   Searches this minute: %d of %d",
    keyText, ns.Money(spent[selectedID] or 0), SearchesThisMinute(), SEARCHES_SHOWN_LIMIT))
end

-------------------------------------------------------------------------------
-- Pressing the button
-------------------------------------------------------------------------------
local function OnSearched(id, state, answered)
  local held = ns.ladders[id]
  if answered then
    searched[id] = (held and held.kind == "commodity") and B.Snapshot(held.ladder, Record(id)) or nil
  end
  if id ~= selectedID or state ~= button then return end
  if not answered then
    B.Unanswered(state)
  elseif held and held.kind == "item" then
    B.Finished(state, "Not a commodity")
  elseif not (searched[id] and searched[id].bait) then
    B.Finished(state, Record(id) and "Not confirmed as bait" or "No bait found")
  elseif B.Found(state, Plan(id), thresholds[id]) and ns.Cfg("sound") and PlaySound then
    PlaySound((SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master")
  end
  ns.RefreshUI()
end

local function Search()
  local id, state = selectedID, button
  if not ns.SearchNow(id, function(answered) OnSearched(id, state, answered) end) then
    B.Unanswered(state)   -- nothing sent; the next press tries again
    return
  end
  lastSearch = GetTime()
  B.Searched(state)
  searches[#searches + 1] = lastSearch
end

local function Buy()
  local id, state = selectedID, button
  local plan, threshold = state.plan, state.threshold
  if GetMoney() < plan.cost then
    B.Finished(state, "Not enough gold")
    return
  end
  local function OnQuote(unitPrice, total)
    local ok, reason = B.QuoteOK(unitPrice, total, plan.qty, threshold, plan.leaveAt)
    local needPress = ns.Cfg("baitConfirmPress")
    B.Quoted(state, total, ok, reason, needPress, GetTime())
    if not ok then
      ns.CancelPurchase(reason)
    elseif not needPress then
      ns.ConfirmPurchase(state.purchase)
    end
    ns.RefreshUI()
  end
  local function OnEnd(bought, note, total)
    if bought then spent[id] = (spent[id] or 0) + total end
    B.Finished(state, note)
    ns.RefreshUI()
  end
  B.Started(state, GetTime())
  state.purchase = ns.StartCommodityPurchase(id, plan.qty, plan.qty * threshold, OnQuote, OnEnd)
  if not state.purchase then B.Finished(state, "Another purchase is waiting") end
end

-- The button's click and the key binding both land here
function ns.BaitPress()
  if not page or not page:IsVisible() or not selectedID then
    ns.Print("Open MarketWall's Bait page and pick an item first.")
    return
  end
  local blocked = ns.TradeBlocked()
  if blocked then ns.Print(blocked) return end
  local action = Action()
  if action == "search" then
    Search()
  elseif action == "buy" then
    Buy()
  elseif action == "confirm" then
    if ns.ConfirmPurchase(button.purchase) then
      B.Confirmed(button, GetTime())
    else
      B.Finished(button, "Purchase cancelled")
    end
  elseif action == "reset" then
    ns.CancelPurchase("No answer from the game")
    B.Finished(button, "No answer from the game")   -- also when nothing was left waiting
  end
  ns.RefreshUI()
end

local function Select(id)
  if ns.HasPendingPurchase() and id ~= selectedID then
    ns.Print("Finish or cancel the current purchase first.")
    return
  end
  if id ~= selectedID then
    selectedID = id
    button = B.NewButton()
    local record = Record(id)
    if not thresholds[id] and record then thresholds[id] = record.p end
  end
  -- the click is the press: it searches when a search is allowed, and never buys
  if ns.CanTrade() and Action() == "search" then Search() end
  ns.RefreshUI()
end

local function Replan()
  if selectedID and B.Replan(button, Plan(selectedID), thresholds[selectedID]) then
    ns.CancelPurchase("Limit changed")
  end
  ns.RefreshUI()
end

-------------------------------------------------------------------------------
-- Drawing
-------------------------------------------------------------------------------
-- Every record, confirmed ones first. Rows seen once are dimmed and read "seen once".
local function ListData()
  local items = {}
  for id, record in pairs(ns.R().bait) do
    items[#items + 1] = { id = id, record = record }
  end
  table.sort(items, function(a, b) return B.Before(a.record, b.record) end)
  local data = {}
  for i, item in ipairs(items) do
    local r, copies = item.record, B.Copies(item.record)
    local confirmed = B.Flagged(r)
    local days = ns.DaysOfData(item.id)
    data[i] = {
      id = item.id, selected = (item.id == selectedID), dim = not confirmed, confirmed = confirmed,
      cells = {
        ns.ColorName(item.id), r.p, r.w, string.format("%d%%", ns.Round(B.Under(r) * 100)),
        -- the answer is green only while copies pile up on confirmed bait
        (confirmed and copies > 0) and tostring(copies) or ns.COLOR.VALUE .. copies .. "|r",
        confirmed and widgets.ShortAge(r.first) or "seen once",
      },
      suffixes = { ns.DataSuffix(days) }, itemTip = ns.LowDataTip(days),
      cellTips = { [2] = string.format("%d unit%s first seen at this price.", r.u, r.u == 1 and "" or "s"), [3] = ns.DataBadgeTip(days) },
    }
  end
  return data
end
ns.BaitListData = ListData   -- for specs

local function EmptyText()
  if not ns.R().lastFull then return widgets.EmptyText("Run a full scan to look for baited items.") end
  return widgets.EmptyText("Nothing looks baited right now.", string.format("An item shows here when a scan finds its cheapest level at least %d%% under the wall and below its normal range.",
    ns.Round(ns.Bait.MinUnder(ns.Cfg("baitMinUnder")) * 100)))
end

-- The live listings, the bait level in orange and the levels at or under your price in green
local function DrawLadder(id, held, wall)
  local record, threshold = Record(id), thresholds[id]
  local rows = {}
  for i, level in ipairs(held and held.ladder or {}) do
    local price, units, note = ns.Money(level.p), tostring(level.q), ""
    if record and level.p == record.p then
      price, units, note = WARN .. price .. "|r", WARN .. units .. "|r", WARN .. "bait " .. B.LevelNote(record) .. "|r"
    elseif wall and level.p == wall then
      note = GREY .. "wall|r"
    end
    rows[i] = { cells = { price, units, note }, buyLevel = threshold and level.p <= threshold }
  end
  page.ladder:SetData(rows, held and "Nothing listed" or "Not searched yet")
end

local function DrawDetail()
  local shown = selectedID ~= nil
  page.detail:SetShown(shown)
  page.pick:SetShown(not shown)
  if not shown then return end
  local id = selectedID
  local held = ns.ladders[id]
  local record = Record(id)
  local stats = ns.StatsFor(id)

  local age = (held and held.kind ~= "scan") and ("searched " .. ns.Ago(held.t)) or "not searched yet"
  page.title:SetText(ns.ColorName(id) .. GREY .. " · live auctions, " .. age .. "|r")

  local wall
  if held and held.total > 0 then wall = W.Compute(held.ladder, held.total, ns.Cfg("wallShare"), ns.Cfg("wallMinUnits")) end
  local parts = { "Wall " .. ns.Money(wall) }
  if stats.n > 0 then
    parts[#parts + 1] = "Median " .. ns.Money(stats.median)
    parts[#parts + 1] = "Normal range " .. ns.Money(stats.p25) .. " to " .. ns.Money(stats.p75)
  else
    parts[#parts + 1] = GREY .. "No normal range yet|r"
  end
  if record then
    parts[#parts + 1] = string.format("Bait first seen %s, %d unit%s", ns.Ago(record.first), record.u, record.u == 1 and "" or "s")
  end
  page.stats:SetText(table.concat(parts, "    "))

  DrawLadder(id, held, wall)
  local plan = Plan(id)
  if plan.blocked > 0 then
    page.blocked:SetText(GREY .. string.format("%d more at or below your price sit above the bait. The game sells the cheapest units first, so choose Buy bait to take them.", plan.blocked) .. "|r")
  else
    page.blocked:SetText("")
  end

  if not page.threshold:HasFocus() then page.threshold:SetText(thresholds[id] and ns.MoneyText(thresholds[id]) or "") end
  page.mode:Select(buyBait[id] and "take" or "leave")
  UpdateButton()
end

-- "1 possibly baited · 2 seen once", leaving out a zero count; nil with no rows at all
local function StatusNote(confirmed, seenOnce)
  local parts = {}
  if confirmed > 0 then parts[#parts + 1] = confirmed .. " possibly baited" end
  if seenOnce > 0 then parts[#parts + 1] = seenOnce .. " seen once" end
  return parts[1] and table.concat(parts, " · ") or nil
end

function ns.RefreshBait()
  if not page then return end
  local data = ListData()
  local confirmed = 0
  for _, row in ipairs(data) do
    if row.confirmed then confirmed = confirmed + 1 end
  end
  local seenOnce = #data - confirmed
  ns.ui.statusNote = StatusNote(confirmed, seenOnce)
  page.bar.sub:SetText(ns.ui.statusNote or "")
  page.hint:SetText(seenOnce > 0 and SEEN_ONCE_HINT or COPIES_HINT)
  page.list:SetData(data, EmptyText())
  DrawDetail()
end

-------------------------------------------------------------------------------
-- Building
-------------------------------------------------------------------------------
local function BuildLadder(parent)
  local width = RIGHT_WIDTH - widgets.SCROLLBAR_W
  local ladder = widgets.CreateList(parent, LADDER_ROWS)
  ladder:SetPoint("TOPLEFT", 0, LADDER_TOP)
  ladder:SetSize(width, widgets.ListHeight(LADDER_ROWS))
  ladder:SetColumns({
    { "Price", 130, nil, "Each price level listed right now, cheapest first. Green: at or below your price." },
    { "Units", 70, "RIGHT", "Units listed at this price." },
    { "Note", width - 16 - 200, nil },
  })
  ladder.empty:SetWidth(width - 20)
  return ladder
end

local function SaveThreshold(box)
  local value = ns.ParseMoney(box:GetText())
  if selectedID and value and value > 0 then thresholds[selectedID] = value end
  box:ClearFocus()
  Replan()
end

-- Text across the right panel, PAD in from each side
local PAD = 12
local function PanelText(parent, font, y, color)
  local text = widgets.ColorText(parent, font, color or C.text)
  text:SetPoint("TOPLEFT", PAD, y)
  text:SetWidth(RIGHT_WIDTH - 2 * PAD)
  return text
end

local function BuildDetail(parent)
  local detail = CreateFrame("Frame", nil, parent)
  detail:SetAllPoints()

  page.title = PanelText(detail, "GameFontNormal", -8)
  page.title:SetWordWrap(false)
  page.stats = PanelText(detail, "GameFontHighlightSmall", -28)
  page.stats:SetSpacing(2)

  page.ladder = BuildLadder(detail)
  page.blocked = PanelText(detail, "GameFontHighlightSmall", CONTROLS_TOP)

  local label = widgets.ColorText(detail, "GameFontHighlightSmall", C.muted)
  label:SetPoint("TOPLEFT", PAD, CONTROLS_TOP - 36)
  label:SetText("Buy at or below")
  page.threshold = MakeEdit(detail, 90)
  page.threshold:SetPoint("LEFT", label, "RIGHT", 10, 0)
  page.threshold:SetScript("OnEnterPressed", SaveThreshold)
  page.mode = widgets.MakeSwitch(detail, { { key = "leave", label = "Leave bait" }, { key = "take", label = "Buy bait" } }, function(key)
    if selectedID then buyBait[selectedID] = (key == "take") or nil end
    Replan()
  end)
  page.mode:SetPoint("TOPRIGHT", -PAD, CONTROLS_TOP - 31)
  PanelText(detail, "GameFontHighlightSmall", CONTROLS_TOP - 56, C.faint):SetText("Starts at the bait price. Press Enter.")

  page.action = MakeButton(detail, "", RIGHT_WIDTH - 2 * PAD, true)
  page.action:SetHeight(34)
  page.action:SetPoint("TOPLEFT", PAD, CONTROLS_TOP - 76)
  page.action:SetScript("OnClick", ns.BaitPress)

  page.readout = PanelText(detail, "GameFontHighlightSmall", CONTROLS_TOP - 118, C.dim)

  local note = PanelText(detail, "GameFontNormalSmall", CONTROLS_TOP - 152)
  note:SetText(WARN .. "Press the key yourself. Turbo keys, auto-clickers and macro software can get your account banned. MarketWall never searches or buys on its own.|r")

  -- the waiting countdown and the searches readout change every second
  local elapsed = 0
  detail:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed > 0.2 then
      elapsed = 0
      UpdateButton()
    end
  end)
  return detail
end

local function Panel(x, width)
  local panel = CreateFrame("Frame", nil, page)
  panel:SetPoint("TOPLEFT", x, BODY_TOP)
  panel:SetSize(width, BODY_HEIGHT)
  return panel
end

-- The suspected bait at full height, with the hint along the bottom
local function BuildList()
  local left = Panel(0, LEFT_WIDTH)
  widgets.Edge(left, "RIGHT")
  local rest = 0
  for c = 2, #COLUMNS do rest = rest + COLUMNS[c][2] end
  COLUMNS[1][2] = LIST_WIDTH - 16 - rest   -- the Item column takes what the others leave
  page.list = widgets.CreateList(left, LIST_ROWS)
  page.list:SetPoint("TOPLEFT")
  page.list:SetSize(LIST_WIDTH, widgets.ListHeight(LIST_ROWS))
  page.list:SetColumns(COLUMNS)
  page.list.empty:SetWidth(LIST_WIDTH - 20)
  page.list.onClick = function(entry) Select(entry.id) end

  local foot = CreateFrame("Frame", nil, left)
  foot:SetPoint("BOTTOMLEFT")
  foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(FOOT_H)
  widgets.Fill(foot, C.bar)
  widgets.Edge(foot, "TOP")
  page.hint = widgets.ColorText(foot, "GameFontHighlightSmall", C.faint)
  page.hint:SetPoint("LEFT", PAD, 0)
  page.hint:SetPoint("RIGHT", -PAD, 0)
  page.hint:SetText(COPIES_HINT)
end

function ns.BuildBaitPage(parent)
  page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -ns.Window.PAGE_TOP)
  page:SetPoint("BOTTOMRIGHT")
  page.bar = widgets.TitleBar(page, "Bait")
  BuildList()

  local right = Panel(LEFT_WIDTH, RIGHT_WIDTH)
  page.pick = widgets.ColorText(right, "GameFontHighlight", C.faint, "CENTER")
  page.pick:SetPoint("LEFT", PAD, 0)
  page.pick:SetPoint("RIGHT", -PAD, 0)
  page.pick:SetText("Click an item on the left to search its live auctions.")
  page.detail = BuildDetail(right)
  return page
end
