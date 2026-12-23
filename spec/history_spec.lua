local addon = require("spec.helpers.addon")

-- Daily records are saved as each item's newest day plus one packed string of its earlier days
describe("saved daily records", function()
  local ns, fire, today

  before_each(function()
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    today = ns.Today()
  end)

  describe("packing", function()
    -- Every record shape the addon saves or a spec seeds: parts on either side of the wall, with
    -- gaps or none, a lowest listing over the wall (after a repair), gold-cap prices, a lone wall
    local SHAPES = {
      full = { 12600, 2900, 12600, 7, 11460, { nil, 2900, 11460, 12600 } },
      oneDay = { 2250, 2250, 2250, 12, 2000, { [2] = 2250, [3] = 2250 } },
      allParts = { 500, 400, 700, 30, 450, { 400, 500, 600, 700 } },
      noParts = { 100, 90, 110, 5, 95 },
      repaired = { 5925, 5925, 5925, 126, 5925, { [3] = 5925 } },
      goldCap = { 99999999999, 1, 99999999999, 1, 99999999999, { [1] = 99999999999 } },
      wallOnly = { 800 },
      noUnits = { 100, 100, 100 },
    }

    local function RoundTrip(key, days)
      ns.StoreDays(key, days)
      return ns.Days(key)
    end

    it("gives back every record shape exactly", function()
      local days, ago = {}, 0
      for _, d in pairs(SHAPES) do
        days[today - ago] = d
        ago = ago + 3   -- gaps between days
      end
      assert.same(days, RoundTrip(7, days))
      assert.equal("string", type(ns.R().history[7]))
    end)

    it("keeps each shape as an item's newest day and as an earlier one", function()
      for name, d in pairs(SHAPES) do
        assert.same({ [today] = d }, RoundTrip(name, { [today] = d }))
        assert.same({ [today - 1] = d, [today] = { 1 } }, RoundTrip(name, { [today - 1] = d, [today] = { 1 } }))
      end
    end)

    it("saves a suffix key like an item ID", function()
      local days = { [today - 2] = SHAPES.full, [today] = SHAPES.noParts }
      assert.same(days, RoundTrip("9910:1199", days))
    end)

    it("leaves the newest day unpacked and packs the others oldest first", function()
      ns.StoreDays(7, { [today] = { 300, 300, 300, 1, 300 }, [today - 1] = { 200 }, [today - 3] = SHAPES.full })
      assert.same({ day = today, 300, 300, 300, 1, 300 }, ns.R().newest[7])
      assert.equal((today - 3) .. ",12600,-9700,0,7,-1140,,-9700,-1140,0;" .. (today - 1) .. ",200,,,,,,,,",
        ns.R().history[7])
    end)

    it("removes an item stored without days", function()
      ns.StoreDays(7, { [today - 1] = { 1 }, [today] = { 2 } })
      ns.StoreDays(7, nil)
      assert.is_nil(ns.R().history[7])
      assert.is_nil(ns.R().newest[7])
      assert.is_nil(ns.Days(7))
    end)

    it("hands out copies that change nothing saved until stored", function()
      ns.StoreDays(7, { [today - 1] = { 100 }, [today] = { 200 } })
      ns.Days(7)[today][1] = 999
      ns.Days(7)[today - 1][1] = 999
      assert.same({ [today - 1] = { 100 }, [today] = { 200 } }, ns.Days(7))
    end)
  end)

  describe("recording", function()
    local DAY = 86400

    local function Record(t, price)
      ns.Record(7, { { p = price, q = 50 } }, 50, t)
    end

    it("updates the newest day in place while it is today", function()
      Record(time(), 100)
      local newest = ns.R().newest[7]
      Record(time(), 300)
      assert.equal(newest, ns.R().newest[7])
      assert.same({ 300, 100, 300, 50, 300 }, { newest[1], newest[2], newest[3], newest[4], newest[5] })
      assert.is_nil(ns.R().history[7])
    end)

    it("packs the newest day into history when a later day is recorded", function()
      Record(time() - DAY, 100)
      Record(time(), 200)
      assert.equal(today, ns.R().newest[7].day)
      local days = ns.Days(7)
      assert.equal(100, days[today - 1][1])
      assert.equal(200, days[today][1])
    end)

    it("records a day before the newest into history, keeping the newest", function()
      Record(time(), 200)
      Record(time() - 2 * DAY, 100)
      assert.equal(today, ns.R().newest[7].day)
      assert.equal(100, ns.Days(7)[today - 2][1])
      assert.same({ 100 }, ns.DayWalls(7))
    end)

    it("counts a newest day from before today as a past day", function()
      ns.StoreDays(7, { [today - 2] = { 100 }, [today - 1] = { 300 } })
      assert.same({ 100, 300 }, ns.DayWalls(7))
      assert.equal(2, ns.DaysOfData(7))
      assert.same({ 300, today - 1 }, { ns.LatestWall(7) })
    end)
  end)

  describe("moving from the old format", function()
    local OLD = { [20800] = { 500, 400, 600, 10, 450, { [1] = 400, [4] = 600 } }, [20801] = { 550, 550, 550, 12, 500, { [2] = 550 } } }

    local function Copy(t)
      if type(t) ~= "table" then return t end
      local out = {}
      for k, v in pairs(t) do out[k] = Copy(v) end
      return out
    end

    local function Load(saved)
      ns, fire = addon.Load()
      _G.MarketWallDB = saved
      fire("ADDON_LOADED", addon.ADDON)
    end

    local realPrint = print
    local printed
    before_each(function()
      printed = {}
      _G.print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    end)
    after_each(function() _G.print = realPrint end)

    -- A bucket's records for a key, read as the addon reads them
    local function Days(bucket, key)
      ns.realmData = bucket
      local days = ns.Days(key)
      ns.realmData = nil
      return days
    end

    it("packs every realm bucket at load and marks the saved data version 2", function()
      Load({ realms = { ["6796-Alliance"] = { days = { [7] = Copy(OLD) } }, ["6796-Horde"] = { days = { ["9910:1199"] = Copy(OLD) } } } })
      local realms = MarketWallDB.realms
      assert.is_nil(realms["6796-Alliance"].days)
      assert.is_nil(realms["6796-Horde"].days)
      assert.same(OLD, Days(realms["6796-Alliance"], 7))
      assert.same(OLD, Days(realms["6796-Horde"], "9910:1199"))
      assert.equal(2, MarketWallDB.version)
    end)

    it("leaves packed data as it is on the next load", function()
      Load({ realms = { r = { days = { [7] = Copy(OLD) } } } })
      local packed = Copy(MarketWallDB)
      Load(Copy(packed))
      assert.same(packed, MarketWallDB)
    end)

    it("merges old records into packed ones, as after running an older version", function()
      Load({ realms = { r = { days = { [7] = Copy(OLD) } } } })
      local bucket = MarketWallDB.realms.r
      bucket.days = { [7] = { [20802] = { 600 } }, [8] = { [20802] = { 50 } } }
      Load(MarketWallDB)
      bucket = MarketWallDB.realms.r
      local merged = Copy(OLD)
      merged[20802] = { 600 }
      assert.same(merged, Days(bucket, 7))
      assert.same({ [20802] = { 50 } }, Days(bucket, 8))
      assert.is_nil(bucket.days)
    end)

    it("packs the rest of a bucket around a record it can't read, which it keeps aside", function()
      local broken = Copy(OLD)
      broken[20799] = { 500, "not a price" }
      Load({ realms = { r = { days = { [7] = Copy(OLD), [8] = broken, [9] = "not days" } } } })
      local bucket = MarketWallDB.realms.r
      assert.same(OLD, Days(bucket, 7))
      assert.same(OLD, Days(bucket, 8))
      assert.same({ [8] = { [20799] = { 500, "not a price" } }, [9] = "not days" }, bucket.days)
      assert.equal(2, MarketWallDB.version)

      -- a wall saved later into the packed records is kept by the next load
      ns.realmData = bucket
      local days = ns.Days(8)
      days[20801] = { 300 }
      ns.StoreDays(8, days)
      ns.realmData = nil
      Load(MarketWallDB)
      bucket = MarketWallDB.realms.r
      ns.realmData = bucket
      assert.same({ 300, 20801 }, { ns.LatestWall(8) })
      assert.equal(500, ns.Days(8)[20800][1])
      ns.realmData = nil
      assert.same({ [8] = { [20799] = { 500, "not a price" } }, [9] = "not days" }, bucket.days)
    end)

    it("keeps a bucket an error stops as it was, and loads on", function()
      local saved = { realms = { r = { days = { [7] = Copy(OLD) }, newest = { [7] = "not a record" } },
        other = { days = { [7] = Copy(OLD) } } } }
      Load(saved)
      local bucket = MarketWallDB.realms.r
      assert.same({ [7] = OLD }, bucket.days)
      assert.same({ [7] = "not a record" }, bucket.newest)
      assert.is_nil(bucket.history)
      assert.is_nil(MarketWallDB.realms.other.days)   -- other buckets still pack
      assert.equal(1, MarketWallDB.version)
      assert.truthy(printed[1]:find("Couldn't pack the price history of r", 1, true))
      assert.same({}, MarketWallDB.mobs)   -- the rest of the load went on
    end)
  end)
end)
