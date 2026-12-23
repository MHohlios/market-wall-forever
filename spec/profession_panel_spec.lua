local addon = require("spec.helpers.addon")

local THREAD, CLOTH, PRODUCT = 1, 2, 3
local BAG, ROBE = 101, 102   -- recipe IDs

describe("the profession window", function()
  local ns, fire, page, rows, panel

  local function Slot(id, count) return { reagents = { { itemID = id } }, quantityRequired = count } end

  local SCHEMATICS = {
    [BAG] = { outputItemID = PRODUCT, reagentSlotSchematics = { Slot(THREAD, 2), Slot(CLOTH, 3) } },
    [ROBE] = { outputItemID = 4, reagentSlotSchematics = { Slot(CLOTH, 1) } },   -- product never priced
  }
  local WALLS = { [THREAD] = 10, [CLOTH] = 100, [PRODUCT] = 1000 }

  -- A row frame whose profit text remembers what it shows
  local function Text()
    local text = { shown = false }
    function text:SetText(value) self.text = value end
    function text:Show() self.shown = true end
    function text:Hide() self.shown = false end
    return setmetatable(text, { __index = function() return function() return 0 end end })
  end

  -- A recipe's name, as wide as the game left it
  local function Label(width)
    return {
      width = width,
      GetText = function() return "Runecloth Bag" end,
      GetWidth = function(self) return self.width end,
      SetWidth = function(self, w) self.width = w end,
    }
  end

  local function Row(recipeID, label)
    local data = { recipeInfo = { recipeID = recipeID } }
    return { node = { GetData = function() return data end }, CreateFontString = Text, GetWidth = function() return 300 end,
      Label = label }
  end

  local function Profits()
    local out = {}
    for i, row in ipairs(rows) do
      local text = row.marketWallProfit
      out[i] = text and text.shown and addon.Plain(text.text) or false
    end
    return out
  end

  -- As the Settings page's on/off switch saves
  local function Toggle(key, value)
    ns.ui.SaveSetting(key, value)
  end

  before_each(function()
    panel = nil
    ns, fire = addon.Load()
    fire("ADDON_LOADED", addon.ADDON)
    _G.C_Timer = { After = function(_, fn) fn() end }
    _G.C_Item = { GetItemCount = function(id) return id == THREAD and 20 or 0 end }
    _G.C_TradeSkillUI = { GetRecipeSchematic = function(id) return SCHEMATICS[id] end }
    _G.hooksecurefunc = function(t, name, hook)
      local original = t[name]
      t[name] = function(...)
        original(...)
        hook(...)
      end
    end
    ns.Professions.Context = function()
      return {
        prices = {
          buy = function() end, vendor = function() end, deposit = function() return 0 end,
          wall = function(id) return WALLS[id], true end, disenchant = function() end,
        },
        opts = { cut = 0.05 }, days = function() end, today = 1,
      }
    end

    -- the panel is the frame made on the crafting page; it remembers whether it shows
    local create = _G.CreateFrame
    _G.CreateFrame = function(kind, name, parent, ...)
      local frame = create(kind, name, parent, ...)
      if parent == page then
        panel = frame
        frame.shown = true
        function frame:SetShown(shown) self.shown = shown end
        function frame:IsVisible() return self.shown end
      end
      if kind == "EditBox" then frame.GetText = function() return "1" end end
      return frame
    end

    rows = { Row(BAG), Row(ROBE) }
    local scrollBox = {
      ForEachFrame = function(_, fn)
        for _, row in ipairs(rows) do fn(row, row.node) end
      end,
      IsVisible = function() return true end,
    }
    _G.ScrollUtil = { AddInitializedFrameCallback = function(box, callback) box.initialized = callback end }
    page = { SchematicForm = { Init = function() end }, RecipeList = { ScrollBox = scrollBox } }
    _G.ProfessionsFrame = { CraftingPage = page }
  end)

  after_each(function()
    _G.C_Timer, _G.C_Item, _G.C_TradeSkillUI, _G.hooksecurefunc, _G.ScrollUtil, _G.ProfessionsFrame =
      nil, nil, nil, nil, nil, nil
  end)

  it("hooks the window once Blizzard_Professions loads it, and gives each recipe row its profit", function()
    fire("ADDON_LOADED", "Blizzard_Professions")
    -- 1000 after the 5% cut, less 2 x 10 + 3 x 100
    assert.same({ "+6s 30c", "no data" }, Profits())
    assert.is_true(panel.shown)
  end)

  it("prices a row the list initializes as it scrolls", function()
    fire("ADDON_LOADED", "Blizzard_Professions")
    local row = Row(BAG)
    page.RecipeList.ScrollBox.initialized(nil, row, row.node)
    assert.equal("+6s 30c", addon.Plain(row.marketWallProfit.text))
  end)

  it("fills the panel for each recipe the schematic form shows, without errors", function()
    fire("ADDON_LOADED", "Blizzard_Professions")
    for _, recipeID in ipairs({ BAG, ROBE, 999 }) do page.SchematicForm:Init({ recipeID = recipeID }) end
    assert.is_nil(ns.ProfessionPanel.lastError)
  end)

  it("puts the reagents you're short for the crafts on Shopping with Restock on", function()
    fire("ADDON_LOADED", "Blizzard_Professions")
    local evaluation = ns.ProfessionPanel.Evaluation(BAG)
    local plan = ns.Crafting.ForCrafts(evaluation, 4, ns.Shopping.Have)
    ns.Shopping.AddMissing(plan.reagents)
    assert.is_nil(ns.R().shopping[THREAD])   -- 20 held covers 8
    assert.same({ 12, true }, { ns.R().shopping[CLOTH].keep, ns.R().shopping[CLOTH].restock })
  end)

  it("hides and brings back each part at once when its setting is toggled", function()
    fire("ADDON_LOADED", "Blizzard_Professions")
    Toggle("professionPanel", false)
    assert.is_false(panel.shown)
    assert.same({ "+6s 30c", "no data" }, Profits())

    Toggle("professionRowProfit", false)
    assert.same({ false, false }, Profits())

    Toggle("professionPanel", true)
    Toggle("professionRowProfit", true)
    assert.is_true(panel.shown)
    assert.same({ "+6s 30c", "no data" }, Profits())
  end)

  it("prices a recipe once its schematic loads", function()
    fire("ADDON_LOADED", "Blizzard_Professions")
    local LATE = 103   -- a recipe no row has priced yet
    local unavailable = ns.ProfessionPanel.Evaluation(LATE)
    SCHEMATICS[LATE] = SCHEMATICS[BAG]
    assert.is_nil(unavailable)
    assert.equal(630, ns.ProfessionPanel.Evaluation(LATE).profit)
    SCHEMATICS[LATE] = nil
  end)

  it("has a Professions group on the Settings rail whose reset turns both parts back on", function()
    local group = ns.ui.settingGroups[#ns.ui.settingGroups]
    assert.same({ "Professions", "professionPanel", "professionRowProfit" },
      { group.title, group.settings[1].key, group.settings[2].key })
    assert.equal(1, #ns.SettingsPage.Search("profit in recipe list"))

    fire("ADDON_LOADED", "Blizzard_Professions")
    Toggle("professionPanel", false)
    Toggle("professionRowProfit", false)
    assert.is_true(ns.SettingsPage.GroupChanged(group))
    ns.SettingsPage.ResetGroup(group)
    ns.Mobs.Invalidate()   -- as the page does after any change
    assert.is_true(panel.shown)
    assert.same({ "+6s 30c", "no data" }, Profits())
  end)

  it("narrows a long name to fit the profit, and gives back its width when the setting is off", function()
    local label = Label(290)
    rows = { Row(BAG, label) }
    fire("ADDON_LOADED", "Blizzard_Professions")
    assert.is_true(label.width < 290)
    ns.Mobs.Invalidate()   -- redrawn with new prices before the setting goes off
    Toggle("professionRowProfit", false)
    assert.equal(290, label.width)
  end)

  it("reprices the rows after a scan changes prices", function()
    fire("ADDON_LOADED", "Blizzard_Professions")
    WALLS[PRODUCT] = 2000
    ns.Mobs.Invalidate()
    WALLS[PRODUCT] = 1000
    assert.same({ "+15s 80c", "no data" }, Profits())
  end)

  describe("docked beside the window", function()
    -- Hooks the window, and returns the panel's anchors to it: point = { relativePoint, x, y }
    local function Hooked(tab)
      local anchors = {}
      local create = _G.CreateFrame
      _G.CreateFrame = function(kind, name, parent, ...)
        local frame = create(kind, name, parent, ...)
        if parent == page then
          local setPoint = frame.SetPoint
          frame.SetPoint = function(self, point, relative, relativePoint, x, y)
            if relative == _G.ProfessionsFrame then anchors[point] = { relativePoint, x, y } end
            return setPoint(self, point, relative, relativePoint, x, y)
          end
        end
        return frame
      end
      _G.ProfessionsFrame.ProfessionsOverviewTab = tab
      fire("ADDON_LOADED", "Blizzard_Professions")
      return anchors
    end

    it("starts past the profession-switch tabs on the window's right edge", function()
      local anchors = Hooked({ GetWidth = function() return 43 end })
      assert.same({ "TOPRIGHT", 43, 0 }, anchors.TOPLEFT)
      assert.same({ "BOTTOMRIGHT", 43, 0 }, anchors.BOTTOMLEFT)
    end)

    it("stays flush against the window when it has no tabs", function()
      local anchors = Hooked(nil)
      assert.same({ "TOPRIGHT", 0, 0 }, anchors.TOPLEFT)
      assert.same({ "BOTTOMRIGHT", 0, 0 }, anchors.BOTTOMLEFT)
    end)
  end)

  it("shows nothing, and raises no error, when the window is missing or another shape", function()
    _G.ProfessionsFrame = nil
    assert.has_no.errors(function() fire("ADDON_LOADED", "Blizzard_Professions") end)
    _G.ProfessionsFrame = { CraftingPage = {} }
    assert.has_no.errors(function() fire("ADDON_LOADED", "Blizzard_Professions") end)
    assert.is_false(ns.ProfessionPanel.Hook())
    assert.is_nil(panel)
    assert.has_no.errors(function() ns.Mobs.Invalidate() end)
  end)
end)
