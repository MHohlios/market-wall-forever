-- MarketWall: the shopping and keep list. Each item has one keep rule: how many to keep (a
-- number, or ALL), and whether Buy next restocks it up to that from the auction house. The Sell
-- page and vendor marks offer only the units above Keep. Purchases go through Buy.lua.
local _, ns = ...
local W = ns.Wall

local Shopping = {}
ns.Shopping = Shopping

local MAX_OVER_WALL = 1.25   -- Max each starts 25% over the item's wall
Shopping.ALL = "all"         -- Keep All: never sold, never bought

-- One item's shortfall and what buying it costs. max: the most to pay for one unit, or nil;
-- held: the item's live listings (ns.ladders), or nil before a search. status is "stocked",
-- "notlisted" (a search found nothing), "setmax", "unscanned", or "buyable", where units and
-- cost are the cheapest units at or under max, fewer than toBuy when not enough are listed.
function Shopping.Plan(keep, have, max, held)
  local plan = { toBuy = math.max(0, keep - have), units = 0, cost = 0 }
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

-- Units in your bags, and with withBank the bank too. A suffixed item counts every suffix: the
-- game counts by item ID.
local function Count(key, withBank)
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount   -- newer clients keep it only in C_Item
  return count(ns.BaseID(key), withBank) or 0
end

-- Purchases wait in the mailbox, so after one the bags and bank should reach this count:
-- [price key] = units. Kept until they do, for this game session only. seen holds the real
-- count last read while waiting, so units sold or used meanwhile come off the expected count.
local expected, seen = {}, {}

-- Have: the bags and bank, or the count expected once bought units arrive, whichever is more
local function Have(key)
  local count = Count(key, true)
  if expected[key] and count < seen[key] then expected[key] = expected[key] - (seen[key] - count) end
  if expected[key] and count < expected[key] then
    seen[key] = count
    return expected[key]
  end
  expected[key], seen[key] = nil, nil
  return count
end
Shopping.Have = Have

-- Bags or bank changed: lower each expected count by the units sold or used while waiting, and
-- forget each the real one has reached, so units used after the mail arrives count as gone even
-- while the tab is closed
function Shopping.BagsChanged()
  for key in pairs(expected) do Have(key) end
end

-- Every purchase through MarketWall (ns.AddPosition); only listed items are tracked
function Shopping.Bought(key, qty)
  if ns.R().shopping[key] then
    expected[key], seen[key] = Have(key) + qty, Count(key, true)
  end
end

-- Units to sell beyond a keep rule: the bag units over Keep, where Keep counts have (bags and
-- bank). Keep All sells none.
function Shopping.SellableUnits(bags, have, keep)
  if keep == Shopping.ALL then return 0 end
  return math.max(0, math.min(bags, have - keep))
end

-- An item's units to sell: all of bags without a keep rule. bags defaults to the game's count
-- in your bags.
function Shopping.Sellable(key, bags)
  bags = bags or Count(key)
  local entry = ns.R().shopping[key]
  if not entry then return bags end
  return Shopping.SellableUnits(bags, Have(key), entry.keep)
end

-- Units of an item in the bank
function Shopping.InBank(key)
  return Count(key, true) - Count(key)
end

-- Lists saved before keep rules held only Want: each becomes Keep = Want with Restock on
function Shopping.Migrate(list)
  for _, entry in pairs(list) do
    if entry.keep == nil then
      entry.keep, entry.restock, entry.want = entry.want, true, nil
    end
  end
end

-- A Restock-off item's row: nothing to buy, and the units over Keep left for Sell, or none with
-- Keep All
local function KeptPlan(keep, have)
  local plan = { toBuy = 0, units = 0, cost = 0, status = "kept" }
  if keep ~= Shopping.ALL then plan.extra = math.max(0, have - keep) end
  return plan
end

-- The list, Restock-on items first, each part in the order it was added: each item's plan with
-- its key, keep, restock, have and max. The first plan Buy next acts on is marked next.
function Shopping.Plans()
  local plans = {}
  for key, entry in pairs(ns.R().shopping) do
    local have, max = Have(key), Shopping.MaxEach(entry, (ns.ValuationWall(key)))
    local plan
    if entry.restock then
      plan = Shopping.Plan(entry.keep, have, max, ns.ladders[key])
    else
      plan = KeptPlan(entry.keep, have)
    end
    plan.key, plan.keep, plan.restock, plan.have, plan.max, plan.added = key, entry.keep, entry.restock, have, max, entry.added
    plans[#plans + 1] = plan
  end
  table.sort(plans, function(a, b)
    if a.restock ~= b.restock then return a.restock end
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
  if not list[key] then list[key] = { keep = 1, restock = true, added = time() } end
end

function Shopping.Remove(key)
  ns.R().shopping[key] = nil
end

-- Sets an item's keep rule, adding it to the list when new. Keep All is never restocked.
function Shopping.SetRule(key, keep, restock)
  local list = ns.R().shopping
  list[key] = list[key] or { added = time() }
  list[key].keep, list[key].restock = keep, restock == true and keep ~= Shopping.ALL
end

-- Restocks an item up to what you have plus n. An item that already has a rule, Keep All or
-- any other, keeps it unchanged. Returns the new rule's Keep, or nil when the item had a rule.
function Shopping.AddRestock(key, n)
  if ns.R().shopping[key] then return nil end
  local keep = Have(key) + n
  Shopping.SetRule(key, keep, true)
  return keep
end

-- Restock rules for the reagents you're short (Crafting.ForCrafts's): each one's Keep becomes
-- its need, or the Keep it had when that is more, with Restock on. A Keep All rule is left alone.
-- Returns the reagents whose rule was set, in order.
function Shopping.AddMissing(reagents)
  local list, added = ns.R().shopping, {}
  for _, reagent in ipairs(reagents) do
    local entry = list[reagent.id]
    if reagent.short > 0 and not (entry and entry.keep == Shopping.ALL) then
      Shopping.SetRule(reagent.id, math.max(entry and entry.keep or 0, reagent.need), true)
      added[#added + 1] = reagent
    end
  end
  return added
end

-- Keep typed as a whole number, or "All" in any case; nil for anything else
function Shopping.ParseKeep(text)
  text = strtrim(text)
  if text:lower() == Shopping.ALL then return Shopping.ALL end
  local keep = tonumber(text)
  if keep and keep >= 0 then return math.floor(keep) end
end

-- An edit to an item removed while it was being typed changes nothing
function Shopping.SetKeep(key, keep)
  local entry = ns.R().shopping[key]
  if entry then Shopping.SetRule(key, keep, entry.restock) end
end

function Shopping.SetRestock(key, restock)
  local entry = ns.R().shopping[key]
  if entry then Shopping.SetRule(key, entry.keep, restock) end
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
