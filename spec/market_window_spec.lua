local addon = require("spec.helpers.addon")

-- Tracks Show and Hide the way the game does, so a test can ask which window is on screen. A
-- window also runs OnShow and OnHide on a change; the pages inside skip theirs.
local function Showable(frame, window)
  frame = frame or { scripts = {} }
  frame.shown = false
  function frame:Show()
    if self.shown then return end
    self.shown = true
    if window and self.scripts.OnShow then self.scripts.OnShow(self) end
  end
  function frame:Hide()
    if not self.shown then return end
    self.shown = false
    if window and self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function frame:SetShown(shown) if shown then self:Show() else self:Hide() end end
  function frame:IsShown() return self.shown end
  return frame
end

-- The game's auction house window: hiding it closes the auction house, as its OnHide does
local function GameWindow()
  local game = Showable(nil, true)
  game.scale, game.alpha = 1, 1
  -- Its close button sits at frame level 510 (UIPanelCloseButtonNoScripts)
  game.CloseButton = { GetFrameLevel = function() return 510 end }
  function game:GetScale() return self.scale end
  function game:SetScale(scale) self.scale = scale end
  function game:GetAlpha() return self.alpha end
  function game:SetAlpha(alpha) self.alpha = alpha end
  function game:HookScript(name, hook)
    local original = self.scripts[name]
    self.scripts[name] = function(...)
      if original then original(...) end
      hook(...)
    end
  end
  return game
end

describe("MarketWall's auction house window", function()
  local ns, fire, closes, game, named

  local function Window() return ns.ui.frame end
  local function GameVisible() return game:IsShown() and game.scale == 1 and game.alpha == 1 end
  local function OpenAuctionHouse()
    fire("AUCTION_HOUSE_SHOW")
    game:Show()   -- the game shows its window after the event
  end

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    ns.MaybeAutoScan = function() end   -- not under test
    ns.StartWatchScan = function() end   -- an item page's live listings
    closes = 0
    named = {}
    game = GameWindow()
    _G.AuctionHouseFrame = game
    _G.C_AuctionHouse = { CloseAuctionHouse = function()
      closes = closes + 1
      fire("AUCTION_HOUSE_CLOSED")
    end }
    _G.UIParent, _G.UISpecialFrames, _G.GetMoney = {}, {}, function() return 0 end
    _G.GetItemCount = function() return 0 end   -- an item page's "you have"

    -- Building the window needs frames whose Create* methods return more frames
    local plainFrame = CreateFrame
    local function NewPageFrame(kind, name, ...)
      local frame = Showable(plainFrame(kind, name, ...), name == "MarketWallFrame")
      if name then named[name] = frame end
      frame.level = 1
      function frame:SetFrameLevel(level) self.level = level end
      function frame:GetFrameLevel() return self.level end
      for _, method in ipairs({ "CreateTexture", "CreateFontString" }) do
        frame[method] = function() return NewPageFrame() end
      end
      return frame
    end
    _G.CreateFrame = NewPageFrame
  end)

  after_each(function()
    _G.AuctionHouseFrame, _G.C_AuctionHouse, _G.UIParent, _G.UISpecialFrames, _G.GetMoney = nil, nil, nil, nil, nil
    _G.GetItemCount = nil
  end)

  describe("its rail", function()
    it("groups the pages as Buy, Sell, Find and Make, with Settings at the bottom", function()
      local groups = {}
      for _, group in ipairs(ns.Window.RAIL) do
        local keys = {}
        for _, page in ipairs(group.pages) do keys[#keys + 1] = page.key end
        groups[#groups + 1] = { group.title, keys }
      end
      assert.same({
        { "Buy", { "buy", "shopping" } },
        { "Sell", { "sell", "disenchant" } },
        { "Find", { "watch", "snipes", "dips", "bait" } },
        { "Make", { "crafting" } },
      }, groups)
      assert.equal("settings", ns.Window.RAIL_BOTTOM.key)
    end)

    it("opens each page by its key", function()
      OpenAuctionHouse()
      ns.RefreshUI = function() end   -- drawing each page is not under test
      for key, entry in pairs(Window().rail) do
        entry.scripts.OnClick(entry)
        assert.equal(key, ns.ui.view)
      end
    end)

    it("keeps the list an item page came from selected, and leads back to it", function()
      OpenAuctionHouse()
      local snipes = Window().rail.snipes
      snipes.scripts.OnClick(snipes)
      ns.ui.ShowItem(2589)
      assert.equal("item", ns.ui.view)
      assert.is_true(snipes.on.shown)
      snipes.scripts.OnClick(snipes)
      assert.equal("snipes", ns.ui.view)
    end)
  end)

  describe("its badges", function()
    local have

    before_each(function()
      have = {}
      _G.GetItemCount = function(id) return have[id] or 0 end
      -- three snipes that pass the thresholds, and one too small to
      local snipe = { total = 100, profit = 10 ^ 6, discount = 1 }
      ns.snipes = { snipe, snipe, snipe, { total = 100, profit = 0, discount = 1 } }
    end)

    after_each(function() _G.GetItemCount = nil end)

    it("count the Snipes page's snipes and the Shopping items still short", function()
      local list = ns.R().shopping
      list[1] = { keep = 5, restock = true, added = 1 }    -- short 5
      list[2] = { keep = 2, restock = true, added = 2 }    -- stocked
      list[3] = { keep = 9, restock = false, added = 3 }   -- kept, never bought
      have[2] = 2
      assert.same({ snipes = 3, shopping = 1 }, ns.Window.Badges())
    end)

    it("hide when their count drops to 0", function()
      ns.R().shopping[1] = { keep = 5, restock = true, added = 1 }
      OpenAuctionHouse()
      local rail = Window().rail
      assert.same({ true, true }, { rail.snipes.badge.shown, rail.shopping.badge.shown })

      ns.snipes = {}
      have[1] = 5
      ns.RefreshUI()
      assert.same({ false, false }, { rail.snipes.badge.shown, rail.shopping.badge.shown })
    end)
  end)

  describe("opening with the auction house", function()
    it("shows MarketWall's window, with the game's hidden but still open", function()
      OpenAuctionHouse()
      assert.is_true(Window():IsShown())
      assert.is_true(game:IsShown())
      assert.is_false(GameVisible())
      assert.equal(0, closes)
    end)

    it("shows the game's window when it was used last", function()
      MarketWallDB.ahWindow = "blizzard"
      OpenAuctionHouse()
      assert.is_false(Window():IsShown())
      assert.is_true(GameVisible())
    end)

    it("remembers each switch for the next visit", function()
      OpenAuctionHouse()
      local blizzard = ns.Window.ShowGame
      blizzard()
      assert.is_true(GameVisible())
      assert.is_false(Window():IsShown())
      assert.equal(0, closes)   -- handing over keeps the auction house open
      fire("AUCTION_HOUSE_CLOSED")
      game:Hide()

      OpenAuctionHouse()
      assert.is_true(GameVisible())
      ns.Window.ShowOurs()
      assert.is_true(Window():IsShown())
      assert.is_false(GameVisible())
      fire("AUCTION_HOUSE_CLOSED")
      game:Hide()

      OpenAuctionHouse()
      assert.is_true(Window():IsShown())
      assert.is_false(GameVisible())
    end)

    describe("before the game's window loads", function()
      local later

      before_each(function()
        later = nil
        _G.C_Timer = { After = function(_, fn) later = fn end }
        _G.AuctionHouseFrame = nil
      end)

      after_each(function() _G.C_Timer = nil end)

      it("shows MarketWall's window at once, and parks the game's once it loads", function()
        fire("AUCTION_HOUSE_SHOW")
        assert.is_true(Window():IsShown())
        _G.AuctionHouseFrame = game
        game:Show()
        later()
        assert.is_false(GameVisible())
        assert.is_true(Window():IsShown())
      end)

      it("hands over to the game's window once it loads, when it was used last", function()
        MarketWallDB.ahWindow = "blizzard"
        fire("AUCTION_HOUSE_SHOW")
        _G.AuctionHouseFrame = game
        game:Show()
        later()
        assert.is_true(GameVisible())
        assert.is_false(Window():IsShown())
      end)

      it("stops waiting once the auction house closes", function()
        fire("AUCTION_HOUSE_SHOW")
        local waiting = later
        later = nil
        fire("AUCTION_HOUSE_CLOSED")
        waiting()
        assert.is_nil(later)
      end)
    end)
  end)

  describe("switching back from the game's window", function()
    local searched

    -- The minimap button's left click, or its right click for a mouse button name given
    local function ClickMinimapButton(mouse)
      _G.Minimap = { GetWidth = function() return 140 end }
      _G.GameTooltip = { Hide = function() end }
      ns.InitMinimapButton()
      local button = named.MarketWallMinimapButton
      button.scripts.OnClick(button, mouse or "LeftButton")
    end

    before_each(function()
      searched = 0
      ns.ToggleSearch = function() searched = searched + 1 end
      MarketWallDB.ahWindow = "blizzard"
      OpenAuctionHouse()
      assert.is_true(GameVisible())
    end)

    after_each(function() _G.Minimap, _G.GameTooltip = nil, nil end)

    it("puts a MarketWall button on the game's window, above its close button", function()
      local button = named.MarketWallSwitchButton
      assert.is_true(button.level > game.CloseButton:GetFrameLevel())
      assert.equal(game, button.parent)
    end)

    it("shows MarketWall's window, remembered, when its button is clicked", function()
      local button = named.MarketWallSwitchButton
      button.scripts.OnClick(button)
      assert.is_true(Window():IsShown())
      assert.is_false(GameVisible())
      assert.is_nil(MarketWallDB.ahWindow)
    end)

    it("shows MarketWall's window, remembered, for /mw with nothing after it", function()
      SlashCmdList.MARKETWALL("")
      assert.is_true(Window():IsShown())
      assert.is_false(GameVisible())
      assert.is_nil(MarketWallDB.ahWindow)
    end)

    it("shows MarketWall's window, remembered, for a click on the minimap button", function()
      ClickMinimapButton()
      assert.is_true(Window():IsShown())
      assert.is_false(GameVisible())
      assert.is_nil(MarketWallDB.ahWindow)
      assert.equal(0, searched)
    end)

    it("leaves /mw's help and the minimap button's search alone while MarketWall's window shows", function()
      ns.Window.ShowOurs()
      local printed, realPrint = {}, print
      _G.print = function(text) printed[#printed + 1] = text end
      SlashCmdList.MARKETWALL("")
      _G.print = realPrint
      assert.is_true(#printed > 0)
      ClickMinimapButton()
      assert.equal(1, searched)
    end)

    it("leaves /mw's other commands alone", function()
      local scanned
      ns.StartWatchScan = function() scanned = true end
      SlashCmdList.MARKETWALL("scan")
      assert.is_true(scanned)
      assert.is_true(GameVisible())
    end)

    it("does nothing away from the auction house", function()
      fire("AUCTION_HOUSE_CLOSED")
      assert.is_false(ns.Window.SwitchBack())
      ClickMinimapButton()
      assert.equal(1, searched)
    end)
  end)

  describe("handing a bid over", function()
    local searched
    before_each(function()
      searched = nil
      game.SearchBar = Showable()
      game.SearchBar:Show()
      function game.SearchBar.SetSearchText(_, text) searched = text end
    end)

    it("shows the game's window with the name in its search box, the auction house still open", function()
      OpenAuctionHouse()
      assert.is_true(ns.Window.ShowGameSearch("Wizard Oil"))
      assert.is_true(GameVisible())
      assert.is_false(Window():IsShown())
      assert.equal(0, closes)
      assert.equal("Wizard Oil", searched)
    end)

    -- the game hides its search bar on the Sell and Auctions tabs, and clears it as it shows again
    it("leaves the search box alone when the game's window is on another tab", function()
      game.SearchBar:Hide()
      OpenAuctionHouse()
      assert.is_false(ns.Window.ShowGameSearch("Wizard Oil"))
      assert.is_true(GameVisible())
      assert.is_nil(searched)
    end)
  end)

  describe("the parked game window", function()
    it("is placed again at its own scale when shown, as the game placed it while parked", function()
      local placed
      _G.UpdateUIPanelPositions = function(frame) placed = { frame, frame.scale } end
      OpenAuctionHouse()
      ns.Window.ShowGame()
      assert.same({ game, 1 }, placed)
      _G.UpdateUIPanelPositions = nil
    end)

    it("leaves the auction house at its own scale, for the game to place it next time", function()
      OpenAuctionHouse()
      fire("AUCTION_HOUSE_CLOSED")
      game:Hide()
      assert.same({ 1, 1 }, { game.scale, game.alpha })
    end)

    it("hands a right-clicked bag item to MarketWall's Sell page instead of its own", function()
      local cleared, sold
      game.SetPostItem = function() end
      game.ClearPostItem = function() cleared = true end
      ns.ShowSell = function(key) sold = key end
      _G.hooksecurefunc = function(object, name, hook)
        local original = object[name]
        object[name] = function(...) original(...) hook(...) end
      end
      _G.C_Item = { GetItemLink = function() return "|Hitem:2589::::::::|h" end, GetItemID = function() return 2589 end }
      _G.C_AuctionHouse.IsSellItemValid = function() return true end
      ns.PriceKey = function() return 2589 end
      OpenAuctionHouse()
      game:SetPostItem({})
      assert.same({ true, 2589 }, { cleared, sold })

      cleared, sold = nil, nil
      ns.Window.ShowGame()
      game:SetPostItem({})
      assert.same({}, { cleared, sold })   -- the game's own window takes it as usual
      _G.C_Item = nil
    end)
  end)

  describe("closing", function()
    before_each(OpenAuctionHouse)

    it("closes the auction house on × or Escape", function()
      Window():Hide()
      assert.equal(1, closes)
      assert.is_false(ns.ahOpen)
    end)

    it("hides the window when walking away", function()
      fire("AUCTION_HOUSE_CLOSED")
      assert.is_false(Window():IsShown())
      assert.equal(0, closes)
    end)
  end)

  describe("ui.Show", function()
    before_each(OpenAuctionHouse)

    it("opens MarketWall's window first while the game's is in use", function()
      ns.Window.ShowGame()
      ns.ui.Show("dips")
      assert.is_true(Window():IsShown())
      assert.is_false(GameVisible())
      assert.equal("dips", ns.ui.view)
      assert.is_true(ns.ui.bars.dips:IsShown())
    end)

    it("leaves the window closed away from the auction house", function()
      fire("AUCTION_HOUSE_CLOSED")
      ns.ui.Show("settings")
      assert.is_false(Window():IsShown())
      assert.equal("settings", ns.ui.view)
    end)
  end)

  describe("lists with nothing to show", function()
    local function EmptyOf(view)
      ns.ui.Show(view)
      return addon.Plain(ns.ui.list.emptyText)
    end

    before_each(OpenAuctionHouse)

    it("invite a first watchlist item", function()
      assert.equal("Your watchlist is empty.\nAdd items you buy or sell often, and MarketWall tells you when to buy and when to sell.",
        EmptyOf("watch"))
    end)

    it("ask for a full scan before there is one", function()
      assert.equal("Run a full scan to look for listings priced under the wall.", EmptyOf("snipes"))
      assert.equal("Run a full scan. Dips compare today's wall price with each item's own history.", EmptyOf("dips"))
      assert.equal("Run a full scan to look for gear listed under its disenchant value.", EmptyOf("disenchant"))
    end)

    it("say a full scan this session found none", function()
      ns.lastFullScan = time()
      assert.equal("No snipes in the last full scan.", EmptyOf("snipes"))
      assert.equal("No dips in the last full scan.", EmptyOf("dips"))
      assert.equal("No disenchant deals in the last full scan.", EmptyOf("disenchant"))
    end)

    it("say a full scan from an earlier session is not loaded", function()
      ns.R().lastFull = time() - 7200
      assert.equal("Results are from this session only.\nRun a full scan to refresh the list. Last full scan: 2h ago.",
        EmptyOf("snipes"))
    end)
  end)

  describe("a list's title bar", function()
    local function SubOf(view)
      local sub, shown = ns.ui.bars[view].sub, nil
      function sub.SetText(_, text) shown = text end
      ns.ui.Show(view)
      return addon.Plain(shown)
    end

    before_each(OpenAuctionHouse)

    it("counts the deals shown out of the last scan's, with the Enchanting skill on Disenchant", function()
      _G.C_Item = {}
      ns.EnchantingSkill = function() return 300 end
      ns.disenchants = {
        { id = 1, price = 10000, value = 20000, profit = 10000, pct = 1.0, odds = "classic table", skill = 1 },
        { id = 2, price = 10000, value = 13000, profit = 3000, pct = 0.3, odds = "classic table", skill = 1 },
      }
      assert.equal("1 of 2 deals · Enchanting 300", SubOf("disenchant"))
      _G.C_Item = nil
    end)

    it("counts the watchlist's items to buy, and says nothing of an empty watchlist", function()
      assert.equal("", SubOf("watch"))
      ns.R().watch[1], ns.R().watch[2] = { cur = {} }, { cur = {} }
      ns.WatchStatus = function(id) return id == 1 and "buy" or "normal" end
      assert.equal("1 of 2 to buy", SubOf("watch"))
    end)

    it("counts the snipes and dips that pass the thresholds out of the last scan's", function()
      ns.snipes = { { id = 1, units = 1, discount = 0.5, days = 9 }, { id = 2, units = 1, discount = 0.5, days = 9 } }
      ns.PassesSnipe = function(snipe) return snipe.id == 1 end
      assert.equal("1 of 2 under their wall", SubOf("snipes"))
      ns.dips = { { id = 1, under = 0.3, total = 9, days = 9 } }
      ns.PassesDip = function() return true end
      assert.equal("1 of 1 under their normal price", SubOf("dips"))
    end)
  end)

  describe("an item's page", function()
    before_each(OpenAuctionHouse)

    it("names the page it came from on its back button", function()
      local back = ns.ui.item.back
      function back.SetText(self, text) self.text = text end
      ns.ui.Show("snipes")
      ns.ui.ShowItem(2589)
      assert.equal("< Snipes", back.text)
      ns.ui.Show("watch")
      ns.ui.ShowItem(2589)
      assert.equal("< Watchlist", back.text)
    end)

    it("counts the units under your buy price and what they cost", function()
      local ladder = { { p = 30, q = 15 }, { p = 40, q = 5 }, { p = 100, q = 200 } }
      assert.equal("20 units under your buy price · " .. ns.Money(650), ns.ui.UnderBuyLine({ ladder = ladder, kind = "item" }, 50))
      assert.equal("1 unit under your buy price · " .. ns.Money(30), ns.ui.UnderBuyLine({ ladder = { { p = 30, q = 1 } }, kind = "item" }, 50))
      assert.equal("Nothing is listed under your buy price.", ns.ui.UnderBuyLine({ ladder = ladder, kind = "item" }, 20))
      assert.equal("From the last full scan. Refresh first.", addon.Plain(ns.ui.UnderBuyLine({ ladder = ladder, kind = "scan" }, 50)))
    end)
  end)

  describe("the watchlist's Add row", function()
    local printed

    local function Type(text)
      local box = ns.ui.addBox
      box.text = text
      function box:GetText() return self.text end
      function box:SetText(value) self.text = value end
    end

    before_each(function()
      OpenAuctionHouse()
      ns.ui.Show("watch")
      printed = nil
      ns.Print = function(text) printed = text end
    end)

    it("shows only on the watchlist", function()
      assert.is_true(ns.ui.footer:IsShown())
      ns.ui.Show("snipes")
      assert.is_false(ns.ui.footer:IsShown())
    end)

    it("opens the typed item's page on Enter and clears the box", function()
      ns.R().names[2589] = "Linen Cloth"
      Type("linen cloth")
      ns.ui.addBox.scripts.OnEnterPressed(ns.ui.addBox)
      assert.same({ "item", 2589, "" }, { ns.ui.view, ns.ui.itemID, ns.ui.addBox.text })
    end)

    it("keeps the text and says so when no item matches", function()
      Type("no such item")
      ns.ui.addBox.scripts.OnEnterPressed(ns.ui.addBox)
      assert.same({ "watch", "no such item" }, { ns.ui.view, ns.ui.addBox.text })
      assert.truthy(printed)
    end)
  end)

  describe("/mw timing", function()
    local lines, step, kb
    local collectgarbage = _G.collectgarbage

    -- the next frame starts, printing the lines timed in this one
    local function NextFrame()
      local timer = ns.ui.timingFrame
      if timer.scripts.OnUpdate then timer.scripts.OnUpdate(timer, 0) end
    end

    before_each(function()
      lines, step, kb = {}, 0, 0
      local clock = 0
      _G.debugprofilestop = function()
        clock = clock + step
        return clock
      end
      _G.collectgarbage = function()   -- each reading of Lua's memory finds 40 KB more
        kb = kb + 40
        return kb
      end
      OpenAuctionHouse()
      ns.Print = function(text) lines[#lines + 1] = text end
    end)

    after_each(function() _G.debugprofilestop, _G.collectgarbage = nil, collectgarbage end)

    it("is off until toggled, and toggles back off", function()
      assert.is_nil(MarketWallDB.timing)
      SlashCmdList.MARKETWALL("timing")
      assert.is_true(MarketWallDB.timing)
      SlashCmdList.MARKETWALL("timing")
      assert.is_nil(MarketWallDB.timing)
    end)

    it("prints nothing while off", function()
      step = 50
      ns.ui.Show("snipes")
      ns.RefreshUI()
      NextFrame()
      assert.same({}, lines)
    end)

    it("prints one line for each page switch while on, with its memory, on the next frame", function()
      MarketWallDB.timing = true
      step = 2.5
      ns.ui.Show("snipes")
      assert.same({}, lines)
      NextFrame()
      assert.same({ "Timing: snipes page shown in 2.5 ms, 40 KB, next frame after 5.0 ms" }, lines)
      NextFrame()   -- once
      assert.equal(1, #lines)
    end)

    it("prints every action timed in one frame", function()
      MarketWallDB.timing = true
      step = 2.5
      ns.ui.Show("snipes")
      ns.ui.Show("dips")
      NextFrame()
      assert.same({ "Timing: snipes page shown in 2.5 ms, 40 KB, next frame after 10.0 ms",
        "Timing: dips page shown in 2.5 ms, 40 KB, next frame after 5.0 ms" }, lines)
    end)

    it("keeps printing after a switch that failed", function()
      MarketWallDB.timing = true
      step = 2.5
      local select = ns.Window.Select
      ns.Window.Select = function() error("broken page") end
      assert.has_error(function() ns.ui.Show("snipes") end, "broken page")
      ns.Window.Select = select
      ns.ui.Show("dips")
      NextFrame()
      assert.same({ "Timing: dips page shown in 2.5 ms, 40 KB, next frame after 5.0 ms" }, lines)
    end)

    it("prints a redraw outside a switch only when it takes over 10 ms", function()
      MarketWallDB.timing = true
      ns.ui.Show("dips")
      NextFrame()
      lines = {}
      step = 10
      ns.RefreshUI()
      NextFrame()
      assert.same({}, lines)
      step = 12.34
      ns.RefreshUI()
      NextFrame()
      assert.same({ "Timing: dips page redrawn in 12.3 ms, 40 KB, next frame after 24.7 ms" }, lines)
    end)  end)
end)
