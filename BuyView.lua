-- MarketWall: the Buy page (Search on the window's rail). Searches the auction house by category
-- and by name, as the game's Browse tab does, so it finds every item listed. Left: the game's
-- categories. Middle: the results. Right: the picked item's live listings and Buy N at most X
-- each, which buys through ns.BuyUnder (Buy.lua).
local _, ns = ...
local W, P, PV, S = ns.Wall, ns.SellPricing, ns.PriceView, ns.Shopping
local C = ns.FLAT

local View = {}
ns.BuyView = View

local GREY, WARN = ns.COLOR.GREY, ns.COLOR.WARN
local RECENT = 3
local SORTS = { { sortOrder = 0, reverseSort = false } }   -- by price, as Scan.lua sorts
-- every quality, as the Browse tab searches by default
local QUALITIES = { "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality" }

-- The page fills the window's page area, 830 x 555: the title bar, then the category tree,
-- the results and the picked item's column side by side
local TREE_W, RESULTS_W = 170, 330
local TREE_TOP, TREE_ROW_H, TREE_ROWS, TREE_TEXT_X, TREE_INDENT = 6, 18, 28, 18, 14
local RECENT_GAP = 8
local COLUMN_TITLE_H, BUY_BLOCK_H = 24, 92
local RESULT_ROWS, LISTING_ROWS = 22, 18

local RESULT_COLUMNS = {
  { "Item", 128, nil, "Every item listed in the picked category whose name matches. Click a row for its live listings." },
  { "Cheapest", 68, "RIGHT", "The cheapest listing right now.", money = true },
  { "Wall", 62, "RIGHT", "MarketWall's wall: the lowest price level with real supply behind it. No wall: MarketWall has only older history for the item. A dash: MarketWall has never recorded it.", money = true },
  { "Listed", 55, "RIGHT", "Units listed right now." },
}
local LISTING_COLUMNS = {
  { "Price each", 96, nil, "Each price level listed right now, cheapest first. Click a row to set Max each to it." },
  { "Units", 56, "RIGHT", "Units listed at this price." },
  { "Running", 70, "RIGHT", "Units listed at this price or cheaper." },
  { "", 92, "RIGHT", cellTip = true },
}

local page
local search        -- the latest search: { text, path, results, waiting, failed, superseded }
local tree = {}     -- the category tree's state, as View.Pick keeps it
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

-- "Lunar Wand of Healing" → "Lunar Wand": a typed name without its last "of ..." words, which
-- may be a random suffix the server's browse doesn't match. Nil for a name without them.
function View.BaseText(text)
  return string.match(text, "^(.*%S)%s+[Oo][Ff]%s+%S")
end

-- The rows whose name holds the typed text, so "lunar wand of healing" keeps only the Healing
-- suffix's rows
function View.Named(rows, text)
  local want, named = string.lower(text), {}
  for _, row in ipairs(rows) do
    if string.find(string.lower(ns.Name(row.key)), want, 1, true) then named[#named + 1] = row end
  end
  return named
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
-- Categories: the game's own list, as its Browse tab shows it
-------------------------------------------------------------------------------

-- The game's category list, AuctionCategories, or nil without one. It loads with the game's
-- auction house window, so it is read each time.
function View.Categories()
  if type(AuctionCategories) == "table" and #AuctionCategories > 0 then return AuctionCategories end
end

-- A click in the tree on a top-level category (sub nil) or on one of its subcategories. state:
-- { top, sub }, indexes into the list of the picked category. The picked top-level category is
-- the open one, so one opens at a time, as in the game's list. Picking the picked one again
-- steps back: a subcategory to its parent, a top-level one to no category, closed.
function View.Pick(state, top, sub)
  if sub then
    if state.top == top and state.sub == sub then
      state.sub = nil
    else
      state.top, state.sub = top, sub
    end
  elseif state.top == top and not state.sub then
    state.top = nil
  else
    state.top, state.sub = top, nil
  end
end

-- The tree's rows, top to bottom: every top-level category, with the open one's subcategories
-- under it. { name, top, sub, depth, expands, open, selected }. The WoW Token category is left
-- out: the game never browses it, but opens its token frame instead.
function View.TreeRows(categories, state)
  local rows = {}
  for i, category in ipairs(categories) do
    local isToken = category.flags and category.flags.WOW_TOKEN_FLAG
    local expands = category.subCategories ~= nil
    local open = state.top == i and expands
    if not isToken then
      rows[#rows + 1] = { name = category.name, top = i, depth = 0, expands = expands, open = open, selected = state.top == i and not state.sub }
    end
    if open then
      for j, sub in ipairs(category.subCategories) do
        rows[#rows + 1] = { name = sub.name, top = i, sub = j, depth = 1, selected = state.top == i and state.sub == j }
      end
    end
  end
  return rows
end

-- The picked category and its path, "Trade Goods › Cloth", or nil with none picked
function View.Picked(categories, state)
  local category = categories and state.top and categories[state.top]
  if not category then return nil end
  local sub = state.sub and category.subCategories and category.subCategories[state.sub]
  if sub then return sub, category.name .. " › " .. sub.name end
  return category, category.name
end

-------------------------------------------------------------------------------
-- Search
-------------------------------------------------------------------------------

local function QualityFilters()
  local filters = {}
  for _, name in ipairs(QUALITIES) do filters[#filters + 1] = Enum.AuctionHouseFilter[name] end
  return filters
end

-- The browse query for a name, maybe empty, in a category, maybe none, as the game's Browse tab
-- sends it: the category's class filters, and its implicit filter beside the quality filters.
-- Nil with neither a name nor a category.
function View.Query(text, category)
  if text == "" and not category then return nil end
  local filters = QualityFilters()
  if category and category.implicitFilter then filters[#filters + 1] = category.implicitFilter end
  return { searchString = text, sorts = SORTS, filters = filters, itemClassFilters = category and category.filters }
end

-- Searches the typed name in the picked category; true once the query is sent
local function Search(text)
  text = strtrim(text or "")
  local category, path = View.Picked(View.Categories(), tree)
  local query = View.Query(text, category)
  if not query then return false end
  local blocked = ns.TradeBlocked()
  if blocked then ns.Print(blocked) return false end
  if not C_AuctionHouse.IsThrottledMessageSystemReady() then
    ns.Print("The auction house is busy. Search again in a moment.")
    return false
  end
  search = { text = text, path = path, results = {}, waiting = true, query = query, base = View.BaseText(text) }
  if text ~= "" then ns.ItemSearch.Remember(ns.R().buySearches, text, RECENT) end
  page.box:SetText(text)
  page.box:ClearFocus()
  C_AuctionHouse.SendBrowseQuery(query)
  ns.RefreshUI()
  return true
end

-- A category picked or put back lists its items, with the typed name if any. With neither,
-- the page goes back to how it opened.
local function PickCategory(top, sub)
  View.Pick(tree, top, sub)
  local text = strtrim(page.box:GetText() or "")
  if text == "" and not View.Picked(View.Categories(), tree) then
    search = nil
  elseif Search(text) then
    return   -- it redraws
  end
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
    local results = C_AuctionHouse.GetBrowseResults() or {}
    if #results == 0 and search.base and not search.retried and C_AuctionHouse.IsThrottledMessageSystemReady() then
      -- nothing for the full name: search the base name, and View.Refresh keeps the full name's rows
      search.retried = true
      search.query.searchString = search.base
      C_AuctionHouse.SendBrowseQuery(search.query)
      return
    end
    search.results, search.waiting = results, false
  elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    if search.waiting or search.superseded then return end
    for _, result in ipairs(added or {}) do search.results[#search.results + 1] = result end
  elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" and search.waiting then
    search.waiting, search.failed = false, true
  end
  ns.ui.dirty = true
end

-- What the search looked for: Trade Goods › Cloth, "cloth", or "cloth" in Trade Goods › Cloth
local function Looked(s)
  local name = s.text ~= "" and ('"' .. s.text .. '"') or nil
  if name and s.path then return name .. " in " .. s.path end
  return name or s.path
end

-- The results' title: "Trade Goods › Cloth · 9 items · live"
local function HeaderText(rows)
  if not search then
    return View.Categories() and "Pick a category, or search by name." or "Search any item listed, by name."
  end
  if search.waiting then return Looked(search) .. " · searching..." end
  if search.failed then return "The auction house couldn't search. Try again." end
  return string.format("%s · %d item%s · live", Looked(search), #rows, #rows == 1 and "" or "s")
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
  for i = 1, plan.levels do rows[i].buyLevel = true end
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
  page.watch:SetText(ns.IsWatched(key) and "Stop watching" or "Watch")
end

-- The results column, x from the page's left, under the title bar
local function PlaceResults(x)
  page.middle:SetPoint("TOPLEFT", x, -ns.widgets.TITLE_BAR_H)
  page.middle:SetPoint("BOTTOMLEFT", x, 0)
end

-- The tree shows while the game's category list is loaded; the results take its place without
local function RefreshTree(categories)
  local t = page.tree
  local hasTree = categories ~= nil
  if t:IsShown() ~= hasTree then
    t:SetShown(hasTree)
    PlaceResults(hasTree and TREE_W or 0)
  end
  if not hasTree then return end
  t.data = View.TreeRows(categories, tree)
  t.offset = math.min(t.offset, math.max(0, #t.data - TREE_ROWS))
  for i, row in ipairs(t.rows) do
    local entry = t.data[i + t.offset]
    row.entry = entry
    row:SetShown(entry ~= nil)
    if entry then
      local color = (entry.selected or entry.open) and C.text or C.muted
      row.text:SetPoint("LEFT", TREE_TEXT_X + entry.depth * TREE_INDENT, 0)
      row.text:SetText(entry.name)
      ns.widgets.SetColor(row.text, color)
      -- ▾ on an open top-level category, ▸ on a closed one: the down arrow turned a quarter
      row.arrow:SetShown(entry.expands == true)
      row.arrow:SetRotation(entry.open and 0 or math.pi / 2)
      row.arrow:SetVertexColor(color[1], color[2], color[3])
      row.fill:SetShown(entry.selected)
      row.mark:SetShown(entry.selected)
    end
  end
  t.scrollBar:Sync(t.offset, #t.data - TREE_ROWS)
end

-- The recent searches, left to right in what the title bar has left; a name that doesn't fit
-- ends in an ellipsis, and those after it hide
local function RefreshRecent()
  local recent = ns.R().buySearches
  page.recentLabel:SetShown(#recent > 0)
  local room = page.recentArea:GetWidth() - page.recentLabel:GetStringWidth()
  for i, button in ipairs(page.recent) do
    local text = recent[i]
    room = room - RECENT_GAP
    button:SetShown(text ~= nil and room > 0)
    if text and room > 0 then
      button.search = text
      button.text:SetWidth(room)
      ns.widgets.FitText(button.text, text, "")
      local width = math.min(button.text:GetStringWidth(), room)
      button:SetWidth(width)
      room = room - width
    end
  end
end

function View.Refresh()
  if waitingKey and not (ns.scanState.running or ns.fullScanRunning) then
    -- after the scan that just ended has finished calling back
    C_Timer.After(0, function() if waitingKey then LoadListings(waitingKey) end end)
  end
  local rows = search and View.ResultRows(search.results) or {}
  if search and search.base then rows = View.Named(rows, search.text) end
  local entries = {}
  for _, row in ipairs(rows) do
    entries[#entries + 1] = {
      id = row.key,
      selected = row.key == selected,
      cells = { ns.ColorName(row.key), row.cheapest, View.WallCell(row.key), tostring(row.listed) },
    }
  end
  local categories = View.Categories()
  local empty
  if search and search.waiting then
    empty = "Searching..."
  elseif search and not search.failed then
    empty = search.text == "" and ("Nothing listed in " .. search.path .. ".") or ("Nothing listed matches " .. Looked(search) .. ".")
  else
    empty = ns.widgets.EmptyText("Search the auction house.", (categories and "Pick a category, or type" or "Type")
      .. " a name and press Enter. It finds every item listed, not only the items MarketWall has seen.")
  end
  page.results:SetData(entries, empty)
  page.header:SetTitle(HeaderText(rows))
  RefreshTree(categories)
  RefreshRecent()
  RefreshDetail()
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------

-- The title bar: the name box, the gold Search button, then the recent searches
local function BuildSearchBar(w)
  local bar = w.TitleBar(page, "Buy")
  page.box = w.MakeEdit(bar, 260)
  page.box:SetPoint("LEFT", bar.title, "RIGHT", 14, 0)
  page.box:SetScript("OnEnterPressed", function(self) Search(self:GetText()) end)
  w.SetPlaceholder(page.box, "Item name")
  local go = w.MakeButton(bar, "Search", 80, true)
  go:SetPoint("LEFT", page.box, "RIGHT", 6, 0)
  go:SetScript("OnClick", function() Search(page.box:GetText()) end)

  -- the recent searches, from the button to the page's right edge
  local area = CreateFrame("Frame", nil, bar)
  area:SetPoint("LEFT", go, "RIGHT", 14, 0)
  area:SetPoint("RIGHT", -14, 0)
  area:SetHeight(14)
  page.recentArea = area
  page.recentLabel = w.ColorText(area, "GameFontHighlightSmall", C.faint)
  page.recentLabel:SetPoint("LEFT")
  page.recentLabel:SetText("Recent:")
  page.recent = {}
  local previous = page.recentLabel
  for i = 1, RECENT do
    local button = CreateFrame("Button", nil, area)
    button:SetHeight(14)
    button:SetPoint("LEFT", previous, "RIGHT", RECENT_GAP, 0)
    button.text = w.ColorText(button, "GameFontHighlightSmall", C.muted)
    button.text:SetPoint("LEFT")
    button.text:SetWordWrap(false)
    button:SetScript("OnClick", function(self) Search(self.search) end)
    page.recent[i] = button
    previous = button
  end
end

-- The left column: the game's categories, a top-level one opening onto its subcategories
local function BuildTree(w)
  local t = CreateFrame("Frame", nil, page)
  t:SetPoint("TOPLEFT", 0, -w.TITLE_BAR_H)
  t:SetPoint("BOTTOMLEFT")
  t:SetWidth(TREE_W)
  w.Edge(t, "RIGHT")
  t.offset, t.data, t.rows = 0, {}, {}
  for i = 1, TREE_ROWS do
    local row = CreateFrame("Button", nil, t)
    row:SetHeight(TREE_ROW_H)
    row:SetPoint("TOPLEFT", 0, -TREE_TOP - (i - 1) * TREE_ROW_H)
    row:SetPoint("RIGHT", -(w.SCROLLBAR_W + 1), 0)
    row.fill = w.Fill(row, C.selected)
    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetPoint("TOPLEFT")
    row.mark:SetPoint("BOTTOMLEFT")
    row.mark:SetWidth(2)
    w.SetColor(row.mark, C.accent)
    w.Fill(row, C.hover, "HIGHLIGHT")
    row.text = w.ColorText(row, "GameFontHighlightSmall", C.muted)
    row.text:SetPoint("RIGHT", -6, 0)
    row.text:SetWordWrap(false)
    row.arrow = row:CreateTexture(nil, "ARTWORK")
    row.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    row.arrow:SetSize(10, 10)
    row.arrow:SetPoint("LEFT", 5, 0)
    row:SetScript("OnClick", function(self) PickCategory(self.entry.top, self.entry.sub) end)
    t.rows[i] = row
  end
  function t.Refresh() RefreshTree(View.Categories()) end
  t.scrollBar = w.CreateScrollBar(t, TREE_TOP)
  t.scrollBar:ClearAllPoints()   -- inside the column, right of the rows
  t.scrollBar:SetPoint("TOPRIGHT", -1, -TREE_TOP)
  t.scrollBar:SetPoint("BOTTOMRIGHT", -1, 0)
  t:EnableMouseWheel(true)
  t:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, math.min(#self.data - TREE_ROWS, self.offset - delta * 3))
    self:Refresh()
  end)
  page.tree = t
end

-- The middle column: what the search found, under its title
local function BuildResults(w)
  local m = CreateFrame("Frame", nil, page)
  m:SetWidth(RESULTS_W)
  w.Edge(m, "RIGHT")
  page.middle = m
  PlaceResults(TREE_W)
  page.header = w.PanelTitle(m)
  page.header:SetPoint("TOPLEFT", 12, -9)
  page.header:SetPoint("RIGHT", -8, 0)
  page.results = w.CreateList(m, RESULT_ROWS)
  page.results:SetPoint("TOPLEFT", 0, -COLUMN_TITLE_H)
  page.results:SetSize(RESULTS_W - w.SCROLLBAR_W - 1, w.ListHeight(RESULT_ROWS))
  page.results:SetColumns(RESULT_COLUMNS)
  page.results.empty:SetWidth(RESULTS_W - 20)
  page.results.onClick = function(entry) Select(entry.id) end
end

-- Buy N at most X each, and what that buys
local function BuildBuyLine(w, d)
  local label = w.ColorText(d, "GameFontHighlightSmall", C.muted)
  label:SetPoint("TOPLEFT", 12, -16)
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
  local atMost = w.ColorText(d, "GameFontHighlightSmall", C.muted)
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
  local each = w.ColorText(d, "GameFontHighlightSmall", C.muted)
  each:SetPoint("LEFT", page.max, "RIGHT", 6, 0)
  each:SetText("each")
  page.plan = w.MakeText(d, "GameFontHighlightSmall")
  page.plan:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -12)
  page.plan:SetPoint("RIGHT", -12, 0)
  page.plan:SetWordWrap(false)
end

-- The gold Buy, then Watch and Add to Shopping beside it
local function BuildButtons(w, d)
  page.buy = w.MakeButton(d, "Buy", 80, true)
  page.buy:SetPoint("BOTTOMLEFT", 12, 12)
  page.buy:SetScript("OnClick", function() View.Buy(selected, maxEach, shown.n) end)
  page.buy:SetMotionScriptsWhileDisabled(true)
  page.buy:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Buy", "Buys the cheapest units at or under Max each. The game quotes the price and you confirm; a quote over Max each cancels. Gear buys one auction a press. Listings older than two minutes are searched again first.")
  end)
  page.buy:SetScript("OnLeave", w.HideTip)
  page.watch = w.MakeButton(d, "Watch", 96)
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
end

-- The right column: the picked item's title line, its listings, and the Buy block at the bottom
local function BuildDetail(w)
  local r = CreateFrame("Frame", nil, page)
  r:SetPoint("TOPLEFT", page.middle, "TOPRIGHT")
  r:SetPoint("BOTTOMRIGHT")
  page.pick = w.MakeText(r, "GameFontDisable", "CENTER")
  page.pick:SetPoint("LEFT", 12, 0)
  page.pick:SetPoint("RIGHT", -12, 0)
  page.pick:SetText("Pick a result to see its live listings.")

  local d = CreateFrame("Frame", nil, r)
  d:SetAllPoints()
  page.detail = d
  page.title = w.MakeText(d, "GameFontHighlightSmall")
  page.title:SetPoint("TOPLEFT", 12, -9)
  page.title:SetPoint("RIGHT", -8, 0)
  page.title:SetWordWrap(false)
  page.listings = w.CreateList(d, LISTING_ROWS)
  page.listings:SetPoint("TOPLEFT", 0, -COLUMN_TITLE_H)
  page.listings:SetPoint("RIGHT", -w.SCROLLBAR_W, 0)
  page.listings:SetHeight(w.ListHeight(LISTING_ROWS))
  page.listings:SetColumns(LISTING_COLUMNS)
  page.listings.empty:SetWidth(RESULTS_W - 20)
  page.listings.onClick = function(entry)
    maxEach, maxEdited = entry.price, true
    page.max:ClearFocus()
    RefreshDetail()
  end
  page.hint = w.ColorText(d, "GameFontHighlightSmall", C.faint)
  page.hint:SetPoint("TOPLEFT", page.listings, "BOTTOMLEFT", 12, -4)

  local block = CreateFrame("Frame", nil, d)
  block:SetPoint("BOTTOMLEFT")
  block:SetPoint("BOTTOMRIGHT")
  block:SetHeight(BUY_BLOCK_H)
  w.Fill(block, C.bar)
  w.Edge(block, "TOP")
  BuildBuyLine(w, block)
  BuildButtons(w, block)
end

function View.Build(parent)
  local w = ns.widgets
  page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -ns.Window.PAGE_TOP)
  page:SetPoint("BOTTOMRIGHT")
  page.Refresh = View.Refresh
  BuildSearchBar(w)
  BuildTree(w)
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
