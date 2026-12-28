-- MarketWall: costs and profit inside the game's profession window (ProfessionsFrame, from
-- Blizzard_Professions, loaded on demand). Two parts, each with its own setting:
--   professionPanel      a cost panel docked to the window's right edge, for the selected recipe
--   professionRowProfit  each recipe row's profit per craft, at the row's right end
-- Both read the recipe from the live schematic (Crafting.FromSchematic), so every profession
-- works, and price it with Crafting.Evaluate at the Crafting guide's prices. Nothing here changes
-- the game's window beyond anchoring the panel and adding row text; when a frame it expects is
-- missing, it shows nothing. The whole feature lives in this file.
local _, ns = ...
local Crafting = ns.Crafting

local P = {}
ns.ProfessionPanel = P

local GREY, LABEL, WARN = ns.COLOR.GREY, ns.COLOR.LABEL, ns.COLOR.WARN
local NO_DATA = GREY .. "no data|r"
local SOURCES = { wall = "AH", vendor = "vendor" }

local WIDTH, PAD, LINE_H = 300, 12, 14
local INNER = WIDTH - 2 * PAD
local BACKGROUND = { 0.047, 0.051, 0.063, 0.96 }   -- the flat dark panel and its 1 px border
local BORDER = { 0.22, 0.235, 0.29, 1 }

-- Runs a callback from the game's window or the panel, so a shape MarketWall doesn't expect
-- raises no error. The last error caught is kept in P.lastError.
local function Guarded(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then P.lastError = tostring(err) end
  end
end

-------------------------------------------------------------------------------
-- Pricing
-------------------------------------------------------------------------------

-- Evaluations by recipe ID at one prices version: every Mobs.Invalidate, as after a scan,
-- starts a fresh cache. A recipe whose schematic is still loading is not cached.
local cache = {}

local function Context()
  local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
  return ns.Professions.Context(type(info) == "table" and info.professionName or nil)
end

-- A recipe's evaluation, nil while its schematic loads or when it makes no item
function P.Evaluation(recipeID)
  if cache.version ~= ns.Mobs.pricesVersion then cache = { version = ns.Mobs.pricesVersion, evaluations = {} } end
  local evaluation = cache.evaluations[recipeID]
  if evaluation == nil then
    local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
    if type(schematic) ~= "table" then return nil end
    local recipe = Crafting.FromSchematic(schematic)
    if recipe == nil then return nil end
    cache.context = cache.context or Context()
    evaluation = recipe and Crafting.Evaluate(recipe, cache.context)
    cache.evaluations[recipeID] = evaluation
  end
  return evaluation or nil
end

-------------------------------------------------------------------------------
-- Recipe rows
-------------------------------------------------------------------------------

local LABEL_LEFT, ROW_GAP, LOCK_W = 21, 6, 18   -- the row's name starts after its skill-up icon

-- The width the game gave a row's name before MarketWall narrowed it, for the name it showed
-- then: { text, width }, saved in row.marketWallLabel. Nil when the row shows another name now.
local function GameLabelWidth(row)
  local saved = row.marketWallLabel
  return saved and saved.text == row.Label:GetText() and saved.width or nil
end

-- One row's profit, made once per row frame and reused as the list scrolls
local function SetRowProfit(row, node)
  local data = type(node) == "table" and node.GetData and node:GetData()
  local info = type(data) == "table" and data.recipeInfo
  local text = row.marketWallProfit
  if not (info and info.recipeID and ns.Cfg("professionRowProfit")) then
    if text then text:Hide() end
    local width = row.Label and GameLabelWidth(row)
    if width then row.Label:SetWidth(width) end
    row.marketWallLabel = nil
    return
  end
  if not text then
    text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetJustifyH("RIGHT")
    row.marketWallProfit = text
  end
  local evaluation = P.Evaluation(info.recipeID)
  text:SetText(ns.CraftingView.Profit(evaluation and evaluation.profit))
  text:ClearAllPoints()
  local locked = row.LockedIcon and row.LockedIcon:IsShown()
  text:SetPoint("RIGHT", row, "RIGHT", locked and -LOCK_W or -4, 0)
  text:Show()
  -- keep a long name, and the craftable count after it, clear of the profit
  local label, count = row.Label, row.Count
  if label then
    local width = GameLabelWidth(row) or label:GetWidth()
    row.marketWallLabel = { text = label:GetText(), width = width }
    local countWidth = count and count:IsShown() and count:GetStringWidth() or 0
    local room = row:GetWidth() - LABEL_LEFT - countWidth - text:GetStringWidth() - ROW_GAP - (locked and LOCK_W or 4)
    label:SetWidth(math.max(math.min(width, room), 0))
  end
end

-------------------------------------------------------------------------------
-- Panel
-------------------------------------------------------------------------------

-- A flat colour texture; a higher sublevel draws over a lower one
local function Fill(region, colour, sublevel)
  local texture = region:CreateTexture(nil, "BACKGROUND", nil, sublevel)
  texture:SetColorTexture(colour[1], colour[2], colour[3], colour[4])
  return texture
end

local function Rule(parent, anchor, y)
  local rule = Fill(parent, { 1, 1, 1, 0.08 }, 2)
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y)
  rule:SetPoint("RIGHT", parent, "RIGHT", -PAD, 0)
  return rule
end

-- A row of a label and a right-aligned value, under anchor
local function Line(parent, anchor, font)
  local w = ns.widgets
  local line = CreateFrame("Frame", nil, parent)
  line:SetSize(INNER, LINE_H + 2)
  line:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  line.label = w.MakeText(line, font or "GameFontHighlightSmall")
  line.label:SetPoint("LEFT")
  line.value = w.MakeText(line, font or "GameFontHighlightSmall", "RIGHT")
  line.value:SetPoint("RIGHT")
  return line
end

-- Reagent table columns: name, have, each and cost, as right edges after the name
local HAVE_R, EACH_R = 150, 222

local function ReagentRow(parent)
  local w = ns.widgets
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(INNER, LINE_H)
  local function Cell(right, width, justify)
    local cell = w.MakeText(row, "GameFontHighlightSmall", justify)
    cell:SetPoint("RIGHT", row, "LEFT", right, 0)
    cell:SetWidth(width)
    cell:SetWordWrap(false)
    return cell
  end
  row.name = Cell(HAVE_R - 34, HAVE_R - 34, "LEFT")
  row.have = Cell(HAVE_R, 30, "RIGHT")
  row.each = Cell(EACH_R, 70, "RIGHT")
  row.cost = Cell(INNER, INNER - EACH_R - 4, "RIGHT")
  return row
end

local panel

local function Signed(copper)
  return ns.CraftingView.Profit(copper, true)
end

local function ShortText(reagents, crafts)
  local parts = {}
  for _, reagent in ipairs(reagents) do
    if reagent.short > 0 then parts[#parts + 1] = reagent.short .. " " .. ns.Name(reagent.id) end
  end
  if #parts == 0 then return GREY .. "You have every reagent for " .. crafts .. (crafts == 1 and " craft." or " crafts.") .. "|r" end
  return WARN .. "You're short " .. table.concat(parts, ", ") .. " for " .. crafts .. (crafts == 1 and " craft." or " crafts.") .. "|r"
end

local function ShowReagents(mats)
  for i, line in ipairs(mats) do
    local row = panel.reagents[i]
    if not row then
      row = ReagentRow(panel.reagentBox)
      row:SetPoint("TOPLEFT", 0, -i * LINE_H)
      panel.reagents[i] = row
    end
    local have = ns.Shopping.Have(line.id)
    row.name:SetText(line.count .. " " .. ns.Name(line.id))
    row.have:SetText((have < line.count and WARN or "") .. have .. "|r")
    row.each:SetText(line.unit and (ns.MoneyShort(line.unit) .. " " .. GREY .. SOURCES[line.source] .. "|r") or NO_DATA)
    row.cost:SetText(line.cost and ns.MoneyShort(line.cost) or NO_DATA)
    row:Show()
  end
  for i = #mats + 1, #panel.reagents do panel.reagents[i]:Hide() end
  panel.reagentBox:SetHeight((#mats + 1) * LINE_H)
end

local function ShowFigures(evaluation)
  local recipe = evaluation.recipe
  panel.title:SetText(LABEL .. "MarketWall|r · " .. ns.ColorName(recipe.product))
  local outlet = evaluation.outlet
  local wall = cache.context.prices.wall(recipe.product)
  local each = recipe.made == 1 and "" or string.format(" %s(%g per craft)|r", GREY, recipe.made)
  panel.wall.label:SetText("Sells for " .. GREY .. "(wall)|r" .. each)
  panel.wall.value:SetText(ns.CraftingView.Money(wall))
  panel.net.label:SetText(GREY .. string.format("After the %g%% cut and deposit", ns.Round(ns.Cfg("ahCut") * 1000) / 10) .. "|r")
  panel.net.value:SetText(ns.CraftingView.Money(outlet.auction))
  panel.market.value:SetText(ns.CraftingView.Market(evaluation.market))

  ShowReagents(evaluation.mats)

  local sold, disenchanted = Crafting.ProfitBy(evaluation)
  panel.cost.value:SetText(ns.CraftingView.Money(evaluation.cost))
  panel.profit.value:SetText(Signed(sold))
  local disenchantPays = disenchanted and (not sold or disenchanted > sold)
  panel.disenchant:SetShown(disenchantPays)
  if disenchantPays then panel.disenchant.value:SetText(Signed(disenchanted)) end

  local crafts = math.max(1, tonumber(panel.crafts:GetText()) or 1)
  local plan = Crafting.ForCrafts(evaluation, crafts, ns.Shopping.Have)
  panel.craftsProfit:SetText(GREY .. "· profit|r " .. Signed(plan.profit))
  panel.short:SetText(ShortText(plan.reagents, crafts))
  panel.plan = plan
  local anyShort = false
  for _, reagent in ipairs(plan.reagents) do anyShort = anyShort or reagent.short > 0 end
  panel.add:SetEnabled(anyShort)
end

local function Refresh()
  if not (panel and panel:IsVisible()) then return end
  local evaluation = panel.recipeID and P.Evaluation(panel.recipeID)
  panel.body:SetShown(evaluation ~= nil)
  panel.footer:SetText(GREY .. "Prices from your last full scan, " .. ns.Ago(ns.R().lastFull) ..
    ". Costs use the cheaper of the auction house and a vendor; reagents you hold count at that price.|r")
  if evaluation then
    ShowFigures(evaluation)
  else
    panel.title:SetText(LABEL .. "MarketWall|r")
    panel.empty:SetText(GREY .. (panel.recipeID and "This recipe makes no item, or its reagents are still loading." or "Select a recipe.") .. "|r")
  end
  panel.empty:SetShown(evaluation == nil)
end

local function AddMissing()
  local added = ns.Shopping.AddMissing(panel.plan.reagents)
  if #added == 0 then
    ns.Print("Nothing to add: the reagents you're short are on Shopping as Keep All.")
    return
  end
  local parts = {}
  for i, reagent in ipairs(added) do parts[i] = ns.Name(reagent.id) .. " (keep " .. ns.R().shopping[reagent.id].keep .. ")" end
  ns.Print("Added to Shopping with Restock on: " .. table.concat(parts, ", ") .. ".")
  ns.ui.dirty = true
  Refresh()
end

-- The profession-switch tabs hang off the window's right edge (ProfessionsFrame.ProfessionsOverviewTab
-- and Professions1Tab..Professions7Tab, anchored at the window's TOPRIGHT), so the panel starts past them
local function TabsWidth(window)
  local tab = window.ProfessionsOverviewTab
  local width = type(tab) == "table" and tab.GetWidth and tab:GetWidth()
  return type(width) == "number" and width or 0
end

local function Build(window, page)
  local w = ns.widgets
  local offset = TabsWidth(window)
  panel = CreateFrame("Frame", nil, page)
  panel:SetWidth(WIDTH)
  panel:SetPoint("TOPLEFT", window, "TOPRIGHT", offset, 0)
  panel:SetPoint("BOTTOMLEFT", window, "BOTTOMRIGHT", offset, 0)
  panel:EnableMouse(true)
  panel.itemTipHost = true   -- MarketWall's item tooltips dock beside it, not the profession window
  local border = Fill(panel, BORDER, 0)
  border:SetAllPoints()
  local background = Fill(panel, BACKGROUND, 1)
  background:SetPoint("TOPLEFT", 0, -1)
  background:SetPoint("BOTTOMRIGHT", -1, 1)

  panel.title = w.MakeText(panel, "GameFontNormal")
  panel.title:SetPoint("TOPLEFT", PAD, -10)
  panel.title:SetWidth(INNER)
  panel.title:SetWordWrap(false)

  panel.empty = w.MakeText(panel, "GameFontHighlightSmall")
  panel.empty:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -10)
  panel.empty:SetWidth(INNER)

  -- the figures, hidden while no recipe is priced
  local body = CreateFrame("Frame", nil, panel)
  body:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -4)
  body:SetSize(INNER, 1)
  panel.body = body

  panel.wall = Line(body, body)
  panel.net = Line(body, panel.wall)
  panel.market = Line(body, panel.net)
  panel.market.label:SetText(GREY .. "Market|r")

  panel.reagentBox = CreateFrame("Frame", nil, body)
  panel.reagentBox:SetPoint("TOPLEFT", Rule(body, panel.market, -6), "BOTTOMLEFT", 0, -6)
  panel.reagentBox:SetSize(INNER, LINE_H)
  local header = ReagentRow(panel.reagentBox)
  header:SetPoint("TOPLEFT")
  header.name:SetText(GREY .. "Reagent|r")
  header.have:SetText(GREY .. "Have|r")
  header.each:SetText(GREY .. "Each|r")
  header.cost:SetText(GREY .. "Cost|r")
  panel.reagents = {}

  panel.cost = Line(body, Rule(body, panel.reagentBox, -6))
  panel.cost.label:SetText("Cost per craft")
  panel.profit = Line(body, panel.cost, "GameFontNormal")
  panel.profit.label:SetText("Profit per craft")
  panel.disenchant = Line(body, panel.profit)
  panel.disenchant.label:SetText(GREY .. "Or disenchant|r")

  local craftsRule = Rule(body, panel.disenchant, -6)
  local craftsLabel = w.MakeText(body, "GameFontHighlightSmall")
  craftsLabel:SetPoint("TOPLEFT", craftsRule, "BOTTOMLEFT", 0, -12)
  craftsLabel:SetText("Crafts")
  panel.crafts = w.MakeEdit(body, 36)
  panel.crafts:SetPoint("LEFT", craftsLabel, "RIGHT", 10, 0)
  panel.crafts:SetNumeric(true)
  panel.crafts:SetMaxLetters(4)
  panel.crafts:SetText("1")
  panel.crafts:SetScript("OnTextChanged", Guarded(Refresh))
  panel.crafts:SetScript("OnEnterPressed", panel.crafts.ClearFocus)
  panel.craftsProfit = w.MakeText(body, "GameFontHighlightSmall")
  panel.craftsProfit:SetPoint("LEFT", panel.crafts, "RIGHT", 6, 0)

  panel.short = w.MakeText(body, "GameFontHighlightSmall")
  panel.short:SetPoint("TOPLEFT", craftsLabel, "BOTTOMLEFT", 0, -10)
  panel.short:SetWidth(INNER)

  panel.add = w.MakeButton(body, "Add missing reagents to Shopping", 230)
  panel.add:SetPoint("TOPLEFT", panel.short, "BOTTOMLEFT", 0, -8)
  panel.add:SetScript("OnClick", Guarded(AddMissing))

  panel.footer = w.MakeText(panel, "GameFontDisableSmall")
  panel.footer:SetPoint("BOTTOMLEFT", PAD, 10)
  panel.footer:SetWidth(INNER)

  panel:SetScript("OnShow", Guarded(Refresh))
  panel:RegisterEvent("BAG_UPDATE_DELAYED")
  panel:SetScript("OnEvent", Guarded(Refresh))
end

-------------------------------------------------------------------------------
-- Hooking the window
-------------------------------------------------------------------------------

local scrollBox   -- the recipe list's, once hooked

-- Rows on screen only: the list sets each row up again when the window opens
local function RefreshRows()
  if scrollBox and scrollBox.ForEachFrame and scrollBox:IsVisible() then scrollBox:ForEachFrame(SetRowProfit) end
end

-- Shows or hides each part by its setting, then redraws what shows
local function Apply()
  if panel then panel:SetShown(ns.Cfg("professionPanel") and true or false) end
  RefreshRows()
  Refresh()
end

-- Hooks the window once Blizzard_Professions has loaded it. True once hooked.
function P.Hook()
  if panel then return true end
  local window = ProfessionsFrame
  local page = type(window) == "table" and window.CraftingPage
  local form = type(page) == "table" and page.SchematicForm
  local list = type(page) == "table" and page.RecipeList
  if not (form and form.Init and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return false end
  Build(window, page)
  local function Select(recipeInfo)
    panel.recipeID = type(recipeInfo) == "table" and recipeInfo.recipeID or nil
    Refresh()
  end
  hooksecurefunc(form, "Init", Guarded(function(_, recipeInfo) Select(recipeInfo) end))
  if form.GetRecipeInfo then Select(form:GetRecipeInfo()) end   -- a recipe already selected
  if type(list) == "table" and list.ScrollBox and ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
    scrollBox = list.ScrollBox
    ScrollUtil.AddInitializedFrameCallback(scrollBox, Guarded(function(_, row, node) SetRowProfit(row, node) end), P)
  end
  Apply()
  return true
end

-- Prices or settings changed (Mobs.Invalidate): show or hide each part at once, and redraw
-- them with the new prices on the next frame, once for a burst of changes
local pending
function P.Refresh()
  if not panel then return end
  panel:SetShown(ns.Cfg("professionPanel") and true or false)
  if pending then return end
  pending = true
  C_Timer.After(0, Guarded(function()
    pending = false
    Apply()
  end))
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", Guarded(function(self)
  if ProfessionsFrame ~= nil and P.Hook() then self:UnregisterEvent("ADDON_LOADED") end
end))
