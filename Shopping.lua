-- MarketWall: the shopping list. A base loadout of items, each with how many you want on hand,
-- and what buying the shortfall from the auction house costs. Purchases go through Buy.lua.
local _, ns = ...
local W = ns.Wall

local Shopping = {}
ns.Shopping = Shopping

local MAX_OVER_WALL = 1.25   -- Max each starts 25% over the item's wall

-- One item's shortfall and what buying it costs. max: the most to pay for one unit, or nil;
-- held: the item's live listings (ns.ladders), or nil before a search. status is "stocked",
-- "notlisted" (a search found nothing), "setmax", "unscanned", or "buyable", where units and
-- cost are the cheapest units at or under max, fewer than toBuy when not enough are listed.
function Shopping.Plan(want, have, max, held)
  local plan = { toBuy = math.max(0, want - have), units = 0, cost = 0 }
  plan.cheapest = held and held.ladder[1] and held.ladder[1].p
  if plan.toBuy == 0 then
    plan.status = "stocked"
  elseif held and not plan.cheapest then
    plan.status = "notlisted"
  elseif not max then
    plan.status = "setmax"
  elseif not held then
    plan.status = "unscanned"
  else
    -- prices are whole copper, so under max + 1 is at most max
    plan.units, plan.cost = W.UnitsUnder(held.ladder, max + 1, plan.toBuy)
    plan.status = "buyable"
  end
  return plan
end

-- Whether Buy next acts on a plan. An unscanned item counts: Buy next searches it first.
function Shopping.Buyable(plan)
  return plan.status == "unscanned" or (plan.status == "buyable" and plan.units > 0)
end

-- Max each: the one you set, else 25% over the wall, else nil
function Shopping.MaxEach(entry, wall)
  if entry.max then return entry.max end
  if wall then return math.ceil(wall * MAX_OVER_WALL) end
end

-- What Buy next would still buy: how many items, and their cost at the cheapest prices within max
function Shopping.Total(plans)
  local items, cost = 0, 0
  for _, plan in ipairs(plans) do
    if plan.cost > 0 then items, cost = items + 1, cost + plan.cost end
  end
  return items, cost
end

-- Units in your bags and bank. A suffixed item counts every suffix: the game counts by item ID.
local function Count(key)
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount   -- newer clients keep it only in C_Item
  return count(ns.BaseID(key), true) or 0
end

-- Purchases wait in the mailbox, so after one the bags and bank should reach this count:
-- [price key] = units. Kept until they do, for this game session only.
local expected = {}

-- Have: the bags and bank, or the count expected once bought units arrive, whichever is more
local function Have(key)
  local count = Count(key)
  if expected[key] and count < expected[key] then return expected[key] end
  expected[key] = nil
  return count
end

-- Bags or bank changed: forget each expected count the real one has reached, so units used
-- after the mail arrives count as gone even while the tab is closed
function Shopping.BagsChanged()
  for key in pairs(expected) do Have(key) end
end

-- Every purchase through MarketWall (ns.AddPosition); only listed items are tracked
function Shopping.Bought(key, qty)
  if ns.R().shopping[key] then expected[key] = Have(key) + qty end
end

-- The list in the order it was added, each item's plan with its key, want, have and max. The
-- first plan Buy next acts on is marked next.
function Shopping.Plans()
  local plans = {}
  for key, entry in pairs(ns.R().shopping) do
    local have, max = Have(key), Shopping.MaxEach(entry, (ns.ValuationWall(key)))
    local plan = Shopping.Plan(entry.want, have, max, ns.ladders[key])
    plan.key, plan.want, plan.have, plan.max, plan.added = key, entry.want, have, max, entry.added
    plans[#plans + 1] = plan
  end
  table.sort(plans, function(a, b)
    if a.added ~= b.added then return a.added < b.added end
    return ns.KeyLess(a.key, b.key)
  end)
  for _, plan in ipairs(plans) do
    if Shopping.Buyable(plan) then
      plan.next = true
      break
    end
  end
  return plans
end

function Shopping.Next(plans)
  for _, plan in ipairs(plans) do
    if plan.next then return plan end
  end
end

function Shopping.Add(key)
  local list = ns.R().shopping
  if not list[key] then list[key] = { want = 1, added = time() } end
end

function Shopping.Remove(key)
  ns.R().shopping[key] = nil
end

-- An edit to an item removed while it was being typed changes nothing
function Shopping.SetWant(key, want)
  local entry = ns.R().shopping[key]
  if entry then entry.want = want end
end

-- max: copper, or nil to go back to 25% over the wall
function Shopping.SetMax(key, max)
  local entry = ns.R().shopping[key]
  if entry then entry.max = max end
end

-- Buys the next item's shortfall at or under its max, with BuyUnder's checks and confirm
function Shopping.BuyNext()
  local plan = Shopping.Next(Shopping.Plans())
  if not plan then
    ns.Print("Nothing on your shopping list can be bought right now.")
    return
  end
  ns.BuyUnder(plan.key, plan.max + 1, plan.toBuy)
end

-- Live listings for every item still short
function Shopping.ScanList()
  local keys = {}
  for _, plan in ipairs(Shopping.Plans()) do
    if plan.toBuy > 0 then keys[#keys + 1] = plan.key end
  end
  if #keys == 0 then
    ns.Print("Everything on your shopping list is stocked.")
    return
  end
  ns.StartWatchScan(keys)
end
