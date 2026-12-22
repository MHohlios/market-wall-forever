-- MarketWall: the Sell page.
-- Title bar: the item, what you have, keep and can sell, and at the right Quantity, Price each,
-- the duration and the gold Post button.
-- Cards under it: what you get after the cut, the deposit, against a vendor, and the status.
-- Left: any warnings, then your bags as an icon grid, grouped by the best outlet for each item
-- (SellBags.lua).
-- Right: the price history chart with its stats on one line, and under it the cheapest price
-- levels listed right now.
-- Prices and words come from SellPricing.lua.
local _, ns = ...
local P, PV, Outlet = ns.SellPricing, ns.PriceView, ns.Outlet
local ui = ns.ui
local C = ns.FLAT

local WARN, GREY = ns.COLOR.WARN, ns.COLOR.GREY
local NONE = GREY .. "—|r"
local DURATIONS = { { key = 1, label = "12h" }, { key = 2, label = "24h" }, { key = 3, label = "48h" } }

-- The page fills the window's page area: the title bar, the cards, then the two panels
local WIDTH, HEIGHT = ns.Window.PAGE_W, ns.Window.PAGE_H
local PAD, GAP = 14, 10
local FIELD_GAP = 14    -- between the title bar's fields
local MIN_SUB_W = 60    -- the sub line hides when a long name leaves it less
local CARDS_TOP, CARD_H = ns.widgets.TITLE_BAR_H + GAP, 60
local CARD_WIDTHS = { 150, 110, 210 }   -- the Status card takes the rest
local BODY_TOP = -(CARDS_TOP + CARD_H + GAP)
local BODY_HEIGHT = HEIGHT + BODY_TOP
local LEFT_WIDTH, RIGHT_X = 330, 331
local RIGHT_WIDTH = WIDTH - RIGHT_X
local WARNINGS_GAP = 4
-- The right panel, top to bottom: the Price history title, the chart's view, the Lowest listings
-- title, the listings and a hint under them
local TITLE_Y, VIEW_TOP, HINT_HEIGHT = -8, -24, 14
local CHART_HEIGHT, VIEW_HEIGHT = 130, 156   -- the view holds the chart, then its stats line
local LISTINGS_TOP = VIEW_TOP - VIEW_HEIGHT - 4
local LIST_TOP = LISTINGS_TOP - 18
local LIST_ROWS = 9   -- what fits between LIST_TOP and the hint at the panel's foot

local AUCTION_COLUMNS = {
  { "Price each", 130, nil, "Each price level listed right now, cheapest first. Click a row to set Price each to it." },
  { "Units", 80, "RIGHT", "Units listed at this price." },
  { "Running total", 110, "RIGHT", "Units listed at this price or cheaper." },
  { "", RIGHT_WIDTH - 16 - 320, "RIGHT", cellTip = true },
}

local page
local selectedID

-------------------------------------------------------------------------------
-- Data
-------------------------------------------------------------------------------

-- Sellable bag items, one entry per price key, so each random suffix is its own item:
-- { id = price key, location, count }
local function BagItems()
  local byKey, items = {}, {}
  for bag = 0, ns.LastBagIndex() do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID then
        local location = ItemLocation:CreateFromBagAndSlot(bag, slot)
        if C_AuctionHouse.IsSellItemValid(location, false) then
          local key = ns.PriceKey(info.hyperlink) or info.itemID
          local item = byKey[key]
          if not item then
            item = { id = key, location = location, count = 0 }
            byKey[key] = item
            items[#items + 1] = item
          end
          item.count = item.count + (info.stackCount or 1)
        end
      end
    end
  end
  return items
end

local function IsCommodity(location)
  return C_AuctionHouse.GetItemCommodityStatus(location) == Enum.ItemCommodityStatus.Commodity
end

local function Vendor(id)
  return C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(ns.BaseID(id)))
end

-- The game's deposit, which also teaches Outlet the rate it estimates deposits with elsewhere
local function Deposit(item, quantity)
  local duration = ns.Cfg("sellDuration")
  local deposit
  if IsCommodity(item.location) then
    deposit = C_AuctionHouse.CalculateCommodityDeposit(ns.BaseID(item.id), duration, quantity)
  else
    deposit = C_AuctionHouse.CalculateItemDeposit(item.location, duration, quantity)
  end
  if not deposit then return 0 end
  local vendor = Vendor(item.id)
  -- the neutral Auction House charges its own deposits, which say nothing about your faction's
  if vendor and not ns.neutralAH then Outlet.LearnDepositRate(duration, deposit, vendor * quantity) end
  return deposit
end

-------------------------------------------------------------------------------
-- Price each: one box, read as "1g 61s 5c", or a bare number as gold, as the old gold box did
-------------------------------------------------------------------------------

local function ReadPrice()
  local text = page.price:GetText()
  local gold = tonumber(text)
  local price = gold and math.floor(gold * 10000) or ns.ParseMoney(text)
  return price and price > 0 and price or nil
end

local function SetPrice(copper)
  page.price:SetText(copper and ns.MoneyText(ns.Round(copper)) or "")
end

-- A price set from a button or a listing row stays until the next item is picked
local function ChoosePrice(copper)
  page.priceEdited = true
  page.price:ClearFocus()
  SetPrice(copper)
end

-------------------------------------------------------------------------------
-- Posting
-------------------------------------------------------------------------------

local function ReadInputs()
  local price = ReadPrice()
  local quantity = tonumber(page.quantity:GetText())
  if not (page.item and price and quantity and quantity >= 1 and quantity <= page.maxQuantity) then
    return nil
  end
  return price, quantity
end

local function Totals(item, price, quantity)
  return P.Totals(price, quantity, Deposit(item, quantity), Vendor(item.id), ns.Cfg("ahCut"))
end

local function Warnings(item, price, quantity, totals)
  return P.Warnings({
    price = price,
    totals = totals or Totals(item, price, quantity),
    stats = ns.StatsFor(item.id),
    bait = ns.R().bait[item.id],
    outlet = item.values,  })
end

-- The cards' values, dashes without a price. The breakdown shows over the net card.
local function ShowAnswer(answer)
  page.net:SetText(answer and answer.net or NONE)
  page.deposit:SetText(answer and answer.deposit or NONE)
  page.versus:SetText(answer and answer.versus or NONE)
  page.breakdown = answer and answer.breakdown
end

-- Warnings sit above the bags, which give up the room they take
local function ShowWarnings(warnings)
  local height = 0
  if #warnings > 0 then
    page.warning:SetText(WARN .. "· " .. table.concat(warnings, "\n· ") .. "|r")
    height = page.warning:GetStringHeight() + 10
    page.warnings:SetHeight(height)
    height = height + WARNINGS_GAP
  end
  page.warnings:SetShown(#warnings > 0)
  page.bags:ClearAllPoints()
  page.bags:SetPoint("TOPLEFT", 0, BODY_TOP - height)
  page.bags:SetHeight(BODY_HEIGHT - height)
  page.grid:Fit(BODY_HEIGHT - height)
end

local function UpdateTotals()
  local price, quantity = ReadInputs()
  page.post:SetEnabled(price ~= nil and ns.CanTrade())
  page.post:SetText(quantity and ("Post " .. quantity) or "Post")
  if not price then
    ShowAnswer(nil)
    page.info:SetText(GREY .. "Enter a price and a quantity from 1 to " .. (page.maxQuantity or 0) .. ".|r")
    ShowWarnings({})
    return
  end
  local totals = Totals(page.item, price, quantity)
  ShowAnswer(P.Answer(totals, quantity, price, ns.Cfg("ahCut")))

  local info = P.InfoLine(price, page.start, P.Wall(page.item.id))
  if page.notes ~= "" then info = (info ~= "" and info .. "  " or "") .. page.notes end
  page.info:SetText(info)
  local warnings = Warnings(page.item, price, quantity, totals)
  -- shown with the warnings, but not one: posting a young item needs no confirmation
  local lowData = ns.LowDataText(ns.DaysOfData(page.item.id))
  if lowData then table.insert(warnings, 1, lowData) end
  ShowWarnings(warnings)
end

local function Post(confirmed)
  local price, quantity = ReadInputs()
  local item = page.item
  if not price or not ns.CanTrade() then return end
  if not confirmed then
    local reasons = P.AskFirst({
      price = price,
      stats = ns.StatsFor(item.id),
      bait = ns.R().bait[item.id],
      quantity = quantity,
      sellable = item.sellable,
      keep = item.rule and item.rule.keep,
    })
    if #reasons > 0 then
      StaticPopup_Show("MARKETWALL_CONFIRM_POST", table.concat(reasons, "\n"))
      return
    end
  end
  if not item.location:IsValid() or ns.PriceKey(C_Item.GetItemLink(item.location)) ~= item.id then
    ns.Print("Your bags changed. Pick the item again.")
    ns.RefreshUI()
    return
  end
  local duration = ns.Cfg("sellDuration")
  -- Both calls return true when the game wants a confirmation first; Blizzard's own sell
  -- frames hold the pending post and show that dialog.
  if IsCommodity(item.location) then
    if C_AuctionHouse.PostCommodity(item.location, duration, quantity, price) then
      local frame = AuctionHouseFrame and AuctionHouseFrame.CommoditiesSellFrame
      if frame and frame.CachePendingPost then frame:CachePendingPost(item.location, duration, quantity, price) end
    end
  else
    if C_AuctionHouse.PostItem(item.location, duration, quantity, nil, price) then
      local frame = AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame
      if frame and frame.CachePendingPost then frame:CachePendingPost(item.location, duration, quantity, nil, price) end
    end
  end
  ns.Print(string.format("Posting %d x %s at %s each.", quantity, ns.Name(item.id) or "item", ns.Money(price)))
  page.priceEdited, page.quantityEdited = false, false
end

StaticPopupDialogs["MARKETWALL_CONFIRM_POST"] = {
  text = "%s\n\nPost anyway?",
  button1 = YES,
  button2 = NO,
  OnAccept = function() Post(true) end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

-------------------------------------------------------------------------------
-- Refresh
-------------------------------------------------------------------------------

local function LoadListings(id, force)
  if ns.CanTrade() and not ns.scanState.running and not ns.fullScanRunning and (force or ns.ListingsStale(ns.ladders[id])) then
    ns.StartWatchScan({ id })
  end
end

local function Select(id)
  selectedID = id
  page.priceEdited, page.quantityEdited = false, false
  LoadListings(id)
  ns.RefreshUI()
end

-- A bag item's right-click menu: set or clear its keep rule, shared with the Shopping tab
local function KeepMenu(item)
  local S, w = ns.Shopping, ns.widgets
  local function SetRule(keep, restock)
    S.SetRule(item.id, keep, restock)
    ns.RefreshUI()
  end
  local function AskKeep(restock)
    local initial = item.rule and item.rule.keep ~= S.ALL and item.rule.keep or item.count
    w.Prompt("Keep how many " .. (ns.Name(item.id) or "of this item") .. ", counting your bags and bank?", tostring(initial), function(text)
      local keep = S.ParseKeep(text)
      if keep then SetRule(keep, restock) else ns.Print("Type a number, or All.") end
    end)
  end
  w.ShowMenu({
    { text = ns.ColorName(item.id) },
    { text = "Never sell (keep all)", onClick = function() SetRule(S.ALL, false) end },
    { text = "Keep...", onClick = function() AskKeep(false) end },
    { text = "Keep and restock...", onClick = function() AskKeep(true) end },
    { text = "Clear keep rule", disabled = item.rule == nil, onClick = function()
      S.Remove(item.id)
      ns.RefreshUI()
    end },
  })
end

local function RefreshAuctions(id)
  local held = ns.ladders[id]
  local price = ReadPrice()
  local rows = P.ListingRows(held and held.ladder, PV.LiveWall(id), ns.R().bait[id], price)
  local yours
  for i, row in ipairs(rows) do
    if price and row.price >= price then
      row.selected, yours = true, i
      break
    end
  end
  local more = #rows - LIST_ROWS
  -- where your price would sit stays in view, as the last row, when it is past the cheapest levels
  if yours and yours > LIST_ROWS then rows[LIST_ROWS] = rows[yours] end
  for i = #rows, LIST_ROWS + 1, -1 do rows[i] = nil end
  if more > 0 then
    page.rowHint:SetText(string.format("+ %d more price level%s  ·  click a row to price at it", more, more == 1 and "" or "s"))
  else
    page.rowHint:SetText(#rows > 0 and "Click a row to price at it." or "")
  end
  local empty
  if ns.scanState.running then
    empty = "Loading current auctions..."
  elseif held then
    empty = "Nothing listed right now."
  else
    empty = "No auctions loaded. Press the refresh button."
  end
  page.auctions:SetData(rows, empty)
  page.listingsTitle:SetTitle(held and ("Lowest listings · " .. held.total .. " units") or "Lowest listings")
  page.listingsAge:SetText(held and (GREY .. (held.kind == "scan" and "full scan, " or "live, ") .. ns.Ago(held.t) .. "|r") or "")
end

-- What the Status card's notes add after the info line: your sell price and break-even
local function Notes(id)
  local notes = {}
  local entry = ns.R().watch[id]
  if entry and entry.sell then notes[#notes + 1] = "your sell price " .. ns.Money(entry.sell) end
  local pos = ns.R().pos[id]
  if pos and pos.qty > 0 then
    notes[#notes + 1] = "break-even " .. ns.Money(math.ceil((pos.cost / pos.qty) / (1 - ns.Cfg("ahCut"))))
  end
  return table.concat(notes, "  ·  ")
end

-- The title bar: the item's icon and name after it, or the page's name with nothing picked
local function ShowTitle(item)
  local bar = page.bar
  bar.title:ClearAllPoints()
  bar.title:SetWidth(0)   -- unbounded, so the next name measures its full width
  page.slot:SetShown(item ~= nil)
  page.controls:SetShown(item ~= nil)
  if not item then
    bar.title:SetPoint("LEFT", PAD, 0)
    bar.title:SetText("Sell")
    bar.sub:SetText("")
    return
  end
  page.slot:SetItem(item)
  bar.title:SetPoint("LEFT", page.slot, "RIGHT", 8, 0)
  bar.title:SetText(ns.ColorName(item.id))
  -- a long name ends before Quantity, cut short, and the sub line gives way to it
  local left, right = page.slot:GetRight(), page.quantityLabel:GetLeft()
  local room = left and right and right - left - 8 - FIELD_GAP
  local width = room and math.min(bar.title:GetStringWidth(), room)
  if width then bar.title:SetWidth(width) end
  bar.sub:SetShown(not room or room - width >= MIN_SUB_W)
  local keep = item.rule and item.rule.keep
  bar.sub:SetText(P.SubLine(item.count, keep, keep and ns.Shopping.InBank(item.id) or 0, item.sellable))
end

local function RefreshSelected(item)
  page.item = item
  ShowTitle(item)
  page.cards:SetShown(item ~= nil)
  page.pick:SetShown(item == nil)
  page.view:SetShown(item ~= nil)
  if not item then
    page.view.id = nil   -- the item left the bags: drop its chart and stats with the listings
    ShowWarnings({})
    page.auctions:SetData({}, "Pick an item from your bags.")
    page.listingsTitle:SetTitle("Lowest listings")
    page.listingsAge:SetText("")
    page.rowHint:SetText("")
    return
  end
  local id = item.id
  local entry = ns.R().watch[id]

  page.notes = Notes(id)
  page.view:SetItem(id, nil, entry and entry.sell)

  page.maxQuantity = C_AuctionHouse.GetAvailablePostCount(item.location) or item.count
  page.start = P.StartingPrice(id)
  if not page.priceEdited and not page.price:HasFocus() then SetPrice(page.start and page.start.price) end
  -- starts at the units beyond the keep rule; posting more asks first
  if not page.quantityEdited and not page.quantity:HasFocus() then
    page.quantity:SetText(tostring(math.min(page.maxQuantity, item.sellable)))
  end
  page.durations:Select(ns.Cfg("sellDuration"))
  UpdateTotals()
  RefreshAuctions(id)
end

function ns.RefreshSell()
  if not page then return end
  local valuesOf, current = Outlet.Game(), nil
  local items = BagItems()
  for _, item in ipairs(items) do
    if item.id == selectedID then current = item end
    item.values = valuesOf(item.id, Deposit(item, 1))
    item.rule = ns.R().shopping[item.id]
    item.sellable = ns.Shopping.Sellable(item.id, item.count)
  end
  page.grid:SetGroups(P.Groups(items), selectedID)
  page.refresh:SetEnabled(ns.CanTrade() and current ~= nil)
  if not current then selectedID = nil end
  RefreshSelected(current)
end

-- Open the Sell page with an item from the bags selected
function ns.ShowSell(id)
  ui.Show("sell")
  for _, item in ipairs(BagItems()) do
    if item.id == id then
      Select(id)
      return
    end
  end
  ns.Print("You have no " .. (ns.Name(id) or "such item") .. " in your bags to sell.")
end

-------------------------------------------------------------------------------
-- Widgets
-------------------------------------------------------------------------------

local function Panel(parent, x, y, width, height)
  local f = CreateFrame("Frame", nil, parent)
  f:SetPoint("TOPLEFT", x, y)
  f:SetSize(width, height)
  return f
end

local function Label(parent, text)
  local label = ns.widgets.ColorText(parent, "GameFontHighlightSmall", C.muted)
  label:SetText(text)
  return label
end

local function Tip(frame, title, body)
  frame:SetScript("OnEnter", function(self) ns.widgets.ShowTip(self, title, body) end)
  frame:SetScript("OnLeave", ns.widgets.HideTip)
end

-------------------------------------------------------------------------------
-- Layout
-------------------------------------------------------------------------------

-- The title bar's controls, right to left: Post, the duration, Price each and Quantity. They
-- sit on page.controls, which hides with nothing picked.
local function BuildPostControls(w, bar)
  local c = CreateFrame("Frame", nil, bar)
  c:SetAllPoints()
  page.controls = c

  page.post = w.MakeButton(c, "Post", 76, true)
  bar:AddRight(page.post)
  page.post:SetScript("OnClick", function() Post(false) end)

  page.durations = w.MakeSwitch(c, DURATIONS, function(duration)
    MarketWallDB.cfg.sellDuration = duration
    ns.Mobs.Invalidate()   -- the duration prices the deposits in mob values and disenchant deals
    ns.DisenchantDepositsChanged()
    ns.RefreshUI()
  end)
  bar:AddRight(page.durations, GAP)

  page.price = w.MakeEdit(c, 84)
  page.price:SetJustifyH("RIGHT")
  page.price:SetScript("OnTextChanged", function(_, userInput)
    if userInput then page.priceEdited = true end
    if page.item then
      UpdateTotals()
      RefreshAuctions(page.item.id)
    end
  end)
  page.price:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  bar:AddRight(page.price, FIELD_GAP)
  bar:AddRight(Label(c, "Price each"))

  local max = w.MakeButton(c, "Max", 36)
  bar:AddRight(max, FIELD_GAP)
  max:SetScript("OnClick", function()
    page.quantityEdited = false
    page.quantity:ClearFocus()
    ns.RefreshUI()
  end)
  page.quantity = w.MakeEdit(c, 40)
  page.quantity:SetNumeric(true)
  page.quantity:SetJustifyH("RIGHT")
  page.quantity:SetScript("OnTextChanged", function(_, userInput)
    if userInput then page.quantityEdited = true end
    if page.item then UpdateTotals() end
  end)
  page.quantity:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  bar:AddRight(page.quantity, 4)
  page.quantityLabel = Label(c, "Quantity")
  bar:AddRight(page.quantityLabel)
  bar.sub:SetPoint("RIGHT", page.quantityLabel, "LEFT", -FIELD_GAP, 0)   -- a long sub line gives way
end

local function BuildTitleBar(w)
  local bar = w.TitleBar(page, "Sell")
  page.bar = bar
  page.slot = ns.SellBags.ItemSlot(bar, 26)
  page.slot:SetPoint("LEFT", PAD, 0)
  BuildPostControls(w, bar)
end

-- A card: its name, then its value under it in font, wrapping within the card
local CARD_PAD = 9
local function Card(w, parent, x, width, name, font)
  local card = Panel(parent, x, 0, width, CARD_H)
  w.Fill(card, C.bar)
  w.Border(card, C.line)
  card:EnableMouse(true)   -- for its tooltip
  local label = w.ColorText(card, "GameFontHighlightSmall", C.dim)
  label:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD + 1)
  label:SetText(name)
  card.value = w.ColorText(card, font, C.text)
  card.value:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD - 14)
  card.value:SetPoint("BOTTOMRIGHT", -CARD_PAD, CARD_PAD - 4)
  card.value:SetJustifyV("TOP")
  return card
end

-- What you get after the cut, the deposit, against a vendor, and the status line
local function BuildCards(w)
  local cards = Panel(page, PAD, -CARDS_TOP, WIDTH - 2 * PAD, CARD_H)
  page.cards = cards
  local x = 0
  local net = Card(w, cards, x, CARD_WIDTHS[1], "You get after cut", "GameFontNormalLarge")
  page.net = net.value
  net:SetScript("OnEnter", function(self)
    if page.breakdown then w.ShowTip(self, "You get after cut", page.breakdown) end
  end)
  net:SetScript("OnLeave", w.HideTip)
  x = x + CARD_WIDTHS[1] + GAP
  local deposit = Card(w, cards, x, CARD_WIDTHS[2], "Deposit", "GameFontNormalLarge")
  page.deposit = deposit.value
  Tip(deposit, "Deposit", "Counted here as a cost, the worst case. The game refunds the deposit when the auction sells, and keeps it if the auction expires or you cancel it.")
  x = x + CARD_WIDTHS[2] + GAP
  page.versus = Card(w, cards, x, CARD_WIDTHS[3], "Vendor instead", "GameFontHighlightSmall").value
  x = x + CARD_WIDTHS[3] + GAP
  local status = Card(w, cards, x, WIDTH - 2 * PAD - x, "Status", "GameFontHighlightSmall")
  page.info = status.value

  local useWall = w.MakeButton(status, "Use wall", 64)
  useWall:SetHeight(18)
  useWall:SetPoint("TOPRIGHT", -5, -5)
  useWall:SetScript("OnClick", function()
    if page.item then ChoosePrice(P.Wall(page.item.id)) end
    ns.RefreshUI()
  end)
  Tip(useWall, "Use wall", "Sets Price each to the wall: the lowest price level with real supply behind it.")

  page.pick = w.ColorText(page, "GameFontHighlight", C.faint, "CENTER")
  page.pick:SetPoint("TOPLEFT", 0, -CARDS_TOP - CARD_H / 2 + 6)
  page.pick:SetPoint("RIGHT")
  page.pick:SetText("Pick an item from your bags below to price it and post it.")
end

-- Above the bags; ShowWarnings sizes it to its lines
local function BuildWarnings(w)
  page.warnings = Panel(page, 0, BODY_TOP, LEFT_WIDTH, 0)
  page.warnings:Hide()
  w.Fill(page.warnings, C.bar)
  local bar = page.warnings:CreateTexture(nil, "BORDER")
  bar:SetColorTexture(1, 0.69, 0.34, 0.8)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("BOTTOMLEFT")
  bar:SetWidth(3)
  page.warning = w.MakeText(page.warnings, "GameFontHighlightSmall")
  page.warning:SetPoint("TOPLEFT", 12, -5)
  page.warning:SetWidth(LEFT_WIDTH - 20)
  page.warning:SetSpacing(2)
end

local function PanelTitle(w, parent, text, y)
  local title = w.PanelTitle(parent)
  title:SetPoint("TOPLEFT", 12, y)
  title:SetTitle(text)
  return title
end

local function BuildListings(w)
  local r = Panel(page, RIGHT_X, BODY_TOP, RIGHT_WIDTH, BODY_HEIGHT)
  page.listings = r

  PanelTitle(w, r, "Price history", TITLE_Y)
  local function BesideTitle(switch) switch:SetPoint("TOPRIGHT", r, "TOPRIGHT", -12, TITLE_Y + 4) end
  page.view = PV.CreateView(r, {
    width = RIGHT_WIDTH - 20, chartHeight = CHART_HEIGHT, ranges = true, placeRanges = BesideTitle, statsLine = true,
  })
  page.view:SetPoint("TOPLEFT", 8, VIEW_TOP)

  local top = LISTINGS_TOP
  page.listingsTitle = PanelTitle(w, r, "Lowest listings", top - 4)
  local refresh = w.MakeButton(r, "", 26)
  page.refresh = refresh
  refresh:SetHeight(18)
  refresh:SetPoint("TOPRIGHT", -12, top)
  local icon = refresh:CreateTexture(nil, "OVERLAY")
  icon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
  icon:SetSize(14, 14)
  icon:SetPoint("CENTER")
  refresh:SetScript("OnClick", function()
    if selectedID then LoadListings(selectedID, true) end
  end)
  refresh:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Refresh listings", "Loads the auctions listed for this item right now, so the lowest listing and the wall are live.")
  end)
  refresh:SetScript("OnLeave", w.HideTip)
  page.listingsAge = w.MakeText(r, "GameFontHighlightSmall", "RIGHT")
  page.listingsAge:SetPoint("RIGHT", refresh, "LEFT", -6, 0)

  page.auctions = w.CreateList(r, LIST_ROWS)
  page.auctions:SetPoint("TOPLEFT", 0, LIST_TOP)
  page.auctions:SetSize(RIGHT_WIDTH, w.ListHeight(LIST_ROWS))
  page.auctions:SetColumns(AUCTION_COLUMNS)
  page.auctions.empty:SetWidth(RIGHT_WIDTH - 20)
  page.auctions.onClick = function(entry)
    ChoosePrice(entry.price)
    ns.RefreshUI()
  end
  page.rowHint = w.ColorText(r, "GameFontHighlightSmall", C.faint)
  page.rowHint:SetPoint("TOPLEFT", 12, LIST_TOP - 2 - w.ListHeight(LIST_ROWS))
  page.rowHint:SetSize(RIGHT_WIDTH - 24, HINT_HEIGHT - 2)
end

function ns.BuildSellPage(parent)
  local w = ns.widgets
  page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -ns.Window.PAGE_TOP)
  page:SetPoint("BOTTOMRIGHT")

  BuildTitleBar(w)
  BuildCards(w)
  BuildWarnings(w)
  local bags = Panel(page, 0, BODY_TOP, LEFT_WIDTH, BODY_HEIGHT)
  page.bags = bags
  page.grid = ns.SellBags.Grid(bags, LEFT_WIDTH, Select, KeepMenu)
  local divider = page:CreateTexture(nil, "BORDER")
  divider:SetPoint("TOPLEFT", LEFT_WIDTH, BODY_TOP)
  divider:SetPoint("BOTTOMLEFT", LEFT_WIDTH, 0)
  divider:SetWidth(1)
  w.SetColor(divider, C.line)
  BuildListings(w)

  -- bags change after posting, selling or looting; the main frame redraws when dirty
  page:RegisterEvent("BAG_UPDATE_DELAYED")
  page:RegisterEvent("AUCTION_HOUSE_AUCTION_CREATED")
  page:SetScript("OnEvent", function() ui.dirty = true end)
  return page
end
