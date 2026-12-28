local addon = require("spec.helpers.addon")

-- Random-suffix gear shares one item ID across suffixes; each suffix is priced on its own
local CLOAK = 15011
local BEAR, MONKEY = "15011:-12", "15011:1027"
local BEAR_LINK = "|cff1eff00|Hitem:15011::::::-12:1310740096:60:::::::::|h[Cutthroat's Cloak of the Bear]|h|r"
local MONKEY_LINK = "|cff1eff00|Hitem:15011::::::1027:0:60:::::::::|h[Cutthroat's Cloak of the Monkey]|h|r"
local PLAIN_LINK = "|cffffffff|Hitem:2589::::::::60:::::::::|h[Linen Cloth]|h|r"

describe("price keys", function()
  local ns = addon.Load()

  it("is the plain item ID for an item without a random suffix", function()
    assert.equal(2589, ns.PriceKey(PLAIN_LINK))
    assert.equal(2589, ns.PriceKey("item:2589"))
    assert.equal(2589, ns.PriceKey("item:2589:0:0:0:0:0:0:0"))
  end)

  it("adds the suffix, negative or positive, for random-suffix gear", function()
    assert.equal(BEAR, ns.PriceKey(BEAR_LINK))
    assert.equal(MONKEY, ns.PriceKey(MONKEY_LINK))
  end)

  it("reads the suffix from the 7th field only, not an enchant or a gem", function()
    assert.equal(CLOAK, ns.PriceKey("item:15011:1888:0:0:0:0:0:0:60"))
    assert.equal(CLOAK, ns.PriceKey("item:15011::5::::"))
  end)

  it("is nil for anything that is not an item", function()
    assert.is_nil(ns.PriceKey(nil))
    assert.is_nil(ns.PriceKey("Cutthroat's Cloak"))
    assert.is_nil(ns.PriceKey("|Hspell:133|h[Fireball]|h"))
  end)

  it("gives game APIs the item ID, or an item string that reads back as the same key", function()
    assert.equal(CLOAK, ns.BaseID(BEAR))
    assert.equal(2589, ns.BaseID(2589))
    assert.equal(2589, ns.ItemArg(2589))
    assert.equal(BEAR, ns.PriceKey(ns.ItemArg(BEAR)))
  end)

  it("searches a suffix with its own item key", function()
    _G.C_AuctionHouse = { MakeItemKey = function(id, level, suffix) return { id, level, suffix } end }
    finally(function() _G.C_AuctionHouse = nil end)
    assert.same({ CLOAK, nil, -12 }, ns.SearchKey(BEAR))
    assert.same({ 2589 }, ns.SearchKey(2589))
  end)

  it("sorts item IDs and suffix keys together", function()
    local keys = { MONKEY, 20000, BEAR, CLOAK, 2589 }
    table.sort(keys, ns.KeyLess)
    assert.same({ 2589, CLOAK, BEAR, MONKEY, 20000 }, keys)
  end)
end)

describe("a full scan with random-suffix gear", function()
  local ARMOR = 4
  local ns, auctions, cloakCached, loadsUntilCached

  before_each(function()
    local fire
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    -- { name, link, quantity, buyout, itemID }
    auctions = {
      { "Cutthroat's Cloak of the Bear", BEAR_LINK, 1, 5000, CLOAK },
      { "Cutthroat's Cloak of the Bear", BEAR_LINK, 1, 5200, CLOAK },
      { "Cutthroat's Cloak of the Monkey", MONKEY_LINK, 1, 900, CLOAK },
      { "Linen Cloth", PLAIN_LINK, 20, 2000, 2589 },
    }
    cloakCached, loadsUntilCached = true, nil
    _G.C_Item = {
      GetItemInfoInstant = function(id) return id, "", "", "", 0, id == CLOAK and ARMOR or 7 end,
      GetItemInfo = function() end,
      -- the cloak's data arrives once the scan has asked for it loadsUntilCached times
      RequestLoadItemDataByID = function()
        if loadsUntilCached then
          loadsUntilCached = loadsUntilCached - 1
          cloakCached = loadsUntilCached <= 0
        end
      end,
    }
    _G.C_AuctionHouse = {
      GetNumReplicateItems = function() return #auctions end,
      GetReplicateItemInfo = function(i)
        local a = auctions[i + 1]
        return a[1], nil, a[3], nil, nil, nil, nil, nil, nil, a[4], nil, nil, nil, nil, nil, nil, a[5]
      end,
      GetReplicateItemLink = function(i)
        local a = auctions[i + 1]
        if a[5] ~= CLOAK or cloakCached then return a[2] end
      end,
    }
    _G.GetTime = os.time
  end)

  after_each(function()
    _G.C_Item, _G.C_AuctionHouse, _G.C_Timer, _G.GetTime = nil, nil, nil, nil
  end)

  -- Runs a full scan to the end, every ticker at once
  local function Scan()
    local tickers = {}
    _G.C_Timer = { NewTicker = function(_, fn)
      local ticker = { Cancel = function(self) self.cancelled = true end }
      tickers[#tickers + 1] = { ticker = ticker, fn = fn }
      return ticker
    end }
    ns.fullScanRunning = true
    ns.OnReplicateReady()
    local i = 1
    while tickers[i] do
      while not tickers[i].ticker.cancelled do tickers[i].fn() end
      i = i + 1
    end
  end

  it("records each suffix under its own key, apart from the other", function()
    Scan()
    local r = ns.R()
    assert.equal(5000, ns.LatestWall(BEAR))
    assert.equal(900, ns.LatestWall(MONKEY))
    assert.is_nil(r.newest[CLOAK])
    assert.equal("Cutthroat's Cloak of the Bear", r.names[BEAR])
    assert.equal("Cutthroat's Cloak of the Monkey", r.names[MONKEY])
  end)

  it("shows each suffix's tooltip from the link seen for it, with the suffix's stats", function()
    Scan()
    local tooltip = { SetHyperlink = function(self, link) self.link = link end }
    ns.SetTooltipItem(tooltip, MONKEY)
    assert.equal(MONKEY_LINK, tooltip.link)
  end)

  it("shows a suffix's tooltip from a scanned link without the suffix, matched by name", function()
    local bearAuction = "|cff1eff00|Hitem:15011::::::::60::::1:1234:::::|h[Cutthroat's Cloak of the Bear]|h|r"
    auctions = { { "Cutthroat's Cloak of the Bear", bearAuction, 1, 5000, CLOAK } }
    Scan()
    local key = "15011:14301"   -- as the auction house's item key names it on the Buy page
    ns.R().names[key] = "Cutthroat's Cloak of the Bear"
    local tooltip = { SetHyperlink = function(self, link) self.link = link end }
    ns.SetTooltipItem(tooltip, key)
    assert.equal(bearAuction, tooltip.link)
  end)

  it("keys an item without a suffix by its plain item ID, as before", function()
    Scan()
    assert.equal(100, ns.LatestWall(2589))
    assert.equal("Linen Cloth", ns.R().names[2589])
    assert.is_nil(ns.R().newest["2589"])
  end)

  it("waits for uncached gear's links, then still keeps its suffixes apart", function()
    cloakCached, loadsUntilCached = false, 3   -- the first pass asks once per cloak auction
    Scan()
    assert.equal(5000, ns.LatestWall(BEAR))
    assert.equal(900, ns.LatestWall(MONKEY))
    assert.is_nil(ns.R().newest[CLOAK])
  end)

  it("leaves out gear whose link never loads, rather than mixing its suffixes", function()
    cloakCached = false
    Scan()
    assert.is_nil(ns.R().newest[CLOAK])
    assert.is_nil(ns.R().newest[BEAR])
    assert.equal(100, ns.LatestWall(2589))
  end)
end)

describe("a live search for one suffix", function()
  local ns, fire, sent, rows

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    ns.ahOpen = true
    _G.GetTime = function() return 0 end
    sent = nil
    -- as if the server answers a suffix's search with every suffix of the item
    rows = {
      { auctionID = 1, buyoutAmount = 900, quantity = 1, itemLink = MONKEY_LINK },
      { auctionID = 2, buyoutAmount = 5000, quantity = 2, itemLink = BEAR_LINK },
      { auctionID = 3, buyoutAmount = 5100, quantity = 1, itemKey = { itemID = CLOAK, itemSuffix = -12 } },
      { auctionID = 4, buyoutAmount = 700, quantity = 1, itemKey = { itemID = CLOAK, itemSuffix = 0 } },
    }
    _G.C_AuctionHouse = {
      MakeItemKey = function(id, _, suffix) return { itemID = id, itemSuffix = suffix } end,
      GetItemKeyInfo = function() return {} end,
      IsThrottledMessageSystemReady = function() return true end,
      SendSearchQuery = function(key) sent = key end,
      HasSearchResults = function() return true end,
      HasFullItemSearchResults = function() return true end,
      GetItemSearchResultsQuantity = function() return #rows end,
      GetNumItemSearchResults = function() return #rows end,
      GetItemSearchResultInfo = function(_, i) return rows[i] end,
    }
    _G.C_Item = { GetItemMaxStackSizeByID = function() return 1 end }
  end)

  after_each(function()
    _G.C_AuctionHouse, _G.C_Item, _G.GetTime = nil, nil, nil
  end)

  it("asks for that suffix and records only its rows", function()
    ns.SearchNow(BEAR)
    assert.same({ itemID = CLOAK, itemSuffix = -12 }, sent)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK, itemSuffix = -12 })
    assert.same({ { p = 5000, q = 2 }, { p = 5100, q = 1 } }, ns.ladders[BEAR].ladder)
    assert.is_nil(ns.R().newest[CLOAK])
    assert.is_nil(ns.R().newest[MONKEY])
  end)

  it("waits through another suffix's result for its own", function()
    ns.SearchNow(BEAR)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK, itemSuffix = 1027 })
    assert.is_true(ns.scanState.running)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK, itemSuffix = -12 })
    assert.same({ { p = 5000, q = 2 }, { p = 5100, q = 1 } }, ns.ladders[BEAR].ladder)
  end)

  it("takes a result whose item key lost the suffix, keeping only that suffix's rows", function()
    ns.SearchNow(BEAR)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK, itemSuffix = 0 })
    assert.same({ { p = 5000, q = 2 }, { p = 5100, q = 1 } }, ns.ladders[BEAR].ladder)
  end)

  it("goes by a row's item key over a link that doesn't carry the suffix", function()
    local plainCloak = "|cff1eff00|Hitem:15011::::::::60:::::::::|h[Cutthroat's Cloak of the Bear]|h|r"
    rows = {
      { auctionID = 1, buyoutAmount = 5000, quantity = 1, itemLink = plainCloak, itemKey = { itemID = CLOAK, itemSuffix = -12 } },
      { auctionID = 2, buyoutAmount = 900, quantity = 1, itemLink = plainCloak, itemKey = { itemID = CLOAK, itemSuffix = 1027 } },
    }
    ns.SearchNow(BEAR)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK, itemSuffix = -12 })
    assert.same({ { p = 5000, q = 1 } }, ns.ladders[BEAR].ladder)
  end)

  it("shows the suffix's tooltip from a result row's link, which carries its stats", function()
    local bearRow = "|cff1eff00|Hitem:15011::::::::60::::1:1234:::::|h[Cutthroat's Cloak of the Bear]|h|r"
    rows = { { auctionID = 1, buyoutAmount = 5000, quantity = 1, itemLink = bearRow, itemKey = { itemID = CLOAK, itemSuffix = -12 } } }
    local tooltip = {
      SetItemKey = function(self) self.shown = "item key" end,
      SetHyperlink = function(self, link) self.shown = link end,
    }
    ns.SetTooltipItem(tooltip, BEAR)
    assert.equal("item key", tooltip.shown)   -- not seen yet: the auction house's group tooltip
    ns.SearchNow(BEAR)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK, itemSuffix = -12 })
    ns.SetTooltipItem(tooltip, BEAR)
    assert.equal(bearRow, tooltip.shown)
  end)

  it("reads a bare item ID's rows by their links, as full scans and bags key suffix gear", function()
    local plainCloak = "|cff1eff00|Hitem:15011::::::::60:::::::::|h[Cutthroat's Cloak of the Bear]|h|r"
    rows = {
      { auctionID = 1, buyoutAmount = 5000, quantity = 1, itemLink = plainCloak, itemKey = { itemID = CLOAK, itemSuffix = 14301 } },
      { auctionID = 2, buyoutAmount = 900, quantity = 1, itemLink = plainCloak, itemKey = { itemID = CLOAK, itemSuffix = 14315 } },
    }
    ns.SearchNow(CLOAK)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK })
    assert.same({ { p = 900, q = 1 }, { p = 5000, q = 1 } }, ns.ladders[CLOAK].ladder)
  end)

  it("keeps a suffix's link from a search for its base item, by the row's item key", function()
    local plainCloak = "|cff1eff00|Hitem:15011::::::::60:::::::::|h[Cutthroat's Cloak of the Bear]|h|r"
    rows = { { auctionID = 1, buyoutAmount = 5000, quantity = 1, itemLink = plainCloak, itemKey = { itemID = CLOAK, itemSuffix = 14301 } } }
    ns.SearchNow(CLOAK)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK })
    local tooltip = { SetHyperlink = function(self, link) self.link = link end }
    ns.SetTooltipItem(tooltip, "15011:14301")
    assert.equal(plainCloak, tooltip.link)
  end)

  it("records only suffix-free rows for a plain item ID", function()
    ns.SearchNow(CLOAK)
    fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = CLOAK })
    assert.same({ { p = 700, q = 1 } }, ns.ladders[CLOAK].ladder)
  end)
end)

describe("held random-suffix gear", function()
  local ns, fire

  -- one day's wall for a key
  local function Wall(key, wall)
    ns.StoreDays(key, { [ns.Today()] = { wall, wall, wall, 10, wall } })
  end

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    _G.C_Item = {}
    Wall(CLOAK, 100)   -- the old history, every suffix mixed
    Wall(BEAR, 5000)
  end)

  after_each(function()
    _G.C_Item, _G.C_Container, _G.ItemLocation, _G.Enum, _G.C_AuctionHouse = nil, nil, nil, nil, nil
    _G.TooltipDataProcessor, _G.GameTooltip, _G.IsShiftKeyDown = nil, nil, nil
  end)

  it("lists each suffix in the bags as its own Sell page item", function()
    local links = { BEAR_LINK, MONKEY_LINK, BEAR_LINK }
    _G.C_Container = {
      GetContainerNumSlots = function(bag) return bag == 0 and #links or 0 end,
      GetContainerItemInfo = function(_, slot) return { itemID = CLOAK, hyperlink = links[slot], stackCount = 1 } end,
    }
    _G.ItemLocation = { CreateFromBagAndSlot = function() return {} end }
    _G.Enum = { ItemCommodityStatus = { Commodity = 1, Item = 2 } }
    _G.C_AuctionHouse = {
      IsSellItemValid = function() return true end,
      GetItemCommodityStatus = function() return 2 end,
      CalculateItemDeposit = function() return 0 end,
    }
    ns.BuildSellPage(CreateFrame("Frame"))
    local grouped = {}
    local Groups = ns.SellPricing.Groups
    ns.SellPricing.Groups = function(items)
      for _, item in ipairs(items) do grouped[item.id] = item.count end
      return Groups(items)
    end
    ns.RefreshSell()
    assert.same({ [BEAR] = 2, [MONKEY] = 1 }, grouped)
    assert.equal(5000, ns.SellPricing.StartingPrice(BEAR).price)
  end)

  it("prices the tooltip at the hovered suffix's wall, not the mixed one", function()
    local hook
    _G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) if kind == 0 then hook = fn end end }
    _G.Enum = { TooltipDataType = { Item = 0, Unit = 2 } }
    _G.IsShiftKeyDown = function() return false end
    local lines = {}
    _G.GameTooltip = {
      GetItem = function() return "Cutthroat's Cloak of the Bear", BEAR_LINK end,
      GetOwner = function() end,
      AddLine = function() end,
      AddDoubleLine = function(_, left, right) lines[#lines + 1] = addon.Plain(left .. "|" .. right) end,
    }
    ns.InitTooltip()
    hook(GameTooltip, { id = CLOAK })
    local market
    for _, line in ipairs(lines) do
      if line:find("Market", 1, true) then market = line end
    end
    assert.matches("47s 50c", market, 1, true)   -- 5000 after the 5% cut
  end)
end)

describe("a random-suffix item's name", function()
  -- this client's suffix IDs mean nothing in an item string: GetItemInfo gives the base name
  local BELT, HEALING, SPIRIT = 15641, "15641:14315", "15641:14310"
  local ns, fire, keyNames

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    keyNames = { [14315] = "Ironhide Belt of Healing", [14310] = "Ironhide Belt of Spirit" }
    _G.C_Item = {
      GetItemInfo = function(item)
        if item == BELT or tostring(item):find("^item:15641") then return "Ironhide Belt" end
        if item == 2589 then return "Linen Cloth" end
      end,
    }
    _G.C_AuctionHouse = {
      MakeItemKey = function(id, _, suffix) return { itemID = id, itemSuffix = suffix } end,
      GetItemKeyInfo = function(itemKey) return { itemName = keyNames[itemKey.itemSuffix] } end,
    }
    ns.ahOpen = true
  end)

  after_each(function()
    _G.C_Item, _G.C_AuctionHouse = nil, nil
  end)

  it("names each suffix as the auction house names its item key, and keeps the name", function()
    assert.equal("Ironhide Belt of Healing", ns.Name(HEALING))
    assert.equal("Ironhide Belt of Spirit", ns.Name(SPIRIT))
    ns.ahOpen = false
    assert.equal("Ironhide Belt of Healing", ns.Name(HEALING))
  end)

  it("names an item without a suffix as before", function()
    assert.equal("Linen Cloth", ns.Name(2589))
    assert.equal("Linen Cloth", ns.R().names[2589])
  end)

  it("shows the base name, uncached, until the auction house names the suffix", function()
    keyNames = {}
    assert.equal("Ironhide Belt", ns.Name(HEALING))
    assert.is_nil(ns.R().names[HEALING])
    ns.ahOpen = false
    assert.equal("Ironhide Belt", ns.Name(HEALING))
  end)

  it("replaces a base name cached for a suffix the old way once the auction house names it", function()
    ns.R().names[HEALING] = "Ironhide Belt"
    ns.ahOpen = false
    assert.equal("Ironhide Belt", ns.Name(HEALING))
    ns.ahOpen = true
    assert.equal("Ironhide Belt of Healing", ns.Name(HEALING))
    assert.equal("Ironhide Belt of Healing", ns.R().names[HEALING])
  end)

  it("replaces a base name cached the old way while the base item's own info is loading", function()
    ns.R().names[HEALING] = "Ironhide Belt"
    _G.C_Item.GetItemInfo = function() end
    assert.equal("Ironhide Belt of Healing", ns.Name(HEALING))
    assert.equal("Ironhide Belt of Healing", ns.R().names[HEALING])
  end)

  describe("tooltip", function()
    local tooltip

    before_each(function()
      tooltip = {
        SetItemByID = function(_, id) tooltip.shown = { "id", id } end,
        SetItemKey = function(_, id, level, suffix) tooltip.shown = { "key", id, level, suffix } end,
        SetHyperlink = function(_, link) tooltip.shown = { "link", link } end,
      }
    end)

    it("is the auction house's item key for a suffix, with the suffix's stats", function()
      ns.SetTooltipItem(tooltip, HEALING)
      assert.same({ "key", BELT, nil, 14315 }, tooltip.shown)
    end)

    it("is the item string for a suffix while the auction house is closed", function()
      ns.ahOpen = false
      ns.SetTooltipItem(tooltip, HEALING)
      assert.same({ "link", ns.ItemArg(HEALING) }, tooltip.shown)
    end)

    it("is the item ID for an item without a suffix", function()
      ns.SetTooltipItem(tooltip, 2589)
      assert.same({ "id", 2589 }, tooltip.shown)
    end)
  end)

  describe("in a Buy result row", function()
    -- a cell 150 wide, every character 6 wide, colour codes taking no room
    local function Fit(key)
      local cell = {}
      function cell.SetText(_, text) cell.text = text end
      function cell.GetWidth() return 150 end
      function cell.GetStringWidth() return 6 * #addon.Plain(cell.text):gsub("…", ".") end
      ns.widgets.FitText(cell, ns.BuyView.NameCell(key))
      return addon.Plain(cell.text)
    end

    it("is one cell for an item without a suffix", function()
      assert.same({ "Linen Cloth" }, { ns.BuyView.NameCell(2589) })
    end)

    it("is one cell for a suffix the auction house hasn't named yet", function()
      keyNames = {}
      assert.same({ "Ironhide Belt" }, { ns.BuyView.NameCell(HEALING) })
    end)

    it("splits a suffix's name into the base and the suffix to keep", function()
      assert.same({ "Ironhide Belt", " of Healing" }, { ns.BuyView.NameCell(HEALING) })
    end)

    it("shortens the base, never the suffix, to fit the cell", function()
      keyNames[14310] = "Ironhide Belt of the Monkey"
      assert.equal("Ironhide B… of the Monkey", Fit(SPIRIT))
    end)
  end)
end)
