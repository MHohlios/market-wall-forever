local addon = require("spec.helpers.addon")

local Plain = addon.Plain

describe("price view", function()
  local ns, PV
  before_each(function()
    local fire
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    PV = ns.PriceView
  end)

  describe("summary and trend", function()
    local function Points(...)
      local out = {}
      for i, w in ipairs({ ... }) do out[i] = { t = i, w = w } end
      return out
    end

    it("has no summary without points and no trend from one point", function()
      assert.is_nil(PV.Summary({}))
      assert.is_nil(PV.Summary(Points(100)).trend)
    end)

    it("measures the trend from the first to the last point only", function()
      local week = PV.Summary(Points(100, 500, 10, 110))
      assert.is_true(math.abs(week.trend - 0.10) < 1e-9)
      assert.equal(10, week.low)
      assert.equal(500, week.high)
      assert.equal(180, week.average)
      assert.equal(105, week.median)
      assert.equal(4, week.n)
      assert.equal(1, week.from)
    end)

    it("calls moves within 3% flat, including the edge", function()
      assert.equal("flat", PV.TrendText(0))
      assert.equal("flat", PV.TrendText(0.03))
      assert.equal("flat", PV.TrendText(-0.03))
    end)

    it("calls a computed 3% change flat despite float error", function()
      assert.equal("flat", PV.TrendText(1030 / 1000 - 1))
      assert.equal("flat", PV.TrendText(970 / 1000 - 1))
    end)

    it("shows moves past 3% up or down as an arrow and the rounded percent, uncoloured", function()
      assert.equal("▲ 3%", Plain(PV.TrendText(0.031)))
      assert.equal("▼ 13%", Plain(PV.TrendText(-0.126)))
      assert.is_nil(PV.TrendText(0.031):find("|c", 1, true))
    end)
  end)

  describe("chart range", function()
    local now, DAY = 1000000, 86400
    local series = { { t = now - 31 * DAY, w = 1 }, { t = now - 8 * DAY, w = 2 }, { t = now - 7 * DAY, w = 3 }, { t = now - DAY, w = 4 } }

    local function Walls(points)
      local out = {}
      for i, p in ipairs(points) do out[i] = p.w end
      return out
    end

    it("keeps the points from the last 7 or 30 days, the edge included", function()
      assert.same({ 3, 4 }, Walls(PV.InRange(series, 7, now)))
      assert.same({ 2, 3, 4 }, Walls(PV.InRange(series, 30, now)))
    end)

    it("keeps every point for All", function()
      assert.same({ 1, 2, 3, 4 }, Walls(PV.InRange(series, nil, now)))
    end)
  end)

  describe("chart series", function()
    local ID = 4321

    local function Walls(points)
      local out = {}
      for i, p in ipairs(points) do out[i] = p.w end
      return out
    end

    before_each(function()
      local today, now = ns.Today(), time()
      ns.StoreDays(ID, { [today - 40] = { 50, 50, 50, 10, 50 }, [today - 20] = { 80, 80, 80, 10, 80 }, [today] = { 110, 110, 110, 10, 110 } })
      ns.R().snaps[ID] = { { now - 3600, 100, 100, 10 }, { now - 60, 110, 110, 10 } }
      local monday = today - 60 - (today - 60 + 3) % 7
      ns.R().weeks[ID] = ns.PackWeeks({ { start = monday - 63, wall = 20, low = 15, high = 25 }, { start = monday, wall = 30, low = 25, high = 35 } })
    end)

    it("draws only the snapshots by default, as the Sell page always has", function()
      assert.same({ 100, 110 }, Walls(ns.Series(ID)))
    end)

    it("keeps the weekly and daily history from before the first snapshot for the range switch", function()
      local series = ns.Series(ID, true)
      assert.same({ 20, 30, 50, 80, 100, 110 }, Walls(series))
      for i = 2, #series do assert.is_true(series[i - 1].t < series[i].t) end
      assert.same({ 80, 100, 110 }, Walls(PV.InRange(series, 30, time())))
    end)

    it("leaves the weekly points out of the daily series for an item without snapshots", function()
      ns.R().snaps[ID] = nil
      assert.same({ 50, 80, 110 }, Walls(ns.Series(ID)))
      assert.same({ 20, 30, 50, 80, 110 }, Walls(ns.Series(ID, true)))
    end)
  end)

  describe("stats block", function()
    local ID = 12359
    local today
    local SEVEN_DAYS, THIRTY_DAYS, ALL = PV.RANGES[1], PV.RANGES[2], PV.RANGES[3]

    -- One recorded day: wall, lowest and highest wall that day, units, lowest listing
    local function Day(ago, wall, low, high)
      local days = ns.Days(ID) or {}
      days[today - ago] = { wall, low or wall, high or wall, 100, wall }
      ns.StoreDays(ID, days)
    end

    local function Stats()
      local out = {}
      for _, stat in ipairs(PV.Stats(PV.Facts(ID, time(), SEVEN_DAYS))) do
        out[#out + 1] = stat.label .. ": " .. Plain(stat.value)
      end
      return out
    end

    local function RangeLine(range)
      local line = PV.RangeLine(PV.Facts(ID, time(), range))
      return line and Plain(line)
    end

    before_each(function()
      -- a vendor price of 2c; common quality, so it cannot be disenchanted
      _G.C_Item = { GetItemInfo = function() return "Thorium Bar", nil, 1, 40, nil, nil, nil, 20, nil, nil, 2 end }
      today = ns.Today()
      ns.StoreDays(ID, nil)
      Day(20, 200, 200, 210)   -- outside the 14-day baseline and the last 7 days
      Day(5, 100)
      Day(4, 110)
      Day(3, 90, 80)
      Day(2, 120)
      Day(1, 100)
      ns.R().watch[ID] = { buy = 90, sell = 120 }
    end)
    after_each(function() _G.C_Item = nil end)

    it("shows the large stats that have a value, in order, leaving out Disenchant", function()
      assert.same({
        "Yesterday: 1s", "Normal range: 1s – 1s 10c", "Median: 1s", "7-day trend: flat", "Vendor: 2c",
        "Your buy / sell: 90c / 1s 20c",
      }, Stats())
    end)

    it("calls a live wall Now", function()
      ns.ladders[ID] = { ladder = { { p = 95, q = 2 }, { p = 99, q = 200 } }, total = 202, t = time() }
      assert.equal("Now: 99c", Stats()[1])
    end)

    it("labels a recorded wall with its day", function()
      ns.StoreDays(ID, nil)
      Day(20, 200)
      assert.equal("20 days ago: 2s", Stats()[1])
      Day(0, 150)
      assert.equal("Today: 1s 50c", Stats()[1])
    end)

    it("shows Disenchant once it has a value, and hides it while its materials are not scanned", function()
      ns.DisenchantValue = function() return 340 end
      assert.equal("Disenchant: 3s 40c", Stats()[6])
      ns.DisenchantValue = function() return false end
      assert.equal("Your buy / sell: 90c / 1s 20c", Stats()[6])
    end)

    it("hides every stat an unseen item lacks", function()
      _G.C_Item = {}
      ns.StoreDays(ID, nil)
      ns.R().watch[ID] = nil
      assert.same({}, Stats())
      assert.is_nil(RangeLine(ALL))
    end)

    describe("grey range line", function()
      it("summarizes the last 7 days", function()
        assert.equal("Min 90c · Max 1s 20c · Average 1s 4c · 5 points over 6 days", RangeLine(SEVEN_DAYS))
      end)

      it("summarizes the last 30 days", function()
        assert.equal("Min 90c · Max 2s · Average 1s 20c · 6 points over 21 days", RangeLine(THIRTY_DAYS))
      end)

      it("reaches back into the weekly history for All", function()
        local start = today - 62 - (today - 62 + 3) % 7   -- a Monday about two months back
        ns.R().weeks[ID] = ns.PackWeeks({ { start = start, wall = 260, low = 240, high = 280 } })
        local days = today - (start + 3) + 1   -- the weekly point sits mid-week
        assert.equal("Min 90c · Max 2s 60c · Average 1s 40c · 7 points over " .. days .. " days", RangeLine(ALL))
      end)

      it("counts one point over one day in the singular", function()
        ns.StoreDays(ID, nil)
        Day(0, 150)
        assert.equal("Min 1s 50c · Max 1s 50c · Average 1s 50c · 1 point over 1 day", RangeLine(SEVEN_DAYS))
      end)

      it("is empty for a range with no points", function()
        ns.StoreDays(ID, nil)
        Day(20, 200)
        assert.is_nil(RangeLine(SEVEN_DAYS))
      end)

      it("draws the same points it summarizes", function()
        local facts = PV.Facts(ID, time(), SEVEN_DAYS)
        assert.same(PV.InRange(ns.Series(ID, true), 7, facts.now), facts.chart)
        assert.equal(#facts.chart, facts.range.n)
      end)
    end)
  end)

  describe("weekly history", function()
    local ID, DAY = 777, 86400
    local today, monday

    -- One recorded day: wall, lowest and highest wall that day
    local function Day(day, wall, low, high)
      local days = ns.Days(ID) or {}
      days[day] = { wall, low or wall, high or wall, 10, wall }
      ns.StoreDays(ID, days)
    end

    local function Week(start, wall, low, high)
      return { start = start, wall = wall, low = low or wall, high = high or wall }
    end

    local function Record()
      ns.Record(ID, { { p = 500, q = 50 } }, 50, time())
    end

    local function SavedWeeks()
      return ns.UnpackWeeks(ns.R().weeks[ID])
    end

    before_each(function()
      today = ns.Today()
      monday = today - 60 - (today - 60 + 3) % 7
      ns.StoreDays(ID, nil)
    end)

    it("packs weeks into one string and back, gold prices included", function()
      local weeks = { Week(monday - 7, 12345678, 12000000, 13000000), Week(monday, 95, 90, 99) }
      local packed = ns.PackWeeks(weeks)
      assert.equal("string", type(packed))
      assert.same(weeks, ns.UnpackWeeks(packed))
      assert.is_nil(ns.PackWeeks({}))
      assert.same({}, ns.UnpackWeeks(nil))
    end)

    it("keeps a week with no data as an empty segment", function()
      local weeks = { Week(monday - 14, 100), Week(monday, 300) }
      local packed = ns.PackWeeks(weeks)
      assert.truthy(packed:find(";;", 1, true))
      assert.same(weeks, ns.UnpackWeeks(packed))
    end)

    it("folds expired days into their Monday-start week with the median, low and high", function()
      assert.equal("1", date("%w", ns.DayStart(monday) + DAY / 2))   -- Monday in local time
      Day(monday, 100, 90, 105)
      Day(monday + 3, 300, 280, 320)
      Day(monday + 6, 120, 110, 130)   -- Sunday ends the week
      Day(monday + 7, 400)             -- the next Monday starts another
      Record()
      assert.same({ Week(monday, 120, 90, 320), Week(monday + 7, 400) }, SavedWeeks())
      for day in pairs(ns.Days(ID)) do assert.is_true(day > today - 30) end
    end)

    it("appends a folded week to the saved ones, after a gap", function()
      ns.R().weeks[ID] = ns.PackWeeks({ Week(monday - 21, 50) })
      Day(monday, 200)
      Record()
      assert.same({ Week(monday - 21, 50), Week(monday, 200) }, SavedWeeks())
    end)

    it("merges a folded week older than the saved ones into an ordered string", function()
      ns.R().weeks[ID] = ns.PackWeeks({ Week(monday - 7, 50), Week(monday, 60) })
      Day(monday - 21, 200)   -- older than the first saved week
      Day(monday, 300)        -- the same week as a saved one: the folded data wins
      ns.FoldWeeks(ID, today)
      assert.same({ Week(monday - 21, 200), Week(monday - 7, 50), Week(monday, 300) }, SavedWeeks())
    end)

    it("unpacks a malformed string to no weeks without raising", function()
      local first = ns.PackWeeks({ Week(monday, 100) }):match("^[^;]+")   -- a valid Monday
      assert.equal(1, #ns.UnpackWeeks(first .. ";2s,0,0"))
      for _, text in ipairs({ "", "garbage", "zz;1,2", first .. ";2n9,1c", first .. ";!!,0,0", first .. ";2s,0,0,9", ";;", 42 }) do
        assert.same({}, ns.UnpackWeeks(text))
      end
    end)

    it("keeps the days of a week straddling the cutoff until the whole week has expired", function()
      Day(monday - 1, 100)   -- the Sunday before
      Day(monday, 200)
      Day(monday + 1, 300)
      ns.FoldWeeks(ID, monday + 3)
      assert.same({ Week(monday - 7, 100) }, SavedWeeks())
      assert.is_not_nil(ns.Days(ID)[monday])
      assert.is_not_nil(ns.Days(ID)[monday + 1])
    end)

    it("does not fold a watched item's days", function()
      ns.R().watch[ID] = {}
      Day(monday, 100)
      Day(today - 400, 100)
      Record()
      assert.is_nil(ns.R().weeks[ID])
      assert.is_not_nil(ns.Days(ID)[monday])
      assert.is_nil(ns.Days(ID)[today - 400])
    end)

    it("keeps the newest 52 weeks, trimming the oldest", function()
      local weeks = {}
      for i = 1, 52 do weeks[i] = Week(monday - (53 - i) * 7, i) end
      ns.R().weeks[ID] = ns.PackWeeks(weeks)
      Day(monday, 100)
      Record()
      local saved = SavedWeeks()
      assert.equal(52, #saved)
      assert.same(Week(monday - 51 * 7, 2), saved[1])
      assert.same(Week(monday, 100), saved[52])
    end)

    it("stays under 1 KB for a full year of gold-priced weeks", function()
      local weeks = {}
      for i = 1, 52 do weeks[i] = Week(monday - (52 - i) * 7, 1500000 + i, 1400000, 1600000) end
      assert.is_true(#ns.PackWeeks(weeks) < 1024)
    end)
  end)
end)
