-- MarketWall: the Buy page (Search on the window's rail). Searches the auction house by name, as the game's
-- Browse tab does, so it finds every item listed. Left: the results. Right: the picked item's
-- live listings and Buy N at most X each, which buys through ns.BuyUnder (Buy.lua).
local _, ns = ...
local W, P, PV, S = ns.Wall, ns.SellPricing, ns.PriceView, ns.Shopping

local View = {}
ns.BuyView = View

local GREY, WARN = ns.COLOR.GREY, ns.COLOR.WARN
local RECENT = 3
local SORTS = { { sortOrder = 0, reverseSort = false } }   -- by price, as Scan.lua sorts
-- every quality, as the Browse tab searches by default
local QUALITIES = { "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality" }

-- The page is 782 x 480 in the window's page area, as the Sell page is
local WIDTH, HEIGHT = 782, 480
local SEARCH_Y, PANEL_TOP = -52, -80
local PANEL_HEIGHT = HEIGHT + PANEL_TOP
local RESULTS_WIDTH, DETAIL_X = 330, 338
local DETAIL_WIDTH = WIDTH - DETAIL_X
local RESULT_ROWS, LISTING_ROWS = 16, 10
local LISTINGS_TOP = -26
local SELECTED_TINT = { 1, 0.82, 0, 0.12 }
local BOUGHT_TINT = { 0.37, 0.83, 0.37, 0.12 }

local RESULT_COLUMNS = {
  { "Item", 140, nil, "Every item listed whose name matches. Click a row for its live listings." },
  { "Cheapest", 70, "RIGHT", "The cheapest listing right now.", money = true },
  { "Wall", 65, "RIGHT", "MarketWall's wall: the lowest price level with real supply behind it. No wall: MarketWall has only older history for the item. A dash: MarketWall has never recorded it.", money = true },
  { "Listed", 55, "RIGHT", "Units listed right now." },
}
local LISTING_COLUMNS = {
  { "Price each", 130, nil, "Each price level listed right now, cheapest first. Click a row to set Max each to it." },
  { "Units", 80, "RIGHT", "Units listed at this price." },
  { "Running total", 110, "RIGHT", "Units listed at this price or cheaper." },
  { "", 116, "RIGHT", cellTip = true },
}

local page
local search        -- the latest search: { text, results, waiting, failed, superseded, t }
local selected      -- the picked result's price key
local maxEach, maxEdited, typedN
local waitingKey    -- an item whose listings load once the scanner is free
local shown         -- the plan the Buy line shows (View.Plan)

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------

-- Browse results as one row per price key, in the order the game sent them, so each random
-- suffix is a row of its own: { key, cheapest, listed }. Results sharing a price key merge.
function View.ResultRows(results)
  local rows, byKey = {}, {}
  for _, result in ipairs(results) do
    local key = ns.ItemKeyPriceKey(result.itemKey)
    local row = byKey[key]
    if row then
      row.cheapest = math.min(row.cheapest, result.minPrice)
      row.listed = row.listed + result.totalQuantity
    else
      row = { key = key, cheapest = result.minPrice, listed = result.totalQuantity }
      byKey[key] = row
      rows[#rows + 1] = row
    end
  end
  return rows
end

-- The Wall cell: the wall in copper, "no wall" for an item with only older, weekly history, or
-- a dash for one MarketWall has never recorded
function View.WallCell(key)
  local wall = P.Wall(key)
  if wall then return wall end
  if ns.R().weeks[key] then return WARN .. "no wall|r" end
  return GREY .. "—|r"
end

-- Max each until you set one: the wall, else the cheapest listing
function View.DefaultMax(key, held)
  return P.Wall(key) or (held and held.ladder[1] and held.ladder[1].p)
end

-- What Buy N at most max each buys from a ladder. n: typed, never more than are listed, else
-- every unit at or under max; without listings or a max, as typed or 0. units and cost: the
-- cheapest n units at or under max. levels: how many of the cheapest price levels that takes,
-- the rows to highlight.
function View.Plan(ladder, max, typed)
  local plan = { n = typed or 0, units = 0, cost = 0, levels = 0 }
  if not (ladder and max) then return plan end
  local listed = 0
  for _, tier in ipairs(ladder) do listed = listed + tier.q end
  -- prices are whole copper, so under max + 1 is at most max
  plan.n = typed and math.min(typed, listed) or (W.UnitsUnder(ladder, max + 1))
  plan.units, plan.cost = W.UnitsUnder(ladder, max + 1, plan.n)
  local taken = 0
  for i, tier in ipairs(ladder) do
    if taken >= plan.units then break end
    taken = taken + tier.q
    plan.levels = i
  end
  return plan
end

-- Buys up to n units at or under max each, with BuyUnder's checks, quote and confirm
function View.Buy(key, max, n)
  ns.BuyUnder(key, max + 1, n)
end

-- Restocks the item to what you have plus n, unless it has a keep rule already
function View.AddToShopping(key, n)
  local keep = S.AddRestock(key, n)
  if keep then
    ns.Print(string.format("Added %s to Shopping: keep %d, restock on.", ns.Name(key), keep))
  else
    ns.Print(ns.Name(key) .. " already has a keep rule on the Shopping tab. It is left as it is.")
  end
  ns.RefreshUI()
end

-------------------------------------------------------------------------------
-- Search
-------------------------------------------------------------------------------

local function QualityFilters()
  local filters = {}
  for _, name in ipairs(QUALITIES) do filters[#filters + 1] = Enum.AuctionHouseFilter[name] end
  return filters
end

local function Search(text)
  text = strtrim(text or "")
  if text == "" then return end
  local blocked = ns.TradeBlocked()
  if blocked then ns.Print(blocked) return end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    ns.Print("The auction house is busy. Search again in a moment.")
    return
  end
  search = { text = text, results = {}, waiting = true }
  ns.ItemSearch.Remember(ns.R().buySearches, text, RECENT)
  page.box:SetText(text)
  page.box:ClearFocus()
  C_AuctionHouse.SendBrowseQuery({ searchString = text, sorts = SORTS, filters = QualityFilters() })
  ns.RefreshUI()
end

-- The answer to the query sent last: its first update, then results added to it. An update
-- after that answers another query, such as one from the game's Browse tab, so the search
-- keeps what it has and takes no results added from then on.
local function OnBrowseEvent(event, added)
  if not search then return end
  if event == "AUCTION_HOUSE_CLOSED" then
    if search.waiting then search = nil end   -- its answer never comes
    return
  end
  if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    if not search.waiting then
      search.superseded = true
      return
    end
    search.results, search.waiting, search.t = C_AuctionHouse.GetBrowseResults() or {}, false, time()
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    if search.waiting or search.superseded then return end
    for _, result in ipairs(added or {}) do search.results[#search.results + 1] = result end
    search.t = time()
  elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" and search.waiting then
    search.waiting, search.failed = false, true
  end
  ns.ui.dirty = true
end

local function HeaderText(rows)
  if not search then return GREY .. "Search any item listed, by name.|r" end
  if search.waiting then return GREY .. "Searching...|r" end
  if search.failed then return WARN .. "The auction house couldn't search. Try again.|r" end
  return GREY .. string.format("%d result%s · live, %s", #rows, #rows == 1 and "" or "s", ns.Ago(search.t)) .. "|r"
end

-------------------------------------------------------------------------------
-- Listings
-------------------------------------------------------------------------------

local function LoadListings(key)
  waitingKey = nil
  if not (ns.CanTrade() and ns.ListingsStale(ns.ladders[key])) then return end
  if ns.scanState.running or ns.fullScanRunning then
    waitingKey = key
  else
    ns.StartWatchScan({ key })
  end
end

local function Select(key)
  selected, maxEach, maxEdited, typedN = key, nil, false, nil
  page.max:ClearFocus()
  page.n:ClearFocus()
  LoadListings(key)
  ns.RefreshUI()
end

local function EmptyListings(held)
  if ns.scanState.running or waitingKey then return "Loading current auctions..." end
  if held then return "Nothing listed right now." end
  if not ns.ahOpen then return "Open the auction house to load listings." end
  return "No auctions loaded."
end

-- "Runecloth · wall 42s · 7 d median 44s · you have 6"
local function TitleText(key)
  local wall = P.Wall(key)
  local week = PV.Summary(PV.InRange(ns.Series(key), 7, time()))
  return ns.ColorName(key) .. GREY .. "  ·  " .. (wall and ("wall " .. ns.Money(wall)) or "no wall")
    .. (week and ("  ·  7 d median " .. ns.Money(week.median)) or "")
    .. "  ·  you have " .. S.Have(key) .. "|r"
end

local function RefreshListings(key, held, plan)
  local rows = P.ListingRows(held and held.ladder, PV.LiveWall(key), ns.R().bait[key])
  for i = 1, plan.levels do rows[i].tint = BOUGHT_TINT end
  local more = #rows - LISTING_ROWS
  for i = #rows, LISTING_ROWS + 1, -1 do rows[i] = nil end
  if more > 0 then
    page.hint:SetText(string.format("+ %d more price level%s  ·  click a row to set Max each to it", more, more == 1 and "" or "s"))
  else
    page.hint:SetText(#rows > 0 and "Click a row to set Max each to it." or "")
  end
  page.listings:SetData(rows, EmptyListings(held))
end

-- What one press buys: the units, total and average, or for gear its cheapest auction
function View.PlanText(plan, held)
  if plan.units == 0 then return GREY .. "Nothing listed at or under that price.|r" end
  if held.kind == "item" then
    local auction = held.auctions and held.auctions[1]
    local price = auction and auction.price or held.ladder[1].p
    return GREY .. "→ 1 auction a press, " .. ns.COLOR.VALUE .. ns.Money(price) .. "|r"
  end
  return GREY .. string.format("→ %d units, total %s|r%s, average %s|r", plan.units,
    ns.COLOR.VALUE .. ns.Money(plan.cost), GREY, ns.Money(plan.cost / plan.units))
end

local function RefreshDetail()
  local key = selected
  page.detail:SetShown(key ~= nil)
  page.pick:SetShown(key == nil)
  if not key then return end
  local held = ns.ladders[key]
  if not maxEdited then maxEach = View.DefaultMax(key, held) end
  local plan = View.Plan(held and held.ladder, maxEach, typedN)
  page.title:SetText(TitleText(key))
  RefreshListings(key, held, plan)
  if not page.max:HasFocus() then page.max:SetText(maxEach and ns.MoneyText(maxEach) or "") end
  if not page.n:HasFocus() then page.n:SetText(tostring(plan.n)) end
  page.plan:SetText(View.PlanText(plan, held))
  -- gear buys one auction a press
  page.buy:SetText("Buy " .. ((held and held.kind == "item" and plan.units > 0) and 1 or plan.units))
  page.buy:SetEnabled(plan.units > 0 and ns.CanTrade())
  shown = plan
  page.watch:SetText(ns.IsWatched(key) and "Stop watching" or "Add to watchlist")
end

local function RefreshRecent()
  local recent = ns.R().buySearches
  for i, button in ipairs(page.recent) do
    local text = recent[i]
    button:SetShown(text ~= nil)
    if text then
      button.text:SetText(text)
      button:SetWidth(button.text:GetStringWidth() + 4)
    end
  end
  page.recentLabel:SetShown(#recent > 0)
end

function View.Refresh()
  if waitingKey and not (ns.scanState.running or ns.fullScanRunning) then
    -- after the scan that just ended has finished calling back
    C_Timer.After(0, function() if waitingKey then LoadListings(waitingKey) end end)
  end
  local rows = search and View.ResultRows(search.results) or {}
  local entries = {}
  for _, row in ipairs(rows) do
    entries[#entries + 1] = {
      id = row.key,
      tint = row.key == selected and SELECTED_TINT or nil,
      cells = { ns.ColorName(row.key), row.cheapest, View.WallCell(row.key), tostring(row.listed) },
    }
  end
  local empty
  if search and search.waiting then
    empty = "Searching..."
  elseif search and not search.failed then
    empty = "Nothing listed matches \"" .. search.text .. "\"."
  else
    empty = ns.widgets.EmptyText("Search the auction house.", "Type a name and press Enter. It finds every item listed, not only the items MarketWall has seen.")
  end
  page.results:SetData(entries, empty)
  page.header:SetText(HeaderText(rows))
  RefreshRecent()
  RefreshDetail()
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------

local function Panel(x, width)
  local f = CreateFrame("Frame", nil, page)
  f:SetPoint("TOPLEFT", x, PANEL_TOP)
  f:SetSize(width, PANEL_HEIGHT)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(1, 1, 1, 0.03)
  return f
end

local function BuildSearchBar(w)
  page.box = w.MakeEdit(page, 300)
  page.box:SetPoint("TOPLEFT", 14, SEARCH_Y)
  page.box:SetScript("OnEnterPressed", function(self) Search(self:GetText()) end)
  w.SetPlaceholder(page.box, "Item name")
  local go = w.MakeButton(page, "Search", 80)
  go:SetPoint("LEFT", page.box, "RIGHT", 6, 0)
  go:SetScript("OnClick", function() Search(page.box:GetText()) end)
  page.header = w.MakeText(page, "GameFontHighlightSmall")
  page.header:SetPoint("LEFT", go, "RIGHT", 12, 0)
end

local function BuildResults(w)
  local r = Panel(0, RESULTS_WIDTH)
  page.results = w.CreateList(r, RESULT_ROWS)
  page.results:SetPoint("TOPLEFT", 0, -4)
  page.results:SetSize(RESULTS_WIDTH, w.ListHeight(RESULT_ROWS))
  page.results:SetColumns(RESULT_COLUMNS)
  page.results.empty:SetWidth(RESULTS_WIDTH - 20)
  page.results.onClick = function(entry) Select(entry.id) end

  page.recentLabel = w.MakeText(r, "GameFontDisableSmall")
  page.recentLabel:SetPoint("BOTTOMLEFT", 8, 8)
  page.recentLabel:SetText("Recent:")
  page.recent = {}
  local previous = page.recentLabel
  for i = 1, RECENT do
    local button = CreateFrame("Button", nil, r)
    button:SetHeight(14)
    button:SetPoint("LEFT", previous, "RIGHT", 8, 0)
    button.text = w.MakeText(button, "GameFontHighlightSmall")
    button.text:SetPoint("LEFT")
    button:SetScript("OnClick", function(self) Search(self.text:GetText()) end)
    page.recent[i] = button
    previous = button
  end
end

local function BuildBuyLine(w, d)
  local label = w.MakeText(d, "GameFontNormalSmall")
  label:SetPoint("BOTTOMLEFT", 8, 54)
  label:SetText("Buy")
  page.n = w.MakeEdit(d, 50)
  page.n:SetNumeric(true)
  page.n:SetJustifyH("RIGHT")
  page.n:SetPoint("LEFT", label, "RIGHT", 10, 0)
  page.n:SetScript("OnTextChanged", function(self, userInput)
    if userInput then
      typedN = tonumber(self:GetText())
      RefreshDetail()
    end
  end)
  page.n:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  local atMost = w.MakeText(d, "GameFontNormalSmall")
  atMost:SetPoint("LEFT", page.n, "RIGHT", 8, 0)
  atMost:SetText("at most")
  page.max = w.MakeEdit(d, 80)
  page.max:SetJustifyH("RIGHT")
  page.max:SetPoint("LEFT", atMost, "RIGHT", 10, 0)
  -- an empty box goes back to the default; zero or text that isn't a price buys nothing
  page.max:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    local text = strtrim(self:GetText())
    local copper = ns.ParseMoney(text)
    if text == "" then
      maxEdited = false
    else
      maxEach, maxEdited = copper and copper > 0 and copper or nil, true
    end
    RefreshDetail()
  end)
  page.max:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  local each = w.MakeText(d, "GameFontNormalSmall")
  each:SetPoint("LEFT", page.max, "RIGHT", 6, 0)
  each:SetText("each")
  page.plan = w.MakeText(d, "GameFontHighlightSmall")
  page.plan:SetPoint("LEFT", each, "RIGHT", 10, 0)
  page.plan:SetPoint("RIGHT", -8, 0)
end

local function BuildButtons(w, d)
  page.buy = w.MakeButton(d, "Buy", 80)
  page.buy:SetPoint("BOTTOMLEFT", 8, 12)
  page.buy:SetScript("OnClick", function() View.Buy(selected, maxEach, shown.n) end)
  page.buy:SetMotionScriptsWhileDisabled(true)
  page.buy:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Buy", "Buys the cheapest units at or under Max each. The game quotes the price and you confirm; a quote over Max each cancels. Gear buys one auction a press. Listings older than two minutes are searched again first.")
  end)
  page.buy:SetScript("OnLeave", w.HideTip)
  page.watch = w.MakeButton(d, "Add to watchlist", 110)
  page.watch:SetPoint("LEFT", page.buy, "RIGHT", 6, 0)
  page.watch:SetScript("OnClick", function()
    if ns.IsWatched(selected) then ns.Unwatch(selected) else ns.Watch(selected) end   -- both redraw
  end)
  local shop = w.MakeButton(d, "Add to Shopping", 110)
  shop:SetPoint("LEFT", page.watch, "RIGHT", 6, 0)
  shop:SetScript("OnClick", function() View.AddToShopping(selected, shown.n) end)
  shop:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Add to Shopping", "Keeps what you have plus N, restocked from the auction house. An item with a keep rule already keeps it.")
  end)
  shop:SetScript("OnLeave", w.HideTip)
  local note = w.MakeText(d, "GameFontDisableSmall")
  note:SetPoint("LEFT", shop, "RIGHT", 8, 0)
  note:SetPoint("RIGHT", -8, 0)
  note:SetText("The game confirms the price before you pay.")
end

local function BuildDetail(w)
  local r = Panel(DETAIL_X, DETAIL_WIDTH)
  page.pick = w.MakeText(r, "GameFontDisable", "CENTER")
  page.pick:SetPoint("TOPLEFT", 0, -PANEL_HEIGHT * 0.4)
  page.pick:SetPoint("RIGHT")
  page.pick:SetText("Pick a result to see its live listings.")

  local d = CreateFrame("Frame", nil, r)
  d:SetAllPoints()
  page.detail = d
  page.title = w.MakeText(d, "GameFontNormal")
  page.title:SetPoint("TOPLEFT", 8, -8)
  page.title:SetPoint("RIGHT", -8, 0)
  page.title:SetWordWrap(false)
  page.listings = w.CreateList(d, LISTING_ROWS)
  page.listings:SetPoint("TOPLEFT", 0, LISTINGS_TOP)
  page.listings:SetSize(DETAIL_WIDTH, w.ListHeight(LISTING_ROWS))
  page.listings:SetColumns(LISTING_COLUMNS)
  page.listings.empty:SetWidth(DETAIL_WIDTH - 20)
  page.listings.onClick = function(entry)
    maxEach, maxEdited = entry.price, true
    page.max:ClearFocus()
    RefreshDetail()
  end
  page.hint = w.MakeText(d, "GameFontDisableSmall")
  page.hint:SetPoint("TOPLEFT", 8, LISTINGS_TOP - 2 - w.ListHeight(LISTING_ROWS))
  BuildBuyLine(w, d)
  BuildButtons(w, d)
end

function View.Build(parent)
  local w = ns.widgets
  page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -w.CONTENT_DROP)
  page:SetPoint("BOTTOMRIGHT")
  page.Refresh = View.Refresh
  BuildSearchBar(w)
  BuildResults(w)
  BuildDetail(w)

  page:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  page:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  page:RegisterEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  page:RegisterEvent("AUCTION_HOUSE_CLOSED")
  page:RegisterEvent("BAG_UPDATE_DELAYED")   -- you have
  page:SetScript("OnEvent", function(_, event, ...)
    if event == "BAG_UPDATE_DELAYED" then ns.ui.dirty = true else OnBrowseEvent(event, ...) end
  end)
  return page
end
