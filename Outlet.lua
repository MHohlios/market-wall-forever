-- MarketWall: the best outlet for one unit of an item: the auction house, a vendor or
-- disenchanting, after the auction house's fees. Mob values' lenses (Mobs.lua), farm sessions,
-- the item tooltip and the Sell page's bag groups share this rule, so they never disagree. Two
-- options sit outside it: conversions (Outlet.CONVERSIONS), which only the item tooltip weighs,
-- and opening a container (Containers.lua), which only mob values count.
local _, ns = ...

local Outlet = {}
ns.Outlet = Outlet

Outlet.AUCTION, Outlet.DISENCHANT, Outlet.VENDOR, Outlet.NO_DATA = "auction", "disenchant", "vendor", "nodata"

-- What selling at a listed price leaves: the price after the cut, less the deposit. The game
-- refunds the deposit when the auction sells, so this is the worst case.
function Outlet.Net(listed, cut, deposit)
  return listed * (1 - cut) - deposit
end

-- One unit's worth through each outlet, and the best of them.
-- p: vendor (copper or nil), wall (in game ns.ValuationWall's, nil without history), supplied (the
-- wall has real supply behind it), disenchant (its materials' walls, nil when not counted),
-- disenchantDeposit (the deposits to list those materials), cut, deposit (per unit). Deposits
-- are 0 when left out.
-- Returns vendor; auction, the wall after the cut and deposit (nil without a wall); market, the
-- Market lens (auction, 0 without a wall); gathered, the better of vendor and market; disenchant
-- after the cut and deposits on its materials; best; outlet; and thin, true when the wall has no
-- real supply behind it. A thin market is still trusted; callers that show it say it is thin.
function Outlet.Values(p)
  local vendor = p.vendor or 0
  local auction = p.wall and Outlet.Net(p.wall, p.cut, p.deposit or 0)
  local thin = auction ~= nil and not p.supplied
  local market = auction or 0
  local gathered = math.max(vendor, market)
  local disenchant = p.disenchant and Outlet.Net(p.disenchant, p.cut, p.disenchantDeposit or 0) or nil
  local best = disenchant and math.max(gathered, disenchant) or gathered

  local outlet
  if not p.wall then
    outlet = Outlet.NO_DATA
  elseif disenchant and disenchant > gathered then
    outlet = Outlet.DISENCHANT
  elseif market > vendor then
    outlet = Outlet.AUCTION
  else
    outlet = Outlet.VENDOR
  end
  return { vendor = vendor, auction = auction, market = market, gathered = gathered,
    disenchant = disenchant, best = best, outlet = outlet, thin = thin }
end

-- Outlet.Values for an item at prices (Mobs.GamePrices or a test's) and options (cut,
-- disenchant). deposit: the real one for one unit, or nil for prices.deposit's estimate.
function Outlet.Priced(prices, opts, id, deposit)
  local wall, supplied = prices.wall(id)
  local disenchant, disenchantDeposit
  if opts.disenchant then disenchant, disenchantDeposit = prices.disenchant(id) end
  return Outlet.Values({ vendor = prices.vendor(id), wall = wall, supplied = supplied,
    disenchant = disenchant, disenchantDeposit = disenchantDeposit, cut = opts.cut,
    deposit = deposit or prices.deposit(id) })
end

-- Outlet.Values for items in game, at the mob values' prices and disenchanting setting, read
-- once for a whole bag: returns a function of the item ID and, when known, its real deposit for
-- one unit.
function Outlet.Game()
  local prices, opts = ns.Mobs.GamePrices(), ns.Mobs.GameOptions()
  return function(id, deposit)
    return Outlet.Priced(prices, opts, id, deposit)
  end
end

-- Conversions -------------------------------------------------------------------------------

-- Raw materials one single-input recipe turns into a product that sells: [input ID] = the
-- product, how many inputs make one, and what to call each. Two-input recipes (Bronze, Steel)
-- are left out. Classic Era recipe data, from wowhead.com/classic/spell=<id>: smelting 2657,
-- 3304, 2658, 3307, 3308, 10097, 10098, 16153, 14891; tailoring 2963, 2964, 3839, 3865, 18401.
local function Smelt(bar, ores) return { product = bar, inputs = ores or 1, input = "ore", output = "bar" } end
local function Weave(bolt, cloth) return { product = bolt, inputs = cloth, input = "cloth", output = "bolt" } end

Outlet.CONVERSIONS = {
  [2770] = Smelt(2840),        -- Copper Ore → Copper Bar
  [2771] = Smelt(3576),        -- Tin Ore → Tin Bar
  [2775] = Smelt(2842),        -- Silver Ore → Silver Bar
  [2772] = Smelt(3575),        -- Iron Ore → Iron Bar
  [2776] = Smelt(3577),        -- Gold Ore → Gold Bar
  [3858] = Smelt(3860),        -- Mithril Ore → Mithril Bar
  [7911] = Smelt(6037),        -- Truesilver Ore → Truesilver Bar
  [10620] = Smelt(12359),      -- Thorium Ore → Thorium Bar
  [11370] = Smelt(11371, 8),   -- Dark Iron Ore → Dark Iron Bar
  [2589] = Weave(2996, 2),     -- Linen Cloth → Bolt of Linen Cloth
  [2592] = Weave(2997, 3),     -- Wool Cloth → Bolt of Woolen Cloth
  [4306] = Weave(4305, 4),     -- Silk Cloth → Bolt of Silk Cloth
  [4338] = Weave(4339, 5),     -- Mageweave Cloth → Bolt of Mageweave
  [14047] = Weave(14048, 5),   -- Runecloth → Bolt of Runecloth
}

-- Deposits ----------------------------------------------------------------------------------

-- The game prices deposits only at the auction house, as a share of the vendor price that grows
-- with the duration. Until a real deposit teaches MarketWall the rate, it assumes the standard
-- 15% per 12 hours. Learned rates are saved in MarketWallDB.depositRate[duration].
Outlet.DEFAULT_DEPOSIT_RATES = { 0.15, 0.30, 0.60 }   -- 12h, 24h, 48h

function Outlet.DepositRate(duration)
  return MarketWallDB.depositRate[duration] or Outlet.DEFAULT_DEPOSIT_RATES[duration]
end

-- The deposits estimated since the last reprice: [duration][vendor price] = deposit. Exact, as
-- values multiply them by quantities and yields: a fraction of a copper can still show.
local estimated = { {}, {}, {} }

-- Whether the current rates change any deposit estimated since the last reprice
local function MovesAnEstimate()
  for duration, deposits in ipairs(estimated) do
    local rate = Outlet.DepositRate(duration)
    for vendor, deposit in pairs(deposits) do
      if vendor * rate ~= deposit then return true end
    end
  end
  return false
end

local function Reprice()
  estimated = { {}, {}, {} }
  ns.Mobs.Invalidate()
  ns.DisenchantDepositsChanged()
end

local batching = false

-- Keeps the rate of a real deposit for vendorValue copper of items, the latest one winning. A
-- new rate reprices mob values and disenchant deals, which are kept, only when it changes a
-- deposit priced since the last reprice; in a batch, at its end.
function Outlet.LearnDepositRate(duration, deposit, vendorValue)
  if vendorValue <= 0 then return end
  local rate = deposit / vendorValue
  if MarketWallDB.depositRate[duration] == rate then return end
  MarketWallDB.depositRate[duration] = rate
  if not batching and MovesAnEstimate() then Reprice() end
end

-- Runs fn, which may learn a rate from every bag item, and reprices once after it, only when a
-- rate ended up changing a priced deposit. Rounded deposits give each item a slightly different rate, so
-- a whole bag would otherwise reprice once per item, and again on every redraw.
function Outlet.LearnDepositRates(fn)
  batching = true
  local ok, err = pcall(fn)
  batching = false   -- even after an error, or no rate would reprice again
  if MovesAnEstimate() then Reprice() end   -- rates learnt before an error count too
  if not ok then error(err, 0) end
end

-- The deposit for one unit of an item away from the auction house: 0 without a vendor price
function ns.EstimateDeposit(id, duration)
  local vendor = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(ns.BaseID(id))) or 0
  local deposit = vendor * Outlet.DepositRate(duration)
  -- a batch's rates in passing don't count: only where it ends, against where it started
  if not batching then estimated[duration][vendor] = deposit end
  return deposit
end
