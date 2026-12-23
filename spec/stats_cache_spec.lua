local addon = require("spec.helpers.addon")

-- ns.StatsFor is kept per item between scans; each of these changes its numbers
describe("an item's stats, kept between scans", function()
  local ID = 7
  local ns, today

  before_each(function()
    ns = addon.Load()
    _G.MarketWallDB = { version = 1, cfg = {}, realms = {}, depositRate = {}, containers = {} }
    today = ns.Today()
    ns.StoreDays(ID, { [today - 2] = { 100, 100, 100 }, [today - 1] = { 300, 300, 300 } })
  end)

  -- Adds a day to the item's saved records
  local function AddDay(day, record)
    local days = ns.Days(ID)
    days[day] = record
    ns.StoreDays(ID, days)
  end

  after_each(function() _G.MarketWallDB = nil end)

  it("are the same numbers while nothing changes", function()
    local stats = ns.StatsFor(ID)
    assert.equal(200, stats.median)
    assert.equal(stats, ns.StatsFor(ID))
  end)

  it("follow a wall recorded today on an item's first day", function()
    ns.StoreDays(ID, nil)
    assert.equal(0, ns.StatsFor(ID).n)
    ns.Record(ID, { { p = 500, q = 10 } }, 10, time())
    assert.same({ 1, 500, true }, { ns.StatsFor(ID).n, ns.StatsFor(ID).median, ns.StatsFor(ID).firstScan })
  end)

  it("follow a wall recorded for a past day", function()
    assert.equal(200, ns.StatsFor(ID).median)
    ns.Record(ID, { { p = 500, q = 10 } }, 10, time() - 86400)
    assert.equal(300, ns.StatsFor(ID).median)   -- 100 and 500
  end)

  it("drop a watched item's days over a year old", function()
    AddDay(today - 400, { 900, 900, 900 })
    MarketWallDB.cfg.baselineDays = 500
    assert.equal(3, ns.StatsFor(ID).n)
    ns.R().watch[ID] = { added = time() }
    ns.Record(ID, { { p = 500, q = 10 } }, 10, time())
    assert.equal(2, ns.StatsFor(ID).n)
  end)

  it("take in yesterday's wall the next day", function()
    AddDay(today, { 800 })
    assert.equal(200, ns.StatsFor(ID).median)
    local Today = ns.Today
    ns.Today = function() return today + 1 end
    assert.equal(300, ns.StatsFor(ID).median)
    ns.Today = Today
  end)

  it("follow the baseline window", function()
    assert.equal(200, ns.StatsFor(ID).median)
    MarketWallDB.cfg.baselineDays = 1
    assert.equal(300, ns.StatsFor(ID).median)
  end)

  it("drop days folded into weeks", function()
    assert.equal(2, ns.StatsFor(ID).n)
    ns.FoldWeeks(ID, today + 7)
    assert.equal(0, ns.StatsFor(ID).n)
  end)

  it("follow an item's records replaced", function()
    assert.equal(200, ns.StatsFor(ID).median)
    ns.StoreDays(ID, { [today - 1] = { 900 } })
    assert.equal(900, ns.StatsFor(ID).median)
  end)

  it("follow another realm's records for the same item", function()
    assert.equal(200, ns.StatsFor(ID).median)
    ns.realmData = { names = {}, watch = {}, weeks = {}, snaps = {}, supplied = {},
      newest = { [ID] = { day = today - 1, 900 } }, history = {} }
    assert.equal(900, ns.StatsFor(ID).median)
  end)
end)
