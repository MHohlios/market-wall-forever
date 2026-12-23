-- MarketWall: recording and reading history
local _, ns = ...
local W = ns.Wall
local B = ns.Bait

ns.ladders = {}   -- [price key] = { ladder=, total=, t=, kind=, auctions= } session only
ns.snipes = {}    -- the last full scan's candidates, before thresholds; session only
ns.dips = {}
ns.disenchants = {}

local D_WALL, D_LOW, D_HIGH, D_UNITS, D_MIN, D_PARTS = 1, 2, 3, 4, 5, 6
local WARN, GREY = ns.COLOR.WARN, ns.COLOR.GREY

ns.PART_NAMES = { "Night", "Morning", "Afternoon", "Evening" }   -- 0-6, 6-12, 12-18, 18-24 local time
ns.WDAY_NAMES = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local cycleCache = {}

local function PartOf(t)
  local hour = tonumber(date("%H", t)) or 0
  return math.floor(hour / 6) + 1
end
ns.PartOf = PartOf

-------------------------------------------------------------------------------
-- Daily records, as saved. r.newest[key] is an item's newest day, { day =, wall, low, high,
-- units, min, parts }, updated in place while it is recorded. r.history[key] packs the item's
-- earlier days into one string, oldest first, so the saved file holds a string per item rather
-- than a table per day. Read them with ns.Days, write them with ns.StoreDays.
--
-- A packed day is "day,wall,low,high,units,min,night,morning,afternoon,evening" in decimal,
-- every price but the wall as its difference from the wall, and empty when not recorded; days
-- are separated by ";". "20804,2250,0,0,12,-250,,0,0,;20805,12600,-9700,0,7,-1140,,-9700,-1140,0"
-------------------------------------------------------------------------------
local PACKED_DAY = "([^,;]*)" .. (",([^,;]*)"):rep(9)
local PACKED_WALL = "(%d+),(%d+)[^;]*"   -- a packed day's day and wall

local function Offset(price, wall)
  return price and tostring(price - wall) or ""
end

local function PackDay(day, d)
  local wall, parts = d[D_WALL], d[D_PARTS] or {}
  return table.concat({ day, wall, Offset(d[D_LOW], wall), Offset(d[D_HIGH], wall), d[D_UNITS] or "",
    Offset(d[D_MIN], wall), Offset(parts[1], wall), Offset(parts[2], wall), Offset(parts[3], wall),
    Offset(parts[4], wall) }, ",")
end

-- The days packed in a history string, oldest first: the day and wall as numbers, then the
-- record's other fields as packed. Builds no record, for readers that need only the walls.
local function PackedDays(text)
  local entries = text:gmatch(PACKED_DAY)
  return function()
    local day, wall, low, high, units, min, night, morning, afternoon, evening = entries()
    if day then return tonumber(day), tonumber(wall), low, high, units, min, night, morning, afternoon, evening end
  end
end

local function Price(offset, wall)
  local difference = tonumber(offset)
  return difference and wall + difference
end

local function UnpackDay(wall, low, high, units, min, ...)
  local d = { wall, Price(low, wall), Price(high, wall), tonumber(units), Price(min, wall) }
  for part = 1, 4 do
    local price = Price((select(part, ...)), wall)
    if price then
      d[D_PARTS] = d[D_PARTS] or {}
      d[D_PARTS][part] = price
    end
  end
  return d
end

-- A record's copy, carrying its day when given one
local function CopyRecord(d, day)
  local parts = d[D_PARTS] and { d[D_PARTS][1], d[D_PARTS][2], d[D_PARTS][3], d[D_PARTS][4] }
  return { day = day, d[D_WALL], d[D_LOW], d[D_HIGH], d[D_UNITS], d[D_MIN], parts }
end

-- { [day] = record } from one item's saved history and newest day, nil without any. Every
-- record is a copy.
local function Unpack(text, newest)
  if not newest then return nil end
  local days = { [newest.day] = CopyRecord(newest) }
  if text then
    for day, wall, low, high, units, min, night, morning, afternoon, evening in PackedDays(text) do
      days[day] = UnpackDay(wall, low, high, units, min, night, morning, afternoon, evening)
    end
  end
  return days
end

-- Saves one item's { [day] = record } into history and newest: a copy of the newest day, and
-- the others packed. Empty or nil days remove the item.
local function Store(history, newest, key, days)
  local order = {}
  for day in pairs(days or {}) do order[#order + 1] = day end
  table.sort(order)
  local last = table.remove(order)
  if not last then
    history[key], newest[key] = nil, nil
    return
  end
  local packed = {}
  for i, day in ipairs(order) do packed[i] = PackDay(day, days[day]) end
  history[key] = #packed > 0 and table.concat(packed, ";") or nil
  newest[key] = CopyRecord(days[last], last)
end

local function NumberOrNil(value)
  return value == nil or type(value) == "number"
end

-- Whether an old-format record holds numbers where its prices and units go, so it packs and
-- reads back as it was
local function Packable(day, d)
  if type(day) ~= "number" or type(d) ~= "table" or type(d[D_WALL]) ~= "number" then return false end
  for field = D_LOW, D_MIN do
    if not NumberOrNil(d[field]) then return false end
  end
  local parts = d[D_PARTS]
  if parts == nil then return true end
  if type(parts) ~= "table" then return false end
  for part = 1, 4 do
    if not NumberOrNil(parts[part]) then return false end
  end
  return true
end

-- Moves a realm bucket's daily records from the old format, a table per day in r.days, into
-- r.history and r.newest, merged with any already there: a day in both keeps the r.days record.
-- A record that can't be packed, which no reader could use either, stays in r.days, so it is
-- never lost and never replaces a packed day. The bucket switches in one step, so an error
-- part-way leaves it as it was, to be packed again at the next load.
function ns.PackRealmDays(r)
  if not r.days then return end
  local history, newest, unpackable = {}, {}, {}
  for key, text in pairs(r.history or {}) do history[key] = text end
  for key, record in pairs(r.newest or {}) do newest[key] = record end
  for key, days in pairs(r.days) do
    if type(days) == "table" then
      local merged, kept = Unpack(history[key], newest[key]) or {}, {}
      for day, d in pairs(days) do
        if Packable(day, d) then merged[day] = d else kept[day] = d end
      end
      Store(history, newest, key, merged)
      if next(kept) then unpackable[key] = kept end
    else
      unpackable[key] = days
    end
  end
  r.history, r.newest, r.days = history, newest, next(unpackable) and unpackable or nil
end

-- StatsFor by item: { history =, newest =, today =, baselineDays =, todayWall =, pastDays =, stats = }.
-- Past days change when expired, repaired or recorded for another day than today
-- (DaysChanged), so a scan recording today keeps them; an item with no past days is priced at
-- today's wall, so its stats follow that wall.
local statsCache = {}

local function DaysChanged(id)
  statsCache[id] = nil
  cycleCache[id] = nil
end

-- An item's daily records, { [day] = record }, or nil without history: a copy, saved again
-- only through ns.StoreDays.
function ns.Days(id)
  local r = ns.R()
  return Unpack(r.history[id], r.newest[id])
end

function ns.StoreDays(id, days)
  local r = ns.R()
  Store(r.history, r.newest, id, days)
  DaysChanged(id)
end

-- The first day of an item's history, nil without history
local function OldestDay(id)
  local r = ns.R()
  local text, newest = r.history[id], r.newest[id]
  if text then return tonumber(text:match("^%d+")) end
  return newest and newest.day
end

-- An item's daily walls from day `first` through day `last`, oldest first
local function WallsFrom(id, first, last)
  local r = ns.R()
  local text, newest, walls = r.history[id], r.newest[id], {}
  if text then
    for day, wall in text:gmatch(PACKED_WALL) do   -- every scan reads these, so only day and wall are parsed
      day = tonumber(day)
      if day >= first and day <= last then walls[#walls + 1] = tonumber(wall) end
    end
  end
  if newest and newest.day >= first and newest.day <= last then walls[#walls + 1] = newest[D_WALL] end
  return walls
end

local function TodayWall(id)
  local newest = ns.R().newest[id]
  return newest and newest.day == ns.Today() and newest[D_WALL] or nil
end

function ns.IsWatched(id)
  return ns.R().watch[id] ~= nil
end

function ns.Watch(id)
  local r = ns.R()
  if r.watch[id] then return end
  local entry = { added = time() }
  local cur = ns.ladders[id]
  local wall
  if cur then wall = W.Compute(cur.ladder, cur.total, ns.Cfg("wallShare"), ns.Cfg("wallMinUnits")) end
  if not wall then wall = TodayWall(id) end
  entry.buy, entry.sell = W.Suggest(wall, ns.StatsFor(id), ns.Cfg("ahCut"))
  r.watch[id] = entry
  if ns.RefreshUI then ns.RefreshUI() end
end

function ns.Unwatch(id)
  local r = ns.R()
  r.watch[id] = nil
  r.snaps[id] = nil
  if ns.RefreshUI then ns.RefreshUI() end
end

-- Chronological list of past daily walls within the baseline window, today excluded
function ns.DayWalls(id)
  local today = ns.Today()
  return WallsFrom(id, today - ns.Cfg("baselineDays"), today - 1)
end

-- An item's StatsFor entry, worked out again when its saved records are replaced, or the day
-- or the window changes
local function Baseline(id)
  local r = ns.R()
  local text, newest = r.history[id], r.newest[id]
  local today, baselineDays, todayWall = ns.Today(), ns.Cfg("baselineDays"), TodayWall(id)
  local cached = statsCache[id]
  local fresh = cached and cached.history == text and cached.newest == newest and cached.today == today
    and cached.baselineDays == baselineDays
    and (cached.todayWall == todayWall or (cached.stats.n > 0 and not cached.stats.firstScan))
  if not fresh then
    local walls = ns.DayWalls(id)
    cached = { history = text, newest = newest, today = today, baselineDays = baselineDays, todayWall = todayWall,
      pastDays = #walls, stats = W.Stats(walls, todayWall) }
    statsCache[id] = cached
  end
  return cached
end

-- Stats over past days; on an item's first day, over today's wall (see W.Stats). Shared: read only.
function ns.StatsFor(id)
  if not ns.R().newest[id] then return W.Stats({}) end
  return Baseline(id).stats
end

-- Days of data behind an item's numbers: past days in the baseline window, as ns.DayWalls
-- holds them, plus today
function ns.DaysOfData(id)
  if not ns.R().newest[id] then return 0 end
  return Baseline(id).pastDays + (TodayWall(id) and 1 or 0)
end

-- "Days before data is reliable", held to 1 through one day past the baseline window, the most
-- days of data an item can have
function ns.ReliableDaysMax()
  return ns.Cfg("baselineDays") + 1
end

function ns.ReliableDays()
  return math.max(1, math.min(ns.ReliableDaysMax(), ns.Cfg("minHistoryDays")))
end

-- True while an item has fewer days of data than "Days before data is reliable"
function ns.IsLowData(days)
  return days < ns.ReliableDays()
end

local function DaysText(days)
  return days .. (days == 1 and " day" or " days")
end

-- The flag shown in orange above an item's numbers while it is low on data; nil with no data or enough
function ns.LowDataText(days)
  if days == 0 or not ns.IsLowData(days) then return nil end
  return "Only " .. DaysText(days) .. " of data · treat these numbers as rough"
end

-- One hover line on an item's days of data
function ns.DataTip(days)
  if not ns.IsLowData(days) then return DaysText(days) .. " of data." end
  return "Only " .. DaysText(days) .. " of data; the normal price may be off."
end

-- "3 d", orange while low on data, grey after
function ns.DataBadge(days)
  return (ns.IsLowData(days) and WARN or GREY) .. days .. " d|r"
end

-- The badge and its line in one cell hover, such as the Watchlist's Normal range
function ns.DataBadgeTip(days)
  return "Data: " .. ns.DataBadge(days) .. "\n" .. ns.DataTip(days)
end

-- The orange " · N d" a list's Item cell ends with, and the line its hover adds, while the
-- item is low on data; nil for both otherwise
function ns.DataSuffix(days)
  if not ns.LowDataText(days) then return nil end
  return WARN .. " · " .. days .. " d|r"
end

function ns.LowDataTip(days)
  return ns.LowDataText(days) and ns.DataTip(days)
end

-- Weekly history is saved as one compact string per item: the first week's start day, then one
-- "wall,wall-low,high-wall" segment per consecutive week, all base 36, and an empty segment for a
-- week with no data. "fqx;2n9,1c,8;;2p1,0,3" is three weeks, the middle one missing.
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function Base36(n)
  local out = ""
  repeat
    local digit = n % 36
    out = DIGITS:sub(digit + 1, digit + 1) .. out
    n = (n - digit) / 36
  until n == 0
  return out
end

-- Weeks, oldest first, each { start=, wall=, low=, high= }, as one string; nil for none
function ns.PackWeeks(weeks)
  if #weeks == 0 then return nil end
  local first = weeks[1].start
  local segments = { Base36(first) }
  for _, week in ipairs(weeks) do
    local position = (week.start - first) / 7 + 2
    for i = #segments + 1, position - 1 do segments[i] = "" end
    segments[position] = Base36(week.wall) .. "," .. Base36(week.wall - week.low) .. "," .. Base36(week.high - week.wall)
  end
  return table.concat(segments, ";")
end

-- First day of the Monday-start week holding a day; day 0, 1 Jan 1970, was a Thursday
local function WeekStart(day)
  return day - (day + 3) % 7
end

-- The weeks in a packed string, oldest first, skipping missing weeks. Empty when the string is
-- missing or malformed.
function ns.UnpackWeeks(text)
  if type(text) ~= "string" then return {} end
  local weeks, start = {}, nil
  for segment in (text .. ";"):gmatch("([^;]*);") do
    if not start then
      start = tonumber(segment, 36)
      if not start or WeekStart(start) ~= start then return {} end
    else
      if segment ~= "" then
        local wall, below, above = segment:match("^(%w+),(%w+),(%w+)$")
        wall, below, above = tonumber(wall or "", 36), tonumber(below or "", 36), tonumber(above or "", 36)
        if not (wall and below and above) then return {} end
        weeks[#weeks + 1] = { start = start, wall = wall, low = wall - below, high = wall + above }
      end
      start = start + 7
    end
  end
  return weeks
end

-- Unpacked weekly history for the chart, parsed again only when the saved string changes
local weekCache = {}   -- [itemID] = { text =, weeks = }
local function CachedWeeks(id)
  local text = ns.R().weeks[id]
  local cached = weekCache[id]
  if not cached or cached.text ~= text then
    cached = { text = text, weeks = ns.UnpackWeeks(text) }
    weekCache[id] = cached
  end
  return cached.weeks
end

-- Points for the chart: per-scan snapshots when we have them, otherwise one point per day.
-- withHistory first adds the weekly points, at mid-week, then the daily points from before the first snapshot.
function ns.Series(id, withHistory)
  local r = ns.R()
  local out = {}
  if withHistory then
    for i, week in ipairs(CachedWeeks(id)) do
      out[i] = { t = ns.DayStart(week.start) + 3.5 * 86400, w = week.wall }
    end
  end
  local snaps = r.snaps[id]
  local useSnaps = snaps and #snaps >= 2
  local days = (withHistory or not useSnaps) and ns.Days(id)
  if days then
    local before = useSnaps and ns.DayOf(snaps[1][1]) or math.huge
    local keys = {}
    for day in pairs(days) do
      if day < before then keys[#keys + 1] = day end
    end
    table.sort(keys)
    for _, day in ipairs(keys) do
      local d = days[day]
      out[#out + 1] = { t = ns.DayStart(day) + 43200, w = d[D_WALL], m = d[D_MIN], q = d[D_UNITS] }
    end
  end
  if useSnaps then
    for i = 1, #snaps do
      out[#out + 1] = { t = snaps[i][1], w = snaps[i][2], m = snaps[i][3], q = snaps[i][4] }
    end
  end
  return out
end

local function Median(values)
  table.sort(values)
  return W.Percentile(values, 0.5)
end

-- Folds an item's daily records from whole weeks before `cutoff` into one weekly point each:
-- the median, lowest and highest wall. A week straddling the cutoff waits until all its days
-- have passed it. A folded week replaces a saved one with the same start. Keeps the newest
-- retainWeeks weeks.
function ns.FoldWeeks(id, cutoff)
  local r = ns.R()
  local limit = WeekStart(cutoff)   -- days before it sit in whole weeks before the cutoff
  -- checked first, as every recorded item comes through here on each scan
  if OldestDay(id) >= limit then return end

  local days = ns.Days(id)
  local expired = {}   -- [week start] = daily records
  for day, d in pairs(days) do
    if day < limit then
      local week = WeekStart(day)
      expired[week] = expired[week] or {}
      table.insert(expired[week], d)
      days[day] = nil
    end
  end

  local byStart = {}
  for _, week in ipairs(ns.UnpackWeeks(r.weeks[id])) do byStart[week.start] = week end
  for start, records in pairs(expired) do
    local walls, low, high = {}, math.huge, 0
    for i, d in ipairs(records) do
      walls[i] = d[D_WALL]
      low, high = math.min(low, d[D_LOW]), math.max(high, d[D_HIGH])
    end
    byStart[start] = { start = start, wall = ns.Round(Median(walls)), low = low, high = high }
  end
  local weeks = {}
  for _, week in pairs(byStart) do weeks[#weeks + 1] = week end
  table.sort(weeks, function(a, b) return a.start < b.start end)
  local oldest = weeks[#weeks].start - (ns.Cfg("retainWeeks") - 1) * 7
  while weeks[1].start < oldest do table.remove(weeks, 1) end
  r.weeks[id] = ns.PackWeeks(weeks)
  ns.StoreDays(id, days)
end

-- The record of `day` to update in place. A day before the item's newest comes with the item's
-- days, to pass to ns.StoreDays once updated; a later day first packs the newest into history.
local function RecordedDay(id, day)
  local r = ns.R()
  local newest = r.newest[id]
  if newest and day < newest.day then
    local days = ns.Days(id)
    days[day] = days[day] or {}
    return days[day], days
  end
  if not newest or day > newest.day then
    if newest then
      local entry, text = PackDay(newest.day, newest), r.history[id]
      r.history[id] = text and text .. ";" .. entry or entry
    end
    newest = { day = day }
    r.newest[id] = newest
  end
  return newest
end

-- Record one observation of an item's listings. Returns wall, minPrice.
function ns.Record(id, ladder, total, t)
  local r = ns.R()
  local wall, minPrice = W.Compute(ladder, total, ns.Cfg("wallShare"), ns.Cfg("wallMinUnits"))
  local watched = r.watch[id]
  if not wall then
    if watched then watched.cur = { t = t, q = 0, under = 0, cost = 0 } end
    return nil, nil
  end

  -- every item with a wall gets a day, however few units are listed: thin items are priced
  -- by these days (ns.ValuationWall)
  local today = ns.DayOf(t)
  local d, days = RecordedDay(id, today)
  d[D_WALL] = wall
  d[D_LOW] = math.min(d[D_LOW] or wall, wall)
  d[D_HIGH] = math.max(d[D_HIGH] or wall, wall)
  d[D_UNITS] = total
  d[D_MIN] = minPrice
  -- wall price per part of the day, for day/night and weekday patterns
  local parts = d[D_PARTS]
  if not parts then parts = {} d[D_PARTS] = parts end
  parts[PartOf(t)] = wall
  if days then ns.StoreDays(id, days) end
  cycleCache[id] = nil
  if today ~= ns.Today() then DaysChanged(id) end   -- recorded for another day than today
  if watched then
    local cutoff = today - 365
    if OldestDay(id) < cutoff then
      local kept = ns.Days(id)
      for day in pairs(kept) do
        if day < cutoff then kept[day] = nil end
      end
      ns.StoreDays(id, kept)
    end
  else
    ns.FoldWeeks(id, today - ns.Cfg("retainDays"))
  end

  if watched then
    local snaps = r.snaps[id]
    if not snaps then snaps = {} r.snaps[id] = snaps end
    snaps[#snaps + 1] = { t, wall, minPrice, total }
    local max = ns.Cfg("maxSnaps")
    while #snaps > max do table.remove(snaps, 1) end
    local under, cost = 0, 0
    if watched.buy then under, cost = W.UnitsUnder(ladder, watched.buy) end
    watched.cur = { t = t, w = wall, m = minPrice, q = total, under = under, cost = cost }
  end
  return wall, minPrice
end

-------------------------------------------------------------------------------
-- One-time repair: live item searches once divided each row's unit price by its quantity, and
-- recorded those walls into the days. Repairs the days that show it.
-------------------------------------------------------------------------------
-- 2026-11-22, the day a divided wall was first seen; low days before it are real full-scan swings
local REPAIR_FROM_DAY = 20779
local REPAIR_MIN_OTHERS = 3
local REPAIR_FRACTION = 1 / 5
local REPAIR_SPREAD = 5   -- a day's high at least this many times its low: a correct value beside a divided one

-- Under this a wall on the day was divided: a fifth of the median wall of the item's other
-- days. Nil while fewer than REPAIR_MIN_OTHERS other days remain to compare against.
local function DividedUnder(days, day)
  local others = {}
  for other, d in pairs(days) do
    if other ~= day then others[#others + 1] = d[D_WALL] end
  end
  if #others < REPAIR_MIN_OTHERS then return nil end
  return Median(others) * REPAIR_FRACTION
end

-- Removes an item's snapshots from the day with a wall under `under`
local function DropSnaps(snaps, day, under)
  for i = #(snaps or {}), 1, -1 do
    if ns.DayOf(snaps[i][1]) == day and snaps[i][2] < under then table.remove(snaps, i) end
  end
end

-- Repairs one day from the correct value saved beside the divided one, its high. A divided
-- wall becomes the high, and so does its lowest price, which was divided with it. Divided day
-- parts and snapshots are dropped, and the low is reset from what remains.
local function RepairDay(d, snaps, day, under)
  if d[D_WALL] < under then d[D_WALL], d[D_MIN] = d[D_HIGH], d[D_HIGH] end
  DropSnaps(snaps, day, under)
  local low = d[D_WALL]
  for part, wall in pairs(d[D_PARTS] or {}) do
    if wall < under then d[D_PARTS][part] = nil else low = math.min(low, wall) end
  end
  d[D_LOW] = low
end

-- Days from REPAIR_FROM_DAY that saved a divided wall beside a correct one: { [day] = under }.
-- The low, the lowest wall saved that day, is under a fifth of the other days' median, and the
-- high is at least REPAIR_SPREAD times it. A day with one low observation is a real decline.
local function DividedDays(days)
  local found = {}
  for day, d in pairs(days) do
    local under = day >= REPAIR_FROM_DAY and DividedUnder(days, day)
    if under and d[D_LOW] < under and d[D_HIGH] >= REPAIR_SPREAD * d[D_LOW] then found[day] = under end
  end
  return found
end

-- Runs once per realm bucket. Commodities never went through the divided path and are left
-- alone; an item whose stack size is still loading waits for a later call, at login or when
-- the auction house opens. Returns the days repaired, and the items they belonged to.
function ns.RepairDividedWalls()
  local r = ns.R()
  if r.dividedWallsRepaired == true then return 0, 0 end
  local ids = r.dividedWallsRepaired or r.newest   -- after the first pass, only the items waiting
  local waiting, repaired, items = {}, 0, 0
  for id in pairs(ids) do
    local days, snaps = ns.Days(id), r.snaps[id]
    local divided = days and DividedDays(days) or {}
    if next(divided) then
      local commodity = ns.IsCommodity(id)
      if commodity == nil then
        waiting[id] = true
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(ns.BaseID(id)) end
      elseif not commodity then
        for day, under in pairs(divided) do
          RepairDay(days[day], snaps, day, under)
          repaired = repaired + 1
        end
        ns.StoreDays(id, days)
        items = items + 1
      end
    end
  end
  r.dividedWallsRepaired = next(waiting) and waiting or true
  return repaired, items
end

-- Stackable items trade as commodities: one price per unit, cheapest units sold first.
-- Nil while the game has not loaded the item's info yet.
function ns.IsCommodity(key)
  local id = ns.BaseID(key)
  local stack = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
  if not stack and GetItemInfo then stack = select(8, GetItemInfo(id)) end
  if not stack then return nil end
  return stack > 1
end

-- Track whether an item's cheapest level looks like bait. Runs on every full scan and live search.
-- isCommodity: true when the caller already knows (a commodity search), else it is looked up.
-- While that is unknown the record stays as it was, so an uncached item keeps its history.
function ns.UpdateBait(id, ladder, wall, stats, t, isCommodity)
  local commodity = isCommodity or ns.IsCommodity(id)
  if commodity == nil then return end
  local r = ns.R()
  if not commodity then
    r.bait[id] = nil
    return
  end
  -- A record that no longer qualifies comes back nil, which clears its saved flag
  local minUnder = B.MinUnder(ns.Cfg("baitMinUnder"))
  r.bait[id] = B.Update(r.bait[id], ladder, wall, stats, minUnder, t)
end

-- After a full scan: drop every record that scan did not refresh, such as an item no longer
-- listed or one kept while its info was uncached, so no record outlives the scan's settings.
function ns.ClearStaleBait(stamp)
  local bait = ns.R().bait
  for id, record in pairs(bait) do
    if record.last < stamp then bait[id] = nil end
  end
end

-- One item's snipe and dip candidates in a full scan, each nil when it is not one. Candidates
-- pass no thresholds yet: any profitable snipe, any dip under the normal price, at any supply.
-- The lists apply the thresholds when shown (ns.PassesSnipe, ns.PassesDip). Call after
-- ns.Record, with ns.StatsFor: on an item's first scan, snipes resell at today's wall and
-- nothing can dip yet.
function ns.FullScanDeals(id, ladder, total, wall, minPrice, stats, cut)
  local days = ns.DaysOfData(id)
  local snipe, dip
  local ref = stats.median and math.min(wall, stats.median) or wall
  local units, cost, profit, discount = W.Snipe(ladder, wall, cut, ref)
  if units > 0 then
    snipe = { id = id, wall = wall, min = minPrice, units = units, cost = cost, profit = profit, discount = discount, total = total, days = days }
  end
  if W.IsDip(wall, stats, 0, cut) then
    dip = { id = id, wall = wall, median = stats.median, under = 1 - wall / stats.median, total = total, days = days,
      profit = stats.median * (1 - cut) - wall }
  end
  return snipe, dip
end

-- Whether a candidate passes the thresholds in Settings, as they are now
function ns.PassesSnipe(s)
  return s.total >= ns.Cfg("minSupply") and s.profit >= ns.Cfg("minSnipeProfit")
    and s.discount >= ns.Cfg("minSnipeDiscount")
end

function ns.PassesDip(d)
  return d.total >= ns.Cfg("minSupply") and d.wall <= d.median * (1 - ns.Cfg("dipPct"))
end

-- The entries of a list that pass, in its order
function ns.Passing(list, passes)
  local out = {}
  for _, entry in ipairs(list) do
    if passes(entry) then out[#out + 1] = entry end
  end
  return out
end

-- The last full scan's lists never change once set, so what passes them is worked out again
-- only when a list is replaced or one of the settings its test reads changes
local passingCache = setmetatable({}, { __mode = "k" })   -- [list] = { passes =, settings =, entries = }

local function CachedPassing(list, passes, settings)
  local values = {}
  for i, key in ipairs(settings) do values[i] = tostring(ns.Cfg(key)) end
  values = table.concat(values, " ")
  local cached = passingCache[list]
  if not (cached and cached.passes == passes and cached.settings == values) then
    cached = { passes = passes, settings = values, entries = ns.Passing(list, passes) }
    passingCache[list] = cached
  end
  return cached.entries
end

-- The snipes and dips the lists show: the last full scan's candidates that pass the thresholds
-- as they are now, in its order. Shared: callers read them, never change them.
function ns.PassingSnipes()
  return CachedPassing(ns.snipes, ns.PassesSnipe, { "minSupply", "minSnipeProfit", "minSnipeDiscount" })
end

function ns.PassingDips()
  return CachedPassing(ns.dips, ns.PassesDip, { "minSupply", "dipPct" })
end

-- Status for a watched item: "buy", "sell", "normal" or "nodata"
function ns.WatchStatus(id)
  local entry = ns.R().watch[id]
  local cur = entry and entry.cur
  if not cur or not cur.w then return "nodata" end
  if (cur.under or 0) > 0 then return "buy" end
  if entry.sell and cur.w >= entry.sell then return "sell" end
  return "normal"
end

-- Recompute "units under" after the buy threshold changes
function ns.RecalcWatch(id)
  local entry = ns.R().watch[id]
  local held = ns.ladders[id]
  if entry and entry.cur and held and entry.buy then
    entry.cur.under, entry.cur.cost = W.UnitsUnder(held.ladder, entry.buy)
  end
end

function ns.AddPosition(id, qty, cost)
  local r = ns.R()
  local pos = r.pos[id] or { qty = 0, cost = 0 }
  pos.qty = pos.qty + qty
  pos.cost = pos.cost + cost
  r.pos[id] = pos
  r.buys[#r.buys + 1] = { t = time(), id = id, qty = qty, unit = ns.Round(cost / qty), total = cost }
  -- running totals for the summary printed when the auction house closes
  local session = ns.session
  session.buys = session.buys + 1
  session.qty = session.qty + qty
  session.cost = session.cost + cost
  ns.Shopping.Bought(id, qty)
  local entry = r.watch[id]
  local sell = (entry and entry.sell) or (entry and entry.cur and entry.cur.w)
  if sell then session.resale = session.resale + qty * sell * (1 - ns.Cfg("ahCut")) end
end

-- Day/night and day-of-week pattern for an item. Cached until the item is recorded again.
function ns.Cycle(id)
  if cycleCache[id] then return cycleCache[id] end
  local days = ns.Days(id)
  local obs = {}
  if days then
    for day, record in pairs(days) do
      local parts = record[D_PARTS]
      if parts then
        local wday = tonumber(date("%w", ns.DayStart(day) + 43200)) + 1
        for part, wall in pairs(parts) do
          obs[#obs + 1] = { day = day, part = part, wday = wday, w = wall }
        end
      end
    end
  end
  local result = W.Cycle(obs)
  cycleCache[id] = result
  return result
end

-- The most recent recorded wall price and its day, or nil when the item has no history
function ns.LatestWall(id)
  local newest = ns.R().newest[id]
  if newest then return newest[D_WALL], newest.day end
end

local THIN_PRICE_DAYS = 30

-- A thin item's price by item: { history =, newest =, latest =, today =, price = }, worked out
-- again when its saved records, its latest wall or the day change
local thinPriceCache = {}

local function ThinPrice(id, latest)
  local r = ns.R()
  local text, newest, today = r.history[id], r.newest[id], ns.Today()
  local cached = thinPriceCache[id]
  if not (cached and cached.history == text and cached.newest == newest and cached.latest == latest
    and cached.today == today) then
    local walls = WallsFrom(id, today - THIN_PRICE_DAYS + 1, math.huge)
    cached = { history = text, newest = newest, latest = latest, today = today,
      price = #walls == 0 and latest or ns.Round(Median(walls)) }
    thinPriceCache[id] = cached
  end
  return cached.price
end

-- The wall MarketWall's valuations price an item at, and whether its market is supplied
-- (r.supplied). A supplied item is priced at its latest wall. A thin one is priced at the
-- median of its daily walls over the last 30 days, so one hopeful listing does not set its
-- price, or at its latest wall when it has no day that recent. Nil without history.
function ns.ValuationWall(id)
  local supplied = ns.R().supplied[id] == true
  local latest = ns.LatestWall(id)
  if not latest or supplied then return latest, supplied end
  return ThinPrice(id, latest), false
end

-- How a price compares with the item's median wall: the difference (-0.1 is 10% under)
-- and "low", "high" or "normal". Nil when the item has no wall in the baseline window.
function ns.Versus(price, stats)
  if not price or stats.n == 0 then return nil end
  local diff = price / stats.median - 1
  return diff, (diff < -0.03 and "low") or (diff > 0.03 and "high") or "normal"
end

function ns.VersusText(diff, word)
  local colored = word == "low" and (ns.COLOR.BUY .. "low|r") or word
  return string.format("%+d%% (%s)", ns.Round(diff * 100), colored)
end
