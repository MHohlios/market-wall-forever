local addon = require("spec.helpers.addon")

describe("the Settings page", function()
  -- Defaults the Settings page leaves out: tuning constants, and choices made on other pages
  local NOT_ON_PAGE = {
    wallMinUnits = true, baselineDays = true, retainDays = true, retainWeeks = true,
    maxSnaps = true, disenchantShowAll = true, sellDuration = true,
  }

  local ns
  before_each(function() ns = addon.Load() end)

  local function Defs()
    local defs = {}
    for _, group in ipairs(ns.ui.settingGroups) do
      for _, def in ipairs(group.settings) do defs[#defs + 1] = def end
    end
    return defs
  end

  local function Def(key)
    for _, def in ipairs(Defs()) do
      if def.key == key then return def end
    end
  end

  it("lists every setting in exactly one group", function()
    local seen = {}
    for _, def in ipairs(Defs()) do
      assert.is_nil(seen[def.key], def.key .. " is in two groups")
      seen[def.key] = true
    end
    local expected = {}
    for key in pairs(ns.cfgDefaults) do
      if not NOT_ON_PAGE[key] then expected[key] = true end
    end
    assert.same(expected, seen)
  end)

  it("keeps each shortened label on the key it stores", function()
    local renamed = {
      minDisenchantProfit = "Minimum profit", minDisenchantPct = "Minimum profit %", salvagerMode = "Salvager",
      salvagerBonus = "Salvager bonus", staleMinutes = "Grey out watchlist after", baitSearchGap = "Search gap",
      baitMinUnder = "Minimum under the wall", baitConfirmPress = "Confirm each purchase",
      mobDisenchant = "Disenchanting", mobSkinning = "Skinning", mobMinKills = "Kills before reliable",
    }
    for key, label in pairs(renamed) do assert.equal(label, Def(key).label) end
  end)

  it("offers each three-way mode's stored values as Auto, On and Off", function()
    local function Switch(key)
      local shown = {}
      for _, mode in ipairs(Def(key).modes) do shown[#shown + 1] = mode.key .. "=" .. mode.label end
      return table.concat(shown, " ")
    end
    assert.equal("auto=Auto always=On never=Off", Switch("mobDisenchant"))
    assert.equal("auto=Auto always=On never=Off", Switch("mobSkinning"))
    assert.equal("auto=Auto on=On off=Off", Switch("salvagerMode"))
  end)

  it("reads a typed value with or without the unit it is shown with", function()
    assert.equal(45, ns.ui.ParseSetting(Def("staleMinutes"), "45 min"))
    assert.equal(45, ns.ui.ParseSetting(Def("staleMinutes"), "45"))
    assert.equal(2, ns.ui.ParseSetting(Def("baitSearchGap"), "2 s"))
    assert.is_nil(ns.ui.ParseSetting(Def("baitSearchGap"), "0.5 s"))
  end)

  describe("built", function()
    local P

    local function Group(title)
      for _, group in ipairs(ns.ui.settingGroups) do
        if group.title == title then return group end
      end
    end

    local function Click(button) button.scripts.OnClick(button) end

    before_each(function()
      _G.MarketWallDB = { cfg = {} }
      P = ns.SettingsPage
    end)

    after_each(function() _G.MarketWallDB = nil end)

    describe("search", function()
      local function Found(query)
        local found = {}
        for _, section in ipairs(P.Search(query)) do
          local keys = {}
          for _, def in ipairs(section.settings) do keys[#keys + 1] = def.key end
          found[#found + 1] = section.group.title .. ": " .. table.concat(keys, " ")
        end
        return found
      end

      it("finds settings by a word in the label, in any case", function()
        assert.same({ "Bait Detect: baitSearchGap" }, Found("SEARCH gap"))
      end)

      it("finds settings by words in the description alone", function()
        assert.same({ "Mob values: mobRareShare" }, Found("rare drops"))
      end)

      it("lists matches under their groups, in page order", function()
        assert.same({ "Disenchant: salvagerMode salvagerBonus" }, Found("salvager"))
        assert.same({ "Snipes and Dips: minSnipeProfit", "Disenchant: minDisenchantProfit" }, Found("left out profit"))
      end)

      it("finds nothing when one word matches no setting", function()
        assert.same({}, Found("salvager wombat"))
      end)
    end)

    describe("changed settings", function()
      it("counts a setting as changed only when its value differs from the default", function()
        assert.is_false(P.IsChanged(Def("ahCut")))
        MarketWallDB.cfg.ahCut = 0.05   -- stored, but the default
        assert.is_false(P.IsChanged(Def("ahCut")))
        MarketWallDB.cfg.ahCut = 0.1
        assert.is_true(P.IsChanged(Def("ahCut")))
        MarketWallDB.cfg.sound = false
        assert.is_true(P.IsChanged(Def("sound")))
      end)

      it("shows each kind of default as its control does", function()
        assert.equal("5%", P.DefaultText(Def("ahCut")))
        assert.equal("1s", addon.Plain(P.DefaultText(Def("minSnipeProfit"))))
        assert.equal("60 min", P.DefaultText(Def("staleMinutes")))
        assert.equal("On", P.DefaultText(Def("sound")))
        assert.equal("Auto", P.DefaultText(Def("mobSkinning")))
      end)

      it("marks a rail group while any of its settings is changed", function()
        local group = Group("Snipes and Dips")
        assert.is_false(P.GroupChanged(group))
        MarketWallDB.cfg.dipPct = 0.3
        assert.is_true(P.GroupChanged(group))
        assert.is_false(P.GroupChanged(Group("Prices and data")))
        MarketWallDB.cfg.dipPct = nil
        assert.is_false(P.GroupChanged(group))
      end)
    end)

    describe("resets", function()
      it("restores one setting's default from its row, Salvager's included", function()
        MarketWallDB.cfg = { dipPct = 0.3, salvagerBonus = 15, ahCut = 0.1 }
        P.ResetSetting(Def("dipPct"))
        P.ResetSetting(Def("salvagerBonus"))
        assert.same({ ahCut = 0.1 }, MarketWallDB.cfg)
      end)

      it("restores a group's defaults but keeps the Salvager ones, imported once from Disenchantry", function()
        MarketWallDB.cfg = { minDisenchantProfit = 1, minDisenchantPct = 0.5, salvagerMode = "on", salvagerBonus = 15, ahCut = 0.1 }
        P.ResetGroup(Group("Disenchant"))
        assert.same({ salvagerMode = "on", salvagerBonus = 15, ahCut = 0.1 }, MarketWallDB.cfg)
        assert.is_true(P.GroupChanged(Group("Disenchant")))   -- Salvager still differs from its default
      end)
    end)

    describe("the page", function()
      local page

      before_each(function() page = P.Build(CreateFrame("Frame"), 0) end)

      it("has one rail entry per group, in the table's order", function()
        assert.equal(#ns.ui.settingGroups, #page.entries)
        for i, group in ipairs(ns.ui.settingGroups) do assert.equal(group, page.entries[i].group) end
      end)

      it("saves a segment click as the stored mode", function()
        Click(page.rows.mobSkinning.control.buttons[2])
        assert.equal("always", MarketWallDB.cfg.mobSkinning)
      end)

      it("flips an on/off switch", function()
        Click(page.rows.sound.control)
        assert.is_false(MarketWallDB.cfg.sound)
        Click(page.rows.sound.control)
        assert.is_true(MarketWallDB.cfg.sound)
      end)

      it("restores a row's default from its reset link, and the group reset from the footer", function()
        MarketWallDB.cfg = { dipPct = 0.3, minSnipeProfit = 5 }
        Click(page.rows.dipPct.reset)
        assert.same({ minSnipeProfit = 5 }, MarketWallDB.cfg)
        page.selected = Group("Snipes and Dips")
        Click(page.resetGroup)
        assert.same({}, MarketWallDB.cfg)
      end)

      -- As the game does: a click elsewhere leaves the box focused, and losing focus saves its text
      local function FocusedBox(key, text)
        local box, focused = page.rows[key].control, true
        function box.HasFocus() return focused end
        function box.GetText() return text end
        function box.SetText(_, to) text = to end
        function box.ClearFocus(self)
          if not focused then return end
          focused = false
          self.scripts.OnEditFocusLost(self)
        end
        return box
      end

      it("keeps a row's reset when its box had focus", function()
        MarketWallDB.cfg.dipPct = 0.3
        local box = FocusedBox("dipPct", "30%")
        Click(page.rows.dipPct.reset)
        box:ClearFocus()
        assert.is_nil(MarketWallDB.cfg.dipPct)
        assert.equal("10%", box:GetText())
      end)

      it("keeps a group reset when one of its boxes had focus", function()
        MarketWallDB.cfg.dipPct = 0.3
        local box = FocusedBox("dipPct", "30%")
        page.selected = Group("Snipes and Dips")
        Click(page.resetGroup)
        box:ClearFocus()
        assert.is_nil(MarketWallDB.cfg.dipPct)
      end)

      it("shows an edit on one page on every other, as the Options page and the Market tab do", function()
        local other = P.Build(CreateFrame("Frame"), 0)
        local shown, dotShown = nil, nil
        function other.rows.sound.control.ShowValue(_, on) shown = on end
        for _, entry in ipairs(other.entries) do
          if entry.group == Group("Scanning and alerts") then
            function entry.dot.SetShown(_, on) dotShown = on end
          end
        end
        Click(page.rows.sound.control)
        assert.is_false(shown)
        assert.is_true(dotShown)   -- Scanning and alerts now holds a changed setting
      end)
    end)
  end)
end)
