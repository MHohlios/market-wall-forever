# MarketWall

A World of Warcraft (Forever) auction house addon. The auction house opens in MarketWall's
own window (see [The MarketWall window](#the-marketwall-window)), with:

- **Watchlist, Snipes and Dips** built on each item's wall price: the lowest price
  level with real supply behind it, tracked over time.
- **Bait Detect** (the **Bait** tab): commodities that look baited, and one button to buy
  the cheap copies. See below.
- **Buy**: the game's Browse search by name, with MarketWall's wall beside each result, and
  Buy N at most X each for the item you pick. See below.
- **Sell**: your sellable bag items as an icon grid, grouped by the best outlet for each
  (auction house, disenchant or vendor, by the same rule as mob values' Optimal, except that
  Optimal can also value a container at what it opens into), always in the order auction
  house, vendor, disenchant, no reliable price (the first two show even when empty), with the price history
  chart beside them and, under it, the nine cheapest price levels listed right now. The title bar holds the item,
  Quantity, Price each, the duration and the gold **Post** button. The price starts at the lowest
  listing, skipping flagged bait. Cards under the title bar answer what you get after the
  cut (hover it for how that adds up), the deposit, the same units at a vendor, and the price's
  status, and anything that looks like a mistake is noted above the bags. It asks Yes or No before a post only when the price is far under the low end of the
  item's normal range (more than 30% under up to 1g, sliding toward 70% under for dearer
  items, as Auctionator does) or matches a bait price. "No reliable price" holds items your scans
  have never priced, and items with no vendor price whose auction house price nets nothing
  after the cut and deposit. Sell offers only the units above an item's keep rule: each slot
  shows those units, a lock marks an item with a rule, and items with none to sell sit dimmed
  in a **Kept · not for sale** group at the bottom. Right-click any bag item to set its rule.
  See below.
- **Shopping and keep list**: one list of the items you keep, each with how many to keep (or
  All) and whether to restock it, and a button that buys the shortfall within your max price.
  See below.
- **Vendor marks**: while a merchant window is open, bag items the vendor pays most for (by
  the Sell page's rule) get a gold border and a coin, in Baganator's bags or the game's own.
  Items never priced, items with no vendor price and items with no units above their keep
  rule stay unmarked. Nothing is sold for you.
- **Item search**: an MW button on the minimap opens a window, anywhere in the world,
  to look up any item MarketWall has seen. See below.
- **Tooltips**: what one unit nets through a vendor, the market and disenchanting, after
  the auction house cut and deposit, with the one that pays most marked best; the
  disenchant materials as Disenchantry shows them, each with its icon, its name in its
  quality colour, how many you get, its odds and its price. The odds start from the classic
  table or a Forever estimate, counted as 50 disenchants, and blend in your own disenchants
  as you make them (the lines then end with "Includes your 34 disenchants"); for ore and cloth, what one unit nets
  smelted into bars or woven into bolts and sold (Dark Iron takes 8 ore a bar, cloth 2 to 5
  a bolt); a stack's worth at the best of these; then high/low against the median and the
  7-day trend. Hovering a mob shows its value per kill. See below.
- **Settings**: on the window's Settings page, and in Esc > Options > AddOns >
  MarketWall away from the auction house; a change in one shows in the other. Pick a group
  from the rail on the left, or type in its search box to find settings by words in their
  name or description, across every group. Each setting shows its description under its
  name. A changed setting shows its default in gold; click it to restore that default. A
  gold dot marks a group with changed settings, and **Reset this group** restores its
  defaults, except Salvager's mode and bonus, which were imported once from Disenchantry.

Every recommendation, from the tooltip's best outlet to the Sell page's groups, mob values
and farm sessions, counts the cut and a one-unit deposit at your Sell page duration. A thin
market, with fewer units listed than the Minimum supply setting (20 by default), still counts,
at the median of its daily walls over the last 30 days, so one hopeful listing doesn't set
its price: the tooltip's Market row says "(thin market)" and the Sell page notes how few are
listed, so you know the price rests on a few listings. With Shift held, the tooltip of an
item last seen more than 3 days ago says when. Away
from the auction house the deposit is estimated from the vendor price, at the rate the
game's own deposits on the Sell page last showed (15% per 12 hours until then).

It needs no other auction addon.

## Install

Link this repo into the game's AddOns folder so edits here load in game:

```sh
ln -s "$PWD" "/Applications/World of Warcraft/_forever_/Interface/AddOns/MarketWall"
```

Saved data lives in `WTF/Account/<account>/SavedVariables/MarketWall.lua` and is
not tracked here.

Auction House history (prices, the watchlist, purchases, bait and recent searches) is kept
per realm and per faction, under keys such as `6796-Alliance`: the server ID from the
character's GUID, or the realm name when the game hides the GUID, then the faction. Alliance
and Horde characters on one realm each have their own. History saved before this split, under
the realm name alone, moves once to the faction of the first character to log in, and
MarketWall says so in chat. The ledger and sessions stay per character; mobs and crafting
read prices from your faction's history.

Every item a scan or search finds listed gets a day in its price history, however few units
are up, so rare gear gets a rough price too. An unwatched item's days older than 30 fold
into weekly points, kept for a year; a watched item keeps a year of days.

The saved file keeps each item's newest day as it is and packs its earlier days into one line
of text, so it loads quickly and takes little memory. History saved by older versions is packed
once, at the first load; older versions can't read packed history, so keep a copy of
`MarketWall.lua` before going back to one.

At the neutral auction house (Gadgetzan, Booty Bay, Everlook) MarketWall saves nothing and
its scan, search, buy and post buttons are off; **Blizzard AH** switches to the game's own
auction house window, which works as usual.

**New files need a full client restart.** `/reload` picks up edits to files the game
already knows, but a new file in `MarketWall.toc`, or a new `Bindings.xml`, loads only
after quitting and restarting the game. The item search window added `PriceView.lua`,
`Search.lua` and `Minimap.lua`, so restart the game once after updating to it. The
crafting data added `Crafting.lua`, `Recipes/Tailoring.lua` and `Professions.lua`, so restart
once more after updating to it. Vendor marks added `VendorMarks.lua`, so restart again after
updating to them. The Settings page added `SettingsPage.lua`, so restart once more after
updating to it. MarketWall's own window added `Window.lua`, so restart once more after
updating to it.

## The MarketWall window

Talking to an auctioneer opens MarketWall's window in place of the game's auction house
window. The auction house stays open behind it, so scans, buys and posts work as before.
The × or Escape closes the window and the auction house; walking away closes both too.
Drag the window by its header to move it; it opens where you left it.

- **Header**: the last full scan and how many items have prices, **Scan watchlist** and
  **Full scan**, and your gold.
- **Rail**: the pages in groups. **Buy**: Search (the Buy page) and Shopping. **Sell**: Sell
  and Disenchant. **Find**: Watchlist, Snipes, Dips and Bait. **Make**: Crafting. Settings
  sits at the bottom. Snipes shows how many snipes its list has, and Shopping how many items
  are short; a badge hides at 0.
- **Footer**: the status line, with scan progress.

The four list pages, Watchlist, Snipes, Dips and Disenchant, share one layout: a title bar
with the list's count and, at the right, its thresholds (the same settings as on the
Settings page, applied to the last scan at once, with **Default** to reset them), then the
list down the full page. The count reads "2 of 12 to buy" on the Watchlist, "7 of 212 under
their wall" on Snipes and "3 of 9 under their normal price" on Dips: the rows shown out of
the watchlist or the last full scan's list. Disenchant's title bar also has **Show items I
can't disenchant yet**. The Watchlist's **Add item** row runs along the bottom.

Click a row for the item's page. Its title bar leads back to the page you came from
("< Snipes"), names the item with its wall, median and how many you have, and holds
**Refresh**, **Add to watchlist** (or **Stop watching**) and **Sell**. On the left are the
price history chart with its 7 days / 30 days / All switch and stats line, **Buy below** and
**Sell at**, and the item's notes: its normal range, break-even and profit under your buy
price, what you bought through MarketWall, and its price by time of day and by day. On the
right are the price levels listed now, green under your buy price, with the Bait? and Wall
notes; along the bottom, how many units are under your buy price and what they cost, and the
gold **Buy all under** (your buy price).

For what MarketWall doesn't do yet, such as your auctions and cancelling, **Blizzard AH** at
the bottom of the rail switches to the game's window. Its
**MarketWall** button, on the top bar left of the close button, switches back. If you don't
see it, `/mw` with nothing after it, or a click on the **MW** minimap button, switches back
while the auction house is open. The auction house opens in whichever window you used last.

If a page feels slow, `/mw timing` prints in chat how long each page switch and scan finish
takes, and any other redraw over 10 ms. Each line also gives the KB of memory it took and how
long until the next frame began, which counts the game drawing it and any garbage collection
it set off. `/mw timing` again turns it off.

## Item search

Click the **MW** button on the minimap's edge to open or close the search window (at the
auction house with the game's window showing, it switches back to MarketWall's). Drag
the button to move it round the edge. `/mw minimap`, or **Minimap button** in Settings,
hides or shows it; `/mw search` opens the window either way.

Type part of a name to match items MarketWall has seen in a scan, or shift-click an item
link into the box. Your last 10 searches are listed under Recent. The item view has the
chart with a 7 days / 30 days / All switch, the item's numbers, and Add to watchlist.
Live listings load only while the auction house is open. The window moves by dragging,
remembers where you left it, and closes with Escape.

## Crafting at the trainer and on patterns

A pattern's tooltip adds a Crafting block: the recipe it teaches and its skill, profit per
craft, the product's market (Deep, Steady, Thin or No data, with the units listed), how many
crafts pay back the pattern at its wall (or its vendor price when it isn't listed), and
whether this character knows the recipe. Known recipes come from your profession window, so
open it once per character. Tailoring patterns only for now.

At a profession trainer, each recipe row shows its training cost, profit per craft and
payback, and hovering a row adds the mats, sale value, profit, market and payback to the
tooltip. MarketWall remembers each recipe's training cost, so the payback of trainer recipes
fills in elsewhere after one visit. It never trains anything. This added `Trainer.lua`, so
restart the game once after updating to it.

## Mob values

MarketWall records each kill you, your pet or your party make and what it dropped.
Hovering a mob adds three lines to the tooltip: its worth per kill under Optimal (the
median); a grey line with the Average and the kill count; and the top drop. The Vendor and
Market comparison lives in the Mobs view's switch. Values show from the first looted kill.
Under **Kills before reliable** (a Mob values setting), the kill count turns orange and
reads "3 kills, rough", and the Mobs view keeps the kill count a plain number and adds an
orange "· N kills" after the mob's name.

A container a mob drops, such as a clam, counts in Optimal at what it opens into on
average, once you have opened some, when that beats selling it unopened. Hovering such a
container shows "Opens to" with that average and how many you opened. Farm sessions keep
counting a container at its sell value, since they count its contents when you open it.

The search window's **Mobs** view lists every recorded mob, sorted by its median value per
kill under the Optimal, Market or Vendor lens, with its average and top drop, and a name
filter. Hover a Per kill value for the average without rare drops. Click a mob for its drop
table. Settings has a Mob values group: disenchanting and skinning in Optimal (Auto, On,
Off), the rare drop threshold and the kills before values are reliable. The Mobs view added
`MobsView.lua`, so restart the game once after updating to it.

## Farm sessions and the ledger

Right-click the **MW** button to start a labelled farm session (a recent label starts
again in one click), pause or resume it, stop it, or open the Sessions view. `/mw
session start <label>`, `stop`, `pause` and `resume` do the same. While a session is
open, a small movable tracker shows its time, value earned and gold per hour under the
Optimal, Market or Vendor lens. Logging out pauses it; paused time doesn't count.

The search window's **Sessions** view lists every session, filtered by label; with one
label picked it gives the best and median gold per hour of its runs. Click a session for
its value earned at current prices and at the moment it ended, coins looted, gaps of over
10 minutes with nothing gained, and each activity's share, value and top items.
Right-click an activity to rename it, merge it into another, or unmerge a member; groups
apply to every session.

Right-click a session, or click the "..." at the end of its row, to change its label,
merge it into a neighbouring session or another with its label, set its running time (for
a session left running by mistake) or delete it. Merging adds the two sessions' times and
loot under the target's label, from the earlier start. Delete asks first. Neither touches
the Ledger or Mobs, which keep their own records. While a session is open, its menu offers
Pause or Resume and Stop instead. "Rename a label..." in the label dropdown renames every
session with that label, so two labels for the same farm become one.

The **Ledger** view sums up income, spending and net for a week or a month, for this
character or all of them, shows each day's net gold as a bar, and lists income and
spending by source. Gold changes it can't attribute go to Other, and gold that changed
while MarketWall wasn't running to Unrecorded, so it always matches your gold. Settings
has the Salvager and Salvager bonus rows under Disenchant; Reset this group keeps them, as
they were imported once from Disenchantry, though a row's own reset restores its default.

These views added `LedgerView.lua`, `SessionsView.lua` and `SessionTracker.lua`, and the
recording added `Ledger.lua`, `Quests.lua` and `Sessions.lua`, so restart the game once
after updating to them.

## Crafting guide

The **Crafting** tab in the search window and the Crafting page in MarketWall's window list
a profession's recipes at your saved wall prices, most profit per craft first. Pick the
profession, then **Known** (your recipes), **Learnable** (recipes you don't know yet, from a
bundled Classic table) or **All**. Hide thin markets, hide losses, or filter by name; click a
column title to sort by it.

Each row has the skill it needs in its skill-up colour at your skill (red when above it), the
mats cost (each reagent at the cheaper of a vendor's price and its wall), what a craft
sells for after the cut and deposit through its best outlet (DE when disenchanting pays most),
the profit and margin, and the market: Deep, Steady or Thin by the units listed in your scans,
since the auction house reports no sales. Learnable adds where the recipe is learned, the
pattern's cost and the crafts it takes to pay for it. Money cells are compact, with the exact
amount on hover. A value MarketWall has no price for shows "no data", never 0. Clicking a recipe shows its breakdown: each reagent with its price,
source and the count in your bags; the product's vendor, market and disenchant values with
the best marked; and its listings, days seen in the last week and its 7-day trend.

In MarketWall's window, the Crafting page's title bar shows your profession and skill, with the
profession, the Known | Learnable | All switch, the two hide switches and the filter at its
right. The recipe list runs the page's width, and under it the selected recipe sits in panels:
**Reagents**, **Outlets** with its **Market** under it, and **Pattern cost** (where it is
learned, the pattern's cost and the crafts it takes to pay back). The bar along the bottom
says when your recipes were read and how old the prices are.

Open your profession window once on each character so MarketWall can read its recipes; it
reads them again whenever the window updates. In MarketWall's window, clicking a learnable recipe
taught by a pattern opens the pattern's item page, which loads its live listings. Buying
it is your own press, as everywhere else. The guide added `CraftingView.lua`, so restart the
game once after updating to it.

## In the profession window

The game's profession window keeps working as it always does; MarketWall only adds to it.

- **Recipe list**: each recipe row ends with its profit per craft, green when positive, red
  when negative, or grey "no data" when MarketWall has no price for the product or a reagent.
- **Cost panel**: a MarketWall panel docked to the right of the window, shown while the
  recipes page is open, for the selected recipe. It shows what the product sells for (its
  wall, what's left after the auction house cut and deposit, and its market: Deep, Steady,
  Thin or No data, with the units listed); each reagent with its count, how many you have
  (bags, bank and purchases waiting in the mail), its price each and whether that's the
  auction house or a vendor, whichever is cheaper; the cost and profit per craft, with
  "Or disenchant" when disenchanting the product pays more than selling it. Type a number of
  crafts to see their profit and which reagents you're short.
- **Add missing reagents to Shopping** puts each reagent you're short for that many crafts
  on the Shopping list: its Keep rises to what the crafts need (never below the Keep it had)
  with Restock on, ready for Buy next. A Keep All rule is left alone. One chat line says what
  was added.

Both read the recipe from the window itself, so every profession works, not only those with a
bundled table, and both price it as the Crafting guide does, so the numbers match its rows.
Where disenchanting pays more, the list's profit and the guide's count it, as the panel's
"Or disenchant" row does. **Profession panel** and **Profit in recipe list**, under
Professions in Settings, turn each part off or on at once. This added `ProfessionPanel.lua`,
so restart the game once after updating to it.

## Bait Detect

A seller posts a unit or two far under the market so others copy that price, then buys
the copies and relists them. The newest listing at a price sells first.

An item is listed as soon as a scan finds its cheapest price level at least
`baitMinUnder` under the wall (50% by default, held to 10% to 95%) and below the item's own
normal range. Commodities only. On an item's first day its normal range is today's wall.
Until a second scan (a full scan or a live search) sees the same price again, its row is
dimmed and reads "seen once"; click it to search it live and confirm it. Once confirmed it
counts as possibly baited. Only confirmed bait can be bought against; the Sell page warns
and asks before posting at a bait price either way. Each full scan drops every record it did not refresh.

Every number shows from an item's first scan. Until an item has `minHistoryDays` days of
data (5 by default, "Days before data is reliable"), tooltips, the item window and the Sell page
flag it in orange; the setting hides nothing. In the Watchlist, Snipes, Dips and Bait Detect
lists, a low-data item's name ends with an orange " · N d", and hovering the Watchlist's Normal
range or Bait Detect's Wall cells shows the item's days of data.
The setting is held to 1 through 15, the most days of data an item can have. Dips need at least one earlier day to compare against.
Copies are the units posted at the bait price since it first appeared.

The page's title bar counts the possibly baited items and those seen once. The list runs
down the left at full height; the selected item's live listings, green at or below your
price, and the gold action button are on the right.

Click an item to search it. Set **Buy at or below** (it starts at the bait price) and
choose **Leave bait** or **Buy bait**, then press the action button. Each press does
one thing: one search, one buy, or one confirm. Presses during the game's search
throttle or the minimum gap between searches (`baitSearchGap`, at least 1 second) do
nothing. A sound plays when a search finds units to buy.

- **Leave bait** buys the copies and leaves the original bait listed. The game always
  sells the cheapest units first, so levels above the bait can only be bought with
  Buy bait; the page says how many that leaves out.
- The game quotes the final price before a purchase completes. MarketWall confirms only
  if no unit is over your price, otherwise it cancels and says why on the button. With
  Leave bait it also cancels unless every unit is at the bait price, since any other
  quote means the supply changed and the purchase could take the bait.
- By default the confirm is its own press. Turn off **Confirm each purchase** under Bait Detect in
  Settings to confirm right after the quote, if the game allows that without a key press.
- Every purchase through MarketWall is logged with its time, item, units, unit price
  and total.

**Key binding:** Key Bindings > AddOns > MarketWall > "Bait Detect: search or buy" does
exactly what the button does.

Press the key yourself. Turbo keys, auto-clickers and macro software can get your
account banned. MarketWall never searches or buys on its own.

## Buy

The **Buy** page, first on the rail, searches the auction house by category and by name the
way the game's Browse tab does, so it finds every item listed, not only the items MarketWall
has seen. Type a name and press Enter or the gold **Search**; **Recent** beside it repeats
one of your last three searches.

- **Categories** at the left are the game's own: Weapons, Armor, Trade Goods and the rest.
  Click one to list its items without typing; it opens onto its subcategories, such as Armor
  › Cloth. A typed name searches inside the picked category. Click the picked category again
  to step back to its parent, then to none. Without the game's category list the column
  hides and the name search works as before.
- The results' title says what was searched and how many items it found: "Trade Goods ›
  Cloth · 9 items · live".
- Each result shows the item in its quality colour, the **Cheapest** listing, MarketWall's
  **Wall**, and the units **Listed**. Random-suffix gear ("of the Bear") is one row per
  suffix. Wall says **no wall** when MarketWall has only older, weekly history for the item,
  and a dash when it has never recorded it.
- Click a result to open its buy page and load its live listings. The categories fold away
  and the results narrow to Item, Cheapest and Listed, so you can click through them;
  **Categories** in the results' title brings the categories back, and so do picking a
  category and a new search. The buy page shows, from the top:
  - the item, how many you have (bags and bank) and how many are listed;
  - a verdict on the cheapest listing against the item's last 30 days: **Good price** when it
    is more than 10% under the 30-day median, **High** when more than 10% over, otherwise
    **Normal price**, with "near the bottom" or "near the top" of the 30-day range when it sits
    in that fifth of it. With fewer days of data than "Days before data is reliable" it says
    **Not enough history** and how many days are recorded;
  - four cards: the cheapest now, the 30-day median with the cheapest's percent against it,
    the 30-day range with a mark where the cheapest sits, and the wall;
  - the price history chart with its 7 days / 30 days / All switch, opening on 30 days, and a
    stats line with the same 30-day median and range as the cards;
  - the cheapest price levels with the same Bait? and Wall notes as the Sell page. Click a
    level to set **Max each** to it.
- **Buy N at most X each**: Max each starts at the wall, or the cheapest listing without
  one, and N starts at 1, or 0 when nothing is listed at or under it. Type either to change it; clear
  Max each to go back to the start. The levels N would buy are highlighted, and the line
  shows the units, total and average. **Buy N** works like Shopping's Buy next: the game
  quotes the price and you confirm, and a quote over Max each cancels. Gear, which the game
  sells one bid a click, keeps the confirm open: each Confirm buys one unit at the cheapest
  price left under Max each and shows how many are bought, until N are, none is left under
  Max each, the gold runs out or you cancel. A bid the game blocks, or doesn't answer within
  10 seconds, ends the purchase and opens the game's own window with the item's name in its
  search box (left on its Sell or Auctions tab, click its Buy tab and search for it): press
  Search, pick the listing and Buyout there, then the MarketWall button to come back. After one blocked bid, gear goes straight there for the rest of the session. A
  bid that goes through later is still recorded. Listings older than two minutes
  are searched again first.
- **Watch** adds the item to your watchlist; **Add to Shopping** gives it a keep rule of what you
  have plus N, with Restock on. An item that already has a keep rule, Keep All or any other,
  keeps it unchanged.

On the rail the Buy page reads **Search**. It added `BuyView.lua`, so restart the game once
after updating to it.

## Shopping and keep list

The **Shopping** tab keeps one list of keep rules, used by both the Shopping tab and the Sell
page. Each item has a **Keep**, a number or **All**, and a **Restock** switch:

| You want | Keep | Restock | Shopping buys | Sell offers |
|---|---|---|---|---|
| A base loadout: 20 Light Feathers | 20 | on | up to 20 | anything over 20 |
| 10 bandages kept, extras sold, never bought | 10 | off | nothing | anything over 10 |
| Never sell, never buy (tools, keepsakes) | All | off | nothing | nothing |

The title bar says how many items are short and what restocking them costs within your max.
Add an item by shift-clicking it from your bags or a link into the box under the list, or by
typing its name, or right-click it on the Sell page. Right-click a row to remove it. The list
is saved with your watchlist, so it is kept per realm and faction like the rest of the
auction house history. A list saved before keep rules carries over unchanged: each item's
Want becomes its Keep, with Restock on.

- **Keep** is how many you keep: type a number, or **All** for an item you never sell. Keep
  All turns Restock off; it can't be restocked.
- **Restock** on: Buy next tops the item up to Keep. Restock-off items sit under a divider
  with no prices, their status saying how many extra units Sell may take, or **Never sold**.
  Buy next, Scan list and the title bar's count and cost ignore them.
- **Have** counts your bags and bank. Units you buy wait in
  your mailbox, so Have counts them as arrived until your bags and bank reach that count;
  MarketWall remembers this until you log out. For random-suffix gear ("of the Bear") Have
  counts every suffix of the item, since the game counts by item ID. **To buy** is the gap.
- **Max each** starts 25% over the item's wall price and follows it; type your own, or clear
  the box to go back to that. Buy next buys only units listed at or under it, and cancels when
  the game's quoted price each, an average over the purchase, comes out over it. An item with
  no wall and no max says **Set a max** and is skipped.
- **Cheapest each** and **Cost** come from live listings, or the last full scan until you
  search: Cost is To buy units at the cheapest levels at or under your max. Status says
  **Stocked**, **Next**, **Only N under max**, **Not scanned**, or **Not on the AH** when a
  search found none listed.
- **Scan list** loads live listings for every item still short.
- **Buy next** takes the first item still short that has units under its max, gets the game's
  price quote and asks you to confirm, the same as Buy on an item page: a commodity's
  shortfall in one purchase, gear one unit a Confirm click. Listings older than two minutes are
  searched again first. Press it again for the next item.

### Kept units on the Sell page

Keep counts your bags and bank together, and Sell offers only what's in your bags above
Keep: with Keep 10, 6 in the bank and 8 in your bags, Sell offers 4. Keep All offers none.

- Each bag slot shows the units you could sell, and a lock marks an item with a keep rule.
  Items with nothing to sell move to a dimmed **Kept · not for sale** group at the bottom;
  click one there to change its rule.
- With an item that has a rule selected, the title bar says "you have 8 · keep 10 (6 in
  bank) · 4 to sell". Quantity starts at the units to sell; posting more asks first, saying
  it dips into the units you keep.
- Right-click any bag item for its rule: **Never sell (keep all)**, **Keep...** or **Keep and
  restock...**, which ask how many, or **Clear keep rule**.

The tab added `Shopping.lua` and `ShoppingView.lua`, so restart the game once after updating
to it.

## Development

The checks run outside the game. Nix provides Lua 5.1 (the game's version), luacheck
and busted:

```sh
nix develop --command make check
```

With direnv, `direnv allow` once and then run `make check` directly. `make lint` and
`make test` run each half alone.

- `.luacheckrc` lists the WoW globals the addon uses; add new ones there.
- `spec/` holds the busted tests. `spec/helpers/addon.lua` stubs just enough WoW API to
  load every file in `MarketWall.toc`, in order, and returns the addon's namespace.
- The tests cover logic only. The in-game check is still the real test for each change.

## Releasing

Releases are made in the GitHub UI. Draft a new release with a new tag on `main`, generate
the release notes, edit them for players and publish. The release workflow then builds the
addon and uploads it to CurseForge, which shows the release's text as the file's changelog.
A tag containing `alpha` or `beta` is published as that file type.
[CONTRIBUTING.md](CONTRIBUTING.md#releasing) has the details, including the one-time
CurseForge token setup and how to test a beta in the CurseForge app before a wide release.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for setup and the rules a change must keep, and
[SECURITY.md](SECURITY.md) to report a vulnerability privately.

## License and credits

MarketWall is released under the [MIT License](LICENSE). The disenchant outcome tables
in `Disenchant.lua` are adapted from Disenchantry and keep its own MIT notice in
[LICENSES/Disenchantry.txt](LICENSES/Disenchantry.txt).
