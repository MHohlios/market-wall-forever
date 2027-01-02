-- MarketWall: its own auction house window. A header with the scan buttons, a rail of pages
-- in groups, a status line, and the switch to and from the game's auction house window.
local _, ns = ...
local C = ns.FLAT

local Win = {}
ns.Window = Win

local WIDTH, HEIGHT, HEADER_H, FOOTER_H, RAIL_W = 1000, 620, 40, 25, 170
local GROUP_H, ENTRY_H = 22, 24
-- The pages were laid out under the old Market tab's tabs and status line, ending about this
-- far down, so they sit this much higher in the window and start right under its header.
-- A redrawn page fills the page area instead, starting PAGE_TOP down the frame it is built on.
local PAGE_SHIFT = 46
Win.PAGE_TOP = PAGE_SHIFT
Win.PAGE_W, Win.PAGE_H = WIDTH - RAIL_W, HEIGHT - HEADER_H - FOOTER_H
local RED = { 0.878, 0.376, 0.353, 1 }   -- the Shopping badge: items short

-- The game's window, remembered once picked: MarketWallDB.ahWindow is GAME, or nil for ours
local GAME = "blizzard"

-- The rail, top to bottom: each group's title and its pages by ui.Show key. Settings sits at
-- the bottom, over the switch to the game's window.
Win.RAIL = {
  { title = "Buy", pages = { { key = "buy", label = "Search" }, { key = "shopping", label = "Shopping" } } },
  { title = "Sell", pages = { { key = "sell", label = "Sell" }, { key = "disenchant", label = "Disenchant" } } },
  { title = "Find", pages = { { key = "watch", label = "Watchlist" }, { key = "snipes", label = "Snipes" }, { key = "dips", label = "Dips" }, { key = "bait", label = "Bait" } } },
  { title = "Make", pages = { { key = "crafting", label = "Crafting" } } },
}
Win.RAIL_BOTTOM = { key = "settings", label = "Settings" }

-------------------------------------------------------------------------------
-- What the window shows
-------------------------------------------------------------------------------

-- The rail's badges: the snipes the Snipes page lists, and the Shopping items still short.
-- A badge at 0 hides.
function Win.Badges()
  local short = 0
  for _, plan in ipairs(ns.Shopping.Plans()) do
    if plan.toBuy > 0 then short = short + 1 end
  end
  return { snipes = #ns.PassingSnipes(), shopping = short }
end

-- 41230 as "41,230"
local function Thousands(n)
  return (tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

-- Items with a price history, counted again only when a full scan lands or the realm changes
local counted = {}
local function PriceCount(r)
  if counted.r ~= r or counted.at ~= r.lastFull then
    local n = 0
    for _ in pairs(r.newest) do n = n + 1 end
    counted = { r = r, at = r.lastFull, n = n }
  end
  return counted.n
end

-- The header's note: "Full scan 12 min ago · 41,230 prices"
function Win.ScanNote()
  local r = ns.R()
  return "Full scan " .. ns.Ago(r.lastFull) .. " · " .. Thousands(PriceCount(r)) .. " prices"
end

-------------------------------------------------------------------------------
-- Switching between this window and the game's
-------------------------------------------------------------------------------

-- Hiding the game's window closes the auction house (its OnHide calls
-- C_AuctionHouse.CloseAuctionHouse), so while ours shows it stays shown, parked: invisible and
-- shrunk to a speck that catches no clicks. Its own dialogs and pending posts keep working.
local PARKED_SCALE = 0.001
local parkedFrom   -- the game window's scale and alpha before it was parked

local function Park()
  local game = AuctionHouseFrame
  if parkedFrom or not game then return end
  parkedFrom = { scale = game:GetScale(), alpha = game:GetAlpha() }
  game:SetScale(PARKED_SCALE)
  game:SetAlpha(0)
end

-- The game places its panels in offsets divided by their scale, so one placed while parked
-- sits far off screen: place it again at its own scale
local function Unpark()
  local game = AuctionHouseFrame
  if not parkedFrom or not game then return end
  game:SetScale(parkedFrom.scale)
  game:SetAlpha(parkedFrom.alpha)
  parkedFrom = nil
  if UpdateUIPanelPositions then UpdateUIPanelPositions(game) end
end

local handingOver   -- set while ours hides for the game's window, which keeps the auction house open

local function ShowWindow()
  Park()
  ns.ui.frame:Show()
end

function Win.ShowOurs()
  MarketWallDB.ahWindow = nil
  ShowWindow()
end

-- While the game's window is the one in use, goes back to ours and answers true: the way back
-- for /mw and the minimap button, should the game's window show no MarketWall button.
function Win.SwitchBack()
  if not ns.ahOpen or ns.ui.frame:IsShown() then return false end
  Win.ShowOurs()
  return true
end

function Win.ShowGame()
  MarketWallDB.ahWindow = GAME
  handingOver = true
  ns.ui.frame:Hide()
  handingOver = false
  Unpark()
end

-- Switches to the game's window with name in its search box, for the player's own Search and
-- Buyout there. Its SearchBar:SetSearchText sets only the box's text. The bar hides on the Sell
-- and Auctions tabs and clears as it shows again, so it is filled only while shown; answers
-- whether it was.
function Win.ShowGameSearch(name)
  Win.ShowGame()
  local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
  if not (bar and bar:IsShown()) then return false end
  bar:SetSearchText(name)
  return true
end

-- The title bar's strip left of the game window's close button is free: its title container
-- spans the bar but draws only the centred title. The game puts the close button, title
-- container and portrait at frame level 500 and up (PortraitFrameBaseTemplate and
-- UIPanelCloseButtonNoScripts, Blizzard_SharedXML), so a default-level child sits under them.
local function AddSwitchButton(game)
  local button = CreateFrame("Button", "MarketWallSwitchButton", game, "UIPanelButtonTemplate")
  button:SetSize(96, 20)
  button:SetText("MarketWall")
  button:SetFrameLevel(game.CloseButton:GetFrameLevel() + 1)
  button:SetPoint("RIGHT", game.CloseButton, "LEFT", -4, 0)
  button:SetScript("OnClick", Win.ShowOurs)
end

-- The game's window gets a MarketWall button to switch back, and is parked again whenever it
-- shows while ours is the one in use. Once per session, after it loads.
local hooked
local function HookGameWindow()
  local game = AuctionHouseFrame
  if hooked or not game then return end
  hooked = true
  AddSwitchButton(game)   -- first, so nothing below can keep it from showing
  if game.HookScript then
    game:HookScript("OnShow", function()
      if MarketWallDB.ahWindow ~= GAME then Park() end
    end)
    game:HookScript("OnHide", Unpark)   -- so the game places it at its own scale next time
  end
  -- Right-clicking a bag item hands it to the game's sell frame, which locks it; while parked,
  -- take it back and open it on MarketWall's Sell page instead
  if game.SetPostItem and game.ClearPostItem then
    hooksecurefunc(game, "SetPostItem", function(self, location)
      if not parkedFrom or not C_AuctionHouse.IsSellItemValid(location, false) then return end
      self:ClearPostItem()
      local link = C_Item.GetItemLink(location)
      ns.ShowSell(link and ns.PriceKey(link) or C_Item.GetItemID(location))
    end)
  end
end

-- The game's window loads with the first auction house of a session, maybe after the event:
-- wait for it while the auction house stays open, then hook it and show the window used last
local function AwaitGameWindow()
  if not ns.ahOpen then return end
  if not AuctionHouseFrame then
    C_Timer.After(0.2, AwaitGameWindow)
    return
  end
  HookGameWindow()
  if MarketWallDB.ahWindow == GAME then Win.ShowGame() else Park() end
end

-- The auction house opened: the window used last. Ours shows at once, even when the game's
-- never loads; the game's shows once it has.
function Win.Open()
  if MarketWallDB.ahWindow ~= GAME or not AuctionHouseFrame then ShowWindow() end
  AwaitGameWindow()
end

-- Walking away closes the auction house; ours goes with it
local closer = CreateFrame("Frame")
closer:RegisterEvent("AUCTION_HOUSE_CLOSED")
closer:SetScript("OnEvent", function()
  if ns.ui.frame then ns.ui.frame:Hide() end
end)

-------------------------------------------------------------------------------
-- Building it
-------------------------------------------------------------------------------
local w = ns.widgets

local function SavePosition(f)
  local point, _, relativePoint, x, y = f:GetPoint()
  MarketWallDB.windowPos = { point, relativePoint, x, y }
end

-- A kit button whose tip shows while it is disabled too, as the Full scan cooldown's does
local function HeaderButton(parent, text, width, primary)
  local button = w.MakeButton(parent, text, width, primary)
  button:SetMotionScriptsWhileDisabled(true)
  return button
end

local function BuildScanButtons(header)
  local ui = ns.ui
  ui.fullButton = HeaderButton(header, "Full scan", 116, true)
  ui.fullButton:SetPoint("RIGHT", header.gold, "LEFT", -16, 0)
  ui.fullButton:SetScript("OnClick", function() ns.StartFullScan() end)
  ui.fullButton:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Full scan", "Records the wall price of every item and looks for snipes and dips. The game allows one every 15 minutes.", "Last full scan: " .. ns.Ago(ns.R().lastFull))
  end)
  ui.fullButton:SetScript("OnLeave", w.HideTip)
  ui.scanButton = HeaderButton(header, "Scan watchlist", 100)
  ui.scanButton:SetPoint("RIGHT", ui.fullButton, "LEFT", -6, 0)
  ui.scanButton:SetScript("OnClick", function() ns.StartWatchScan() end)
  ui.scanButton:SetScript("OnEnter", function(self)
    w.ShowTip(self, "Scan watchlist", "Refreshes live listings for the items on your watchlist. Takes a few seconds and has no cooldown.")
  end)
  ui.scanButton:SetScript("OnLeave", w.HideTip)
end

-- Title, last full scan, scan buttons, gold and close; dragging it moves the window
local function BuildHeader(f)
  local header = CreateFrame("Frame", nil, f)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  header:SetHeight(HEADER_H)
  w.Fill(header, C.rail)
  local line = header:CreateTexture(nil, "BORDER")
  line:SetPoint("BOTTOMLEFT")
  line:SetPoint("BOTTOMRIGHT")
  line:SetHeight(1)
  w.SetColor(line, C.line)
  header:EnableMouse(true)
  header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart", function() f:StartMoving() end)
  header:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    SavePosition(f)
  end)

  local title = w.ColorText(header, "GameFontNormal", C.accent)
  title:SetPoint("LEFT", 12, 0)
  title:SetText("MarketWall")
  local close = CreateFrame("Button", nil, header)
  close:SetSize(24, 24)
  close:SetPoint("RIGHT", -8, 0)
  close.text = w.ColorText(close, "GameFontNormalLarge", C.muted, "CENTER")
  close.text:SetPoint("CENTER")
  close.text:SetText("×")
  w.Fill(close, C.hover, "HIGHLIGHT")
  close:SetScript("OnClick", function() f:Hide() end)
  header.gold = w.ColorText(header, "GameFontHighlightSmall", C.muted, "RIGHT")
  header.gold:SetPoint("RIGHT", close, "LEFT", -12, 0)
  BuildScanButtons(header)
  header.note = w.ColorText(header, "GameFontHighlightSmall", C.muted)
  header.note:SetPoint("LEFT", title, "RIGHT", 12, 0)
  header.note:SetPoint("RIGHT", ns.ui.scanButton, "LEFT", -12, 0)
  header.note:SetWordWrap(false)
  return header
end

local function Badge(entry, fill, textColor)
  local badge = CreateFrame("Frame", nil, entry)
  badge:SetHeight(14)
  badge:SetPoint("RIGHT", -10, 0)
  w.Fill(badge, fill)
  badge.text = w.ColorText(badge, "GameFontHighlightSmall", textColor, "CENTER")
  badge.text:SetPoint("CENTER")
  function badge:SetCount(n)
    self.text:SetText(n)
    self:SetWidth(math.max(18, self.text:GetStringWidth() + 10))
    self:SetShown(n > 0)
  end
  badge:Hide()
  return badge
end

-- One rail entry, y below the rail's top, or above its bottom when y is negative
local function RailEntry(rail, label, y, onClick)
  local entry = CreateFrame("Button", nil, rail)
  entry:SetHeight(ENTRY_H)
  local point = y >= 0 and "TOP" or "BOTTOM"
  entry:SetPoint(point .. "LEFT", 0, -y)
  entry:SetPoint(point .. "RIGHT", -1, -y)
  w.Fill(entry, C.hover, "HIGHLIGHT")
  entry.on = w.Fill(entry, C.selected)
  entry.mark = entry:CreateTexture(nil, "ARTWORK")
  entry.mark:SetPoint("TOPLEFT")
  entry.mark:SetPoint("BOTTOMLEFT")
  entry.mark:SetWidth(2)
  w.SetColor(entry.mark, C.accent)
  entry.text = w.ColorText(entry, "GameFontHighlightSmall", C.muted)
  entry.text:SetPoint("LEFT", 12, 0)
  entry.text:SetText(label)
  entry:SetScript("OnClick", onClick)
  return entry
end

local function BuildRail(f)
  local ui = ns.ui
  local rail = CreateFrame("Frame", nil, f)
  rail:SetPoint("TOPLEFT", 0, -HEADER_H)
  rail:SetPoint("BOTTOMLEFT", 0, FOOTER_H)
  rail:SetWidth(RAIL_W)
  w.Fill(rail, C.rail)
  local edge = rail:CreateTexture(nil, "BORDER")
  edge:SetPoint("TOPRIGHT")
  edge:SetPoint("BOTTOMRIGHT")
  edge:SetWidth(1)
  w.SetColor(edge, C.line)

  local entries, y = {}, 4
  local function Add(page, at)
    entries[page.key] = RailEntry(rail, page.label, at, function() ui.Show(page.key) end)
  end
  for _, group in ipairs(Win.RAIL) do
    local title = w.ColorText(rail, "GameFontDisableSmall", C.faint)
    title:SetPoint("TOPLEFT", 12, -y - 8)
    title:SetText(group.title:upper())
    y = y + GROUP_H
    for _, page in ipairs(group.pages) do
      Add(page, y)
      y = y + ENTRY_H
    end
  end
  local game = RailEntry(rail, "|TInterface\\Buttons\\UI-SpellbookIcon-PrevPage-Up:14:14|t Blizzard AH", -4, Win.ShowGame)
  w.SetColor(game.text, C.faint)
  Add(Win.RAIL_BOTTOM, -4 - ENTRY_H)
  local divider = rail:CreateTexture(nil, "BORDER")
  divider:SetPoint("BOTTOMLEFT", 0, 4 + 2 * ENTRY_H)
  divider:SetPoint("BOTTOMRIGHT", -1, 4 + 2 * ENTRY_H)
  divider:SetHeight(1)
  w.SetColor(divider, C.line)

  entries.snipes.badge = Badge(entries.snipes, C.accent, C.rail)
  entries.shopping.badge = Badge(entries.shopping, RED, C.text)
  return entries
end

-- The status line, its progress bar behind it, and the neutral auction house's note at the right
local function BuildFooter(f)
  local ui = ns.ui
  local footer = CreateFrame("Frame", nil, f)
  footer:SetPoint("BOTTOMLEFT")
  footer:SetPoint("BOTTOMRIGHT")
  footer:SetHeight(FOOTER_H)
  w.Fill(footer, C.rail)
  local line = footer:CreateTexture(nil, "BORDER")
  line:SetPoint("TOPLEFT")
  line:SetPoint("TOPRIGHT")
  line:SetHeight(1)
  w.SetColor(line, C.line)
  ui.bar = CreateFrame("StatusBar", nil, footer)
  ui.bar:SetPoint("LEFT", 6, 0)
  ui.bar:SetPoint("RIGHT", -6, 0)
  ui.bar:SetHeight(14)
  ui.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  ui.bar:SetStatusBarColor(0.96, 0.77, 0.09, 0.35)
  ui.bar:SetMinMaxValues(0, 1)
  ui.bar:Hide()
  ui.status = ns.widgets.MakeText(footer, "GameFontHighlightSmall", "LEFT")
  ui.status:SetPoint("LEFT", 12, 0)
  ui.status:SetWordWrap(false)
  ui.neutralNote = ns.widgets.MakeText(footer, "GameFontHighlightSmall", "RIGHT")
  ui.neutralNote:SetPoint("RIGHT", -12, 0)
  ui.neutralNote:SetWordWrap(false)
  ui.neutralNote:Hide()
end

-- The window, hidden; returns it and the frame the pages go on
local window
function Win.Build()
  local f = CreateFrame("Frame", "MarketWallFrame", UIParent)
  window = f
  f:SetSize(WIDTH, HEIGHT)
  local pos = MarketWallDB.windowPos
  if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint("CENTER") end
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:Hide()
  table.insert(UISpecialFrames, "MarketWallFrame")   -- Escape closes it, and with it the auction house
  w.Fill(f, C.page)
  w.Border(f, C.border)
  f.header = BuildHeader(f)
  f.rail = BuildRail(f)
  BuildFooter(f)
  -- × and Escape close the auction house; handing over to the game's window keeps it open
  f:SetScript("OnHide", function()
    if ns.ahOpen and not handingOver and C_AuctionHouse then C_AuctionHouse.CloseAuctionHouse() end
  end)

  local stage = CreateFrame("Frame", nil, f)
  stage:SetPoint("TOPLEFT", RAIL_W, -HEADER_H + PAGE_SHIFT)
  stage:SetPoint("BOTTOMRIGHT", 0, FOOTER_H)
  return f, stage
end

-- The rail shows view's page selected; an item page keeps the list it came from selected
function Win.Select(view)
  if not window then return end
  local selected = view == "item" and ns.ui.lastList or view
  for key, entry in pairs(window.rail) do
    local on = key == selected
    entry.on:SetShown(on)
    entry.mark:SetShown(on)
    w.SetColor(entry.text, on and C.text or C.muted)
  end
end

-- Header note and gold, kept current by the window's tick
function Win.RefreshHeader()
  if not window then return end
  window.header.note:SetText(Win.ScanNote())
  window.header.gold:SetText(ns.Money(GetMoney()))
end

-- The badges, recounted with each redraw: after a scan, a threshold change, a Shopping change
-- or a bag update, not on every tick
function Win.RefreshBadges()
  if not window then return end
  for key, count in pairs(Win.Badges()) do window.rail[key].badge:SetCount(count) end
end
