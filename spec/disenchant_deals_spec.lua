local addon = require("spec.helpers.addon")

local WEAPON, ARMOR, CONSUMABLE = 2, 4, 0
local COMMON, UNCOMMON = 1, 2
local STRANGE_DUST, LESSER_MAGIC_ESSENCE = 10940, 10938
local LOW_CRAFT_ID = 250620     -- one of Forever's crafted items with an estimate
local CUT = 0.05
local function NO_DEPOSITS() return 0 end

describe("FindDisenchantDeals", function()
  local ns, items, prices

  before_each(function()
    ns = addon.Load()
    prices = { [STRANGE_DUST] = 100, [LESSER_MAGIC_ESSENCE] = 1000 }
    ns.LatestWall = function(id) return prices[id] end
    items = {}
    _G.C_Item = {
      GetItemInfo = function(id)
        local item = items[id]
        if not item then return nil end
        return "item", "link", item.quality, item.level, 1, "", "", 1, "", 0, 0, item.classID
      end,
    }
    _G.GetBuildInfo = function() return "1.15.0", "12345" end
  end)

  after_each(function()
    _G.C_Item, _G.GetBuildInfo = nil, nil
  end)

  local function Item(id, quality, level, classID)
    items[id] = { quality = quality, level = level, classID = classID }
  end

  -- Green level-10 armor disenchants for 420 (80% of 1.5 dust at 100, 20% of 1.5 essence at
  -- 1000), so 399 after the 5% cut
  it("keeps gear listed under its value after the cut", function()
    Item(1001, UNCOMMON, 10, ARMOR)
    local deals = ns.FindDisenchantDeals({ [1001] = 300 }, CUT, NO_DEPOSITS)
    assert.equal(1, #deals)
    local d = deals[1]
    assert.equal(1001, d.id)
    assert.equal(300, d.price)
    assert.near(399, d.value, 1e-6)
    assert.near(99, d.profit, 1e-6)
    assert.near(0.33, d.pct, 1e-6)
    assert.equal("Classic table", d.odds)
    assert.equal(1, d.skill)
  end)

  it("leaves out gear priced over its value after the cut, though under its value before it", function()
    Item(1001, UNCOMMON, 10, ARMOR)
    assert.same({}, ns.FindDisenchantDeals({ [1001] = 410 }, CUT, NO_DEPOSITS))
  end)

  it("leaves out gear that profits after the cut alone once the materials' deposits count", function()
    Item(1001, UNCOMMON, 10, ARMOR)
    local deposits = { [STRANGE_DUST] = 30, [LESSER_MAGIC_ESSENCE] = 300 }
    -- 80% of 1.5 dust at 30 + 20% of 1.5 essence at 300 = 126 in deposits: 399 - 126 = 273 net
    assert.equal(1, #ns.FindDisenchantDeals({ [1001] = 380 }, CUT, NO_DEPOSITS))
    assert.same({}, ns.FindDisenchantDeals({ [1001] = 380 }, CUT, function(id) return deposits[id] end))
    local d = ns.FindDisenchantDeals({ [1001] = 200 }, CUT, function(id) return deposits[id] end)[1]
    assert.near(273, d.value, 1e-6)   -- as the item tooltip's Disenchant (net) shows it
    assert.near(73, d.profit, 1e-6)
  end)

  it("keeps a deal under the thresholds, which the list applies when shown", function()
    Item(1001, UNCOMMON, 10, ARMOR)
    _G.MarketWallDB = { cfg = { minDisenchantProfit = 1000 } }
    assert.equal(1, #ns.FindDisenchantDeals({ [1001] = 300 }, CUT, NO_DEPOSITS))
    _G.MarketWallDB = nil
  end)

  it("leaves out items whose likely materials have no price", function()
    Item(1001, UNCOMMON, 10, ARMOR)
    prices[LESSER_MAGIC_ESSENCE] = nil
    assert.same({}, ns.FindDisenchantDeals({ [1001] = 1 }, CUT, NO_DEPOSITS))
  end)

  it("leaves out items below uncommon, non-gear and uncached items", function()
    Item(1001, COMMON, 10, ARMOR)
    Item(LOW_CRAFT_ID, UNCOMMON, 10, CONSUMABLE)   -- has an estimate, but is not gear
    assert.same({}, ns.FindDisenchantDeals({ [1001] = 1, [LOW_CRAFT_ID] = 1, [9999] = 1 }, CUT, NO_DEPOSITS))
  end)

  it("names the source of the odds and the skill each item needs", function()
    Item(LOW_CRAFT_ID, UNCOMMON, 30, WEAPON)
    local d = ns.FindDisenchantDeals({ [LOW_CRAFT_ID] = 1 }, CUT, NO_DEPOSITS)[1]
    assert.equal("Forever estimate", d.odds)
    assert.equal(50, d.skill)
  end)

  it("values each item as it would alone, when it shares its kind or only seems to", function()
    ns.LatestWall = function(id) return id end   -- every material priced differently
    Item(1001, UNCOMMON, 30, WEAPON)
    Item(1002, UNCOMMON, 30, WEAPON)        -- the same kind as 1001
    Item(1003, UNCOMMON, 30, ARMOR)         -- another class
    Item(LOW_CRAFT_ID, UNCOMMON, 30, WEAPON)   -- its own estimate, though 1001's quality, level and class
    local alone = {}
    for _, id in ipairs({ 1001, 1002, 1003, LOW_CRAFT_ID }) do
      alone[id] = ns.FindDisenchantDeals({ [id] = 1 }, CUT, NO_DEPOSITS)[1].value
    end
    local together = {}
    for _, d in ipairs(ns.FindDisenchantDeals({ [1001] = 1, [1002] = 1, [1003] = 1, [LOW_CRAFT_ID] = 1 }, CUT, NO_DEPOSITS)) do
      together[d.id] = d.value
    end
    assert.same(alone, together)
    assert.are_not.equal(alone[1001], alone[LOW_CRAFT_ID])
    assert.are_not.equal(alone[1001], alone[1003])
  end)

  it("names your own disenchants after the table they blend with", function()
    Item(1001, UNCOMMON, 10, ARMOR)
    local key = ns.DisenchantLog.SampleKey(1001, UNCOMMON, 10, ARMOR, false)
    _G.MarketWallDB = { cfg = {}, disenchants = { samples = {
      [key] = { count = 34, materials = { [STRANGE_DUST] = { hits = 34, total = 51 } } } } } }
    local d = ns.FindDisenchantDeals({ [1001] = 1 }, CUT, NO_DEPOSITS)[1]
    _G.MarketWallDB = nil
    assert.equal("Classic table + your 34 disenchants", d.odds)
  end)

  it("puts the most profit first", function()
    Item(1001, UNCOMMON, 10, ARMOR)
    Item(1002, UNCOMMON, 10, WEAPON)   -- weapons lean to essence: 1230, so 1168.5 after the cut
    Item(1003, UNCOMMON, 12, ARMOR)
    local deals = ns.FindDisenchantDeals({ [1001] = 300, [1002] = 300, [1003] = 200 }, CUT, NO_DEPOSITS)
    assert.same({ 1002, 1003, 1001 }, { deals[1].id, deals[2].id, deals[3].id })
  end)
end)

describe("PassesDisenchant", function()
  local ns
  local DEAL = { profit = 87, pct = 0.29 }

  before_each(function()
    ns = addon.Load()
    _G.MarketWallDB = { cfg = {} }
  end)

  after_each(function() _G.MarketWallDB = nil end)

  local function Passes(minProfit, minPct)
    MarketWallDB.cfg.minDisenchantProfit, MarketWallDB.cfg.minDisenchantPct = minProfit, minPct
    return ns.PassesDisenchant(DEAL)
  end

  it("applies the minimum profit", function()
    assert.is_true(Passes(87, 0))
    assert.is_false(Passes(88, 0))
  end)

  it("applies the minimum profit %", function()
    assert.is_true(Passes(0, 0.29))
    assert.is_false(Passes(0, 0.30))
  end)
end)

describe("a full scan's Disenchant list", function()
  local ns, fire, loaded, tickers, vendor, latestWall

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    local prices = { [STRANGE_DUST] = 100, [LESSER_MAGIC_ESSENCE] = 1000 }
    latestWall = ns.LatestWall
    ns.LatestWall = function(id) return prices[id] end
    loaded, vendor = false, 0
    _G.C_Item = {
      GetItemInfoInstant = function() return 1001, "", "", "", 0, ARMOR end,
      GetItemInfo = function()
        if loaded then return "item", "link", UNCOMMON, 10, 1, "", "", 1, "", 0, vendor, ARMOR end
      end,
    }
    _G.C_AuctionHouse = {
      GetNumReplicateItems = function() return 1 end,
      GetReplicateItemInfo = function()   -- one auction of item 1001 at 300c
        return "item", nil, 1, nil, nil, nil, nil, nil, nil, 300, nil, nil, nil, nil, nil, nil, 1001
      end,
      GetReplicateItemLink = function() return "item:1001::::::::10" end,
    }
    -- tickers run once the code that started them has stored them
    tickers = {}
    _G.C_Timer = { NewTicker = function(_, fn)
      local ticker = { Cancel = function(self) self.cancelled = true end }
      tickers[#tickers + 1] = { ticker = ticker, fn = fn }
      return ticker
    end }
    _G.GetTime, _G.GetBuildInfo = os.time, function() return "1.15.0", "12345" end
  end)

  after_each(function()
    _G.C_Item, _G.C_AuctionHouse, _G.C_Timer, _G.GetTime, _G.GetBuildInfo = nil, nil, nil, nil, nil
  end)

  local function RunTickers()
    local i = 1
    while tickers[i] do
      local t = tickers[i]
      while not t.ticker.cancelled do t.fn() end
      i = i + 1
    end
  end

  it("adds gear whose item data arrives after the scan ends", function()
    ns.fullScanRunning = true
    ns.OnReplicateReady()
    RunTickers()
    assert.same({}, ns.disenchants)

    loaded = true
    fire("GET_ITEM_INFO_RECEIVED", 1001, true)
    assert.equal(1, #ns.disenchants)
    assert.equal(300, ns.disenchants[1].price)
  end)

  -- auctions: { { link, buyout, quantity }, ... }, by replicate index from 0
  local function Listed(auctions)
    local house = _G.C_AuctionHouse
    house.GetNumReplicateItems = function() return #auctions end
    house.GetReplicateItemInfo = function(i)
      local a = auctions[i + 1]
      return "item", nil, a[3] or 1, nil, nil, nil, nil, nil, nil, a[2], nil, nil, nil, nil, nil, nil, ns.ItemID(a[1])
    end
    house.GetReplicateItemLink = function(i) return auctions[i + 1][1] end
  end

  local function Scan()
    ns.fullScanRunning = true
    ns.OnReplicateReady()
    RunTickers()
  end

  it("adds every suffix of an item whose data arrives after the scan ends", function()
    Listed({ { "item:1001::::::14299", 300 }, { "item:1001::::::14300", 250 } })
    Scan()
    loaded = true
    fire("GET_ITEM_INFO_RECEIVED", 1001, true)
    assert.same({ "1001:14300", "1001:14299" }, { ns.disenchants[1].id, ns.disenchants[2].id })
  end)

  it("adds gear whose item data arrives while the scan still prices deals", function()
    local auctions = {}
    for i = 1, 301 do auctions[i] = { "item:" .. (1000 + i), 300 } end   -- two batches of gear
    Listed(auctions)
    ns.fullScanRunning = true
    ns.OnReplicateReady()
    local read = tickers[1]
    while not read.ticker.cancelled do read.fn() end
    tickers[2].fn()   -- the first batch of deals, its gear's data still loading
    loaded = true
    for i = 1, 301 do fire("GET_ITEM_INFO_RECEIVED", 1000 + i, true) end
    RunTickers()
    assert.equal(301, #ns.disenchants)
  end)

  it("prices its gear at the walls its materials get in the same scan", function()
    ns.LatestWall = latestWall
    _G.C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 0, id == 1001 and ARMOR or CONSUMABLE end
    loaded = true
    local yesterday = ns.Today() - 1
    ns.StoreDays(STRANGE_DUST, { [yesterday] = { 50, 50, 50, 20, 50 } })
    ns.StoreDays(LESSER_MAGIC_ESSENCE, { [yesterday] = { 500, 500, 500, 20, 500 } })
    -- enough other items that the materials and the gear can fall in different batches
    local auctions = { { "item:1001", 300 }, { "item:" .. STRANGE_DUST, 2000, 20 }, { "item:" .. LESSER_MAGIC_ESSENCE, 20000, 20 } }
    for i = 1, 400 do auctions[#auctions + 1] = { "item:" .. (20000 + i), 100 } end
    Listed(auctions)
    Scan()
    assert.equal(1, #ns.disenchants)
    assert.near(399, ns.disenchants[1].value, 1e-6)   -- at today's 100 and 1000, not yesterday's
  end)

  describe("repricing when the deposits change", function()
    -- materials at a 200c vendor price, 1.5 expected per disenchant: 45 in deposits at 12h
    -- (354 net, 54 profit at 300c) and 180 at 48h (219 net, a loss)
    before_each(function()
      loaded, vendor = true, 200
      MarketWallDB.cfg.sellDuration = 1
      ns.fullScanRunning = true
      ns.OnReplicateReady()
      RunTickers()
    end)

    it("starts from the scan's deals at the Sell duration", function()
      assert.equal(1, #ns.DisenchantDeals())
      assert.near(354, ns.DisenchantDeals()[1].value, 1e-6)
    end)

    it("drops a deal that no longer pays at a longer Sell duration", function()
      MarketWallDB.cfg.sellDuration = 3
      ns.DisenchantDepositsChanged()
      assert.same({}, ns.DisenchantDeals())
    end)

    it("drops a deal that no longer pays once a higher deposit rate is learned", function()
      ns.Outlet.LearnDepositRate(1, 120, 200)   -- 60% at 12h
      assert.same({}, ns.DisenchantDeals())
    end)

    it("reprices the next scan's deals when the deposits change while it prices them", function()
      ns.fullScanRunning = true
      ns.OnReplicateReady()
      local read = tickers[#tickers]
      while not read.ticker.cancelled do read.fn() end   -- the deals are priced from here on
      MarketWallDB.cfg.sellDuration = 3
      ns.DisenchantDepositsChanged()
      RunTickers()
      assert.same({}, ns.DisenchantDeals())
    end)
  end)

  -- not a Disenchant list check, but this is where a full scan already runs end to end
  it("replaces the set of well-supplied items, for mob values", function()
    MarketWallDB.cfg.minSupply = 1
    ns.R().supplied = { [999] = true }
    ns.fullScanRunning = true
    ns.OnReplicateReady()
    RunTickers()
    assert.same({ [1001] = true }, ns.R().supplied)
  end)
end)

describe("DisenchantSkill", function()
  local ns = addon.Load()

  it("needs 1 skill up to item level 20", function()
    assert.equal(1, ns.DisenchantSkill(1))
    assert.equal(1, ns.DisenchantSkill(20))
  end)

  it("needs 25 more for every 5 levels after that", function()
    assert.equal(25, ns.DisenchantSkill(21))
    assert.equal(25, ns.DisenchantSkill(25))
    assert.equal(50, ns.DisenchantSkill(26))
    assert.equal(200, ns.DisenchantSkill(60))
  end)

  it("tops out at 225 from item level 61", function()
    assert.equal(225, ns.DisenchantSkill(61))
    assert.equal(225, ns.DisenchantSkill(88))
  end)
end)

describe("EnchantingSkill", function()
  local ns
  local lines

  before_each(function()
    ns = addon.Load()
    lines = {}
    _G.GetNumSkillLines = function() return #lines end
    _G.GetSkillLineInfo = function(i) return unpack(lines[i]) end
  end)

  after_each(function()
    _G.GetNumSkillLines, _G.GetSkillLineInfo = nil, nil
    _G.GetProfessions, _G.GetProfessionInfo = nil, nil
  end)

  -- professions: list of { rank, skillLine }, reported by index like the game
  local function Professions(professions)
    _G.GetProfessions = function() return professions[1] and 1, professions[2] and 2 end
    _G.GetProfessionInfo = function(index)
      local p = professions[index]
      return "name", nil, p[1], 300, 0, 0, p[2]
    end
  end

  it("reads the rank from the profession API", function()
    Professions({ { 150, 197 }, { 260, 333 } })   -- Tailoring, Enchanting
    assert.equal(260, ns.EnchantingSkill())
  end)

  it("falls back to the skill list when the profession API lists nothing", function()
    Professions({})
    lines = { { "Professions", true, true }, { "Enchanting", false, nil, 120 } }
    assert.equal(120, ns.EnchantingSkill())
  end)

  it("is 0 when the profession API lists others and the skill list cannot say", function()
    Professions({ { 150, 197 } })
    lines = { { "Professions", true, false } }
    assert.equal(0, ns.EnchantingSkill())
  end)

  it("reads the rank from the skill list", function()
    lines = { { "Professions", true, true }, { "Tailoring", false, nil, 150 }, { "Enchanting", false, nil, 225 } }
    assert.equal(225, ns.EnchantingSkill())
  end)

  it("is 0 without Enchanting", function()
    lines = { { "Professions", true, true }, { "Tailoring", false, nil, 150 } }
    assert.equal(0, ns.EnchantingSkill())
  end)

  it("is unknown while a collapsed section could hide it", function()
    lines = { { "Professions", true, false } }
    assert.is_nil(ns.EnchantingSkill())
  end)

  it("is unknown when the game has no skill API", function()
    _G.GetNumSkillLines, _G.GetSkillLineInfo = nil, nil
    assert.is_nil(ns.EnchantingSkill())
  end)
end)
