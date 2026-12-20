-- MarketWall: the Settings page, in MarketWall's window and in Esc > Options > AddOns, from one builder
local _, ns = ...

-- The flat dark palette, for the Settings page and the MarketWall window
ns.FLAT = {
  page = { 0.047, 0.051, 0.063, 1 },     -- the pane, and the inside of boxes
  rail = { 0.082, 0.090, 0.110, 1 },
  line = { 0.149, 0.165, 0.200, 1 },     -- dividers, the footer button
  border = { 0.220, 0.235, 0.290, 1 },   -- 1 px borders, a switch that is off
  rowLine = { 1, 1, 1, 0.06 },
  hover = { 1, 1, 1, 0.045 },
  accent = { 1, 0.761, 0.302, 1 },       -- gold: selection, changed values, a switch that is on
  selected = { 1, 0.761, 0.302, 0.10 },
  text = { 0.933, 0.933, 1, 1 },
  muted = { 0.620, 0.651, 0.722, 1 },    -- rail entries, options not chosen
  dim = { 0.533, 0.565, 0.627, 1 },      -- descriptions
  faint = { 0.400, 0.400, 0.467, 1 },    -- "Default", hints
}
local C = ns.FLAT

local P = {}
ns.SettingsPage = P

-------------------------------------------------------------------------------
-- What the page shows: changed settings, search results and resets
-------------------------------------------------------------------------------
function P.IsChanged(def)
  return ns.Cfg(def.key) ~= ns.cfgDefaults[def.key]
end

-- A rail entry's gold dot
function P.GroupChanged(group)
  for _, def in ipairs(group.settings) do
    if P.IsChanged(def) then return true end
  end
  return false
end

local function HasEveryWord(text, words)
  for _, word in ipairs(words) do
    if not text:find(word, 1, true) then return false end
  end
  return true
end

-- The settings whose label or description holds every typed word, any case, as
-- { { group, settings } } in page order, leaving out groups with none
function P.Search(query)
  local words = {}
  for word in query:lower():gmatch("%S+") do words[#words + 1] = word end
  local results = {}
  for _, group in ipairs(ns.ui.settingGroups) do
    local found = {}
    for _, def in ipairs(group.settings) do
      if HasEveryWord((def.label .. " " .. def.tip):lower(), words) then found[#found + 1] = def end
    end
    if #found > 0 then results[#results + 1] = { group = group, settings = found } end
  end
  return results
end

-- A row's own reset restores its default, the Salvager ones included
function P.ResetSetting(def)
  MarketWallDB.cfg[def.key] = nil
end

-- Reset this group leaves the settings imported once from Disenchantry alone
function P.ResetGroup(group)
  for _, def in ipairs(group.settings) do
    if not ns.KEPT_ON_RESET[def.key] then MarketWallDB.cfg[def.key] = nil end
  end
end

-- The default as the row's reset link shows it
function P.DefaultText(def)
  local default = ns.cfgDefaults[def.key]
  if def.kind == "bool" then return default and "On" or "Off" end
  if def.kind == "mode" then
    for _, mode in ipairs(def.modes) do
      if mode.key == default then return mode.label end
    end
  end
  return ns.ui.FormatSetting(def, default)
end

-------------------------------------------------------------------------------
-- Flat pieces
-------------------------------------------------------------------------------
local RESET_ICON = "|TInterface\\Buttons\\UI-RefreshButton:12:12|t "

local function SetColor(region, color)
  if region.SetColorTexture then
    region:SetColorTexture(color[1], color[2], color[3], color[4])
  else
    region:SetTextColor(color[1], color[2], color[3], color[4])
  end
end

local function Fill(frame, color, layer)
  local texture = frame:CreateTexture(nil, layer or "BACKGROUND")
  texture:SetAllPoints()
  SetColor(texture, color)
  return texture
end

-- A 1 px border just inside frame; frame:SetBorderColor recolours it
local function Border(frame, color)
  local edges = {}
  for i, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local edge = frame:CreateTexture(nil, "BORDER")
    edge:SetPoint(side[1])
    edge:SetPoint(side[2])
    if i <= 2 then edge:SetHeight(1) else edge:SetWidth(1) end
    SetColor(edge, color)
    edges[i] = edge
  end
  function frame.SetBorderColor(_, to)
    for _, edge in ipairs(edges) do SetColor(edge, to) end
  end
end

local function Text(parent, font, color, justify)
  local text = ns.widgets.MakeText(parent, font, justify)
  SetColor(text, color)
  return text
end
P.SetColor, P.Fill, P.Border, P.Text = SetColor, Fill, Border, Text   -- for the window around the pages (Window.lua)

-------------------------------------------------------------------------------
-- Controls: each saves, then Changed() redraws every Settings page and MarketWall's window
-------------------------------------------------------------------------------
local pages = {}

local function Changed()
  ns.Mobs.Invalidate()   -- prices, the cut and the mob settings all feed mob values
  ns.UpdateMinimapButton()
  for _, page in ipairs(pages) do page:Refresh() end
  ns.RefreshUI()
end

local SWITCH_W, SWITCH_H, KNOB = 30, 16, 12
local function OnOffSwitch(row, def)
  local switch = CreateFrame("Button", nil, row)
  switch:SetSize(SWITCH_W, SWITCH_H)
  switch.track = Fill(switch, C.border)
  switch.knob = switch:CreateTexture(nil, "ARTWORK")
  switch.knob:SetSize(KNOB, KNOB)
  switch:SetScript("OnClick", function()
    ns.ui.SaveSetting(def.key, not ns.Cfg(def.key))
    Changed()
  end)
  function switch.ShowValue(_, on)
    SetColor(switch.track, on and C.accent or C.border)
    SetColor(switch.knob, on and C.rail or C.muted)
    switch.knob:ClearAllPoints()
    switch.knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
  end
  return switch, SWITCH_W
end

-- Auto / On / Off side by side in one border, the chosen one filled gold
local SEGMENT_H, SEGMENT_PAD = 18, 9
local function Segments(row, def)
  local segments = CreateFrame("Frame", nil, row)
  Border(segments, C.border)
  segments.buttons = {}
  local x = 1
  for i, mode in ipairs(def.modes) do
    local button = CreateFrame("Button", nil, segments)
    button.key = mode.key
    button.fill = Fill(button, C.accent)
    button.text = Text(button, "GameFontHighlightSmall", C.muted, "CENTER")
    button.text:SetPoint("CENTER")
    button.text:SetText(mode.label)
    local width = button.text:GetStringWidth() + 2 * SEGMENT_PAD
    button:SetSize(width, SEGMENT_H - 2)
    button:SetPoint("LEFT", x, 0)
    x = x + width
    button:SetScript("OnClick", function()
      if ns.Cfg(def.key) == mode.key then return end
      ns.ui.SaveSetting(def.key, mode.key)
      Changed()
    end)
    segments.buttons[i] = button
  end
  local width = x + 1
  segments:SetSize(width, SEGMENT_H)
  function segments.ShowValue(_, key)
    for _, button in ipairs(segments.buttons) do
      local on = button.key == key
      button.fill:SetShown(on)
      SetColor(button.text, on and C.rail or C.muted)
    end
  end
  return segments, width
end

-- The window's value box, ui.SettingEdit, with its template art swapped for a flat box
local function ValueBox(row, def)
  local edit = ns.ui.SettingEdit(row, def, Changed)
  for _, region in ipairs({ edit:GetRegions() }) do
    if region:IsObjectType("Texture") then region:Hide() end
  end
  Fill(edit, C.page)
  Border(edit, C.border)
  edit:SetTextInsets(6, 6, 0, 0)
  edit:SetJustifyH("RIGHT")
  function edit.ShowValue(self)
    if not self:HasFocus() then self:SetText(ns.ui.FormatSetting(def)) end
    self:SetBorderColor(P.IsChanged(def) and C.accent or C.border)
  end
  return edit, edit:GetWidth()
end

local function Control(row, def)
  if def.kind == "bool" then return OnOffSwitch(row, def) end
  if def.kind == "mode" then return Segments(row, def) end
  return ValueBox(row, def)
end

-------------------------------------------------------------------------------
-- Rows: label, description under it, the control, then the reset link at the right
-------------------------------------------------------------------------------
local RESET_W, CONTROL_GAP, DESC_GAP, ROW_PAD = 64, 8, 16, 8

-- A value box keeps its focus through a button click and saves its text when it loses it, so
-- it lets go before a reset, or it would save the old value back over the default
local function DropFocus(row)
  if row.def.kind ~= "bool" and row.def.kind ~= "mode" then row.control:ClearFocus() end
end

local function ResetLink(row, def)
  local link = CreateFrame("Button", nil, row)
  link:SetSize(RESET_W, SEGMENT_H)
  link.text = Text(link, "GameFontHighlightSmall", C.faint, "RIGHT")
  link.text:SetPoint("RIGHT")
  link:SetScript("OnClick", function()
    if not P.IsChanged(def) then return end
    DropFocus(row)
    P.ResetSetting(def)
    Changed()
  end)
  return link
end

local function BuildRow(content, def)
  local row = CreateFrame("Frame", nil, content)
  row.def = def
  row.label = Text(row, "GameFontHighlight", C.text)
  row.label:SetPoint("TOPLEFT", 0, -ROW_PAD)
  row.label:SetText(def.label)
  row.desc = Text(row, "GameFontHighlightSmall", C.dim)
  row.desc:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -2)
  row.desc:SetText(def.tip)
  local rule = row:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetPoint("BOTTOMLEFT")
  rule:SetPoint("BOTTOMRIGHT")
  SetColor(rule, C.rowLine)
  row.reset = ResetLink(row, def)
  row.reset:SetPoint("RIGHT")
  local controlWidth
  row.control, controlWidth = Control(row, def)
  row.control:SetPoint("RIGHT", row.reset, "LEFT", -CONTROL_GAP, 0)
  row.textInset = controlWidth + CONTROL_GAP + RESET_W + DESC_GAP
  row:Hide()
  return row
end

local function RefreshRow(row)
  local def = row.def
  row.control:ShowValue(ns.Cfg(def.key))
  if P.IsChanged(def) then
    row.reset.text:SetText(RESET_ICON .. P.DefaultText(def))
    SetColor(row.reset.text, C.accent)
  else
    row.reset.text:SetText("Default")
    SetColor(row.reset.text, C.faint)
  end
end

-- A row's height follows its description, wrapped to what the control leaves
local function PlaceRow(row, width, y)
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", 0, -y)
  row:SetWidth(width)
  row.label:SetWidth(width - row.textInset)
  row.desc:SetWidth(width - row.textInset)
  local height = 2 * ROW_PAD + row.label:GetStringHeight() + 2 + row.desc:GetStringHeight()
  row:SetHeight(height)
  row:Show()
  return height
end

-------------------------------------------------------------------------------
-- The page
-------------------------------------------------------------------------------
local RAIL_W, RAIL_ENTRY_H, RAIL_PAD, SEARCH_H = 170, 26, 10, 22
local PANE_PAD_X, PANE_PAD_Y, HEADING_H, FOOTER_H = 18, 12, 44, 36
local RESULT_TITLE_H, WHEEL_STEP, SCROLLBAR_W = 26, 40, 6

local function RailEntry(page, rail, group, i)
  local entry = CreateFrame("Button", nil, rail)
  entry.group = group
  entry:SetSize(RAIL_W - 1, RAIL_ENTRY_H)
  entry:SetPoint("TOPLEFT", 0, -(2 * RAIL_PAD + SEARCH_H + (i - 1) * RAIL_ENTRY_H))
  entry.fill = Fill(entry, C.selected)
  entry.bar = entry:CreateTexture(nil, "ARTWORK")
  entry.bar:SetPoint("TOPLEFT")
  entry.bar:SetPoint("BOTTOMLEFT")
  entry.bar:SetWidth(2)
  SetColor(entry.bar, C.accent)
  Fill(entry, C.hover, "HIGHLIGHT")
  entry.text = Text(entry, "GameFontHighlight", C.muted)
  entry.text:SetPoint("LEFT", 12, 0)
  entry.text:SetText(group.title)
  entry.dot = entry:CreateTexture(nil, "ARTWORK")
  entry.dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  entry.dot:SetVertexColor(C.accent[1], C.accent[2], C.accent[3])
  entry.dot:SetSize(6, 6)
  entry.dot:SetPoint("RIGHT", -12, 0)
  entry:SetScript("OnClick", function()
    page.selected = group
    page.search:ClearFocus()
    page.search:SetText("")
    page:Layout()
  end)
  return entry
end

local function SearchBox(page, rail)
  local box = CreateFrame("EditBox", nil, rail)
  box:SetSize(RAIL_W - 2 * RAIL_PAD, SEARCH_H)
  box:SetPoint("TOPLEFT", RAIL_PAD, -RAIL_PAD)
  box:SetAutoFocus(false)
  box:SetFontObject("GameFontHighlightSmall")
  box:SetTextInsets(4, 4, 0, 0)
  Fill(box, C.page)
  Border(box, C.border)
  box:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
  end)
  box:SetScript("OnEnterPressed", box.ClearFocus)
  box:SetScript("OnTextChanged", function(self)
    page.query = strtrim(self:GetText() or "")
    page:Layout()
  end)
  ns.widgets.SetPlaceholder(box, "Search settings")   -- hooks OnTextChanged, so it comes after the script is set
  return box
end

local function BuildRail(page)
  local rail = CreateFrame("Frame", nil, page)
  rail:SetPoint("TOPLEFT")
  rail:SetPoint("BOTTOMLEFT")
  rail:SetWidth(RAIL_W)
  Fill(rail, C.rail)
  local edge = rail:CreateTexture(nil, "BORDER")
  edge:SetPoint("TOPRIGHT")
  edge:SetPoint("BOTTOMRIGHT")
  edge:SetWidth(1)
  SetColor(edge, C.line)
  page.search = SearchBox(page, rail)
  page.entries = {}
  for i, group in ipairs(ns.ui.settingGroups) do page.entries[i] = RailEntry(page, rail, group, i) end
end

-- A thin bar at the pane's right, shown only while the rows don't fit; the wheel scrolls too
local function BuildScrollBar(page)
  local bar = CreateFrame("Slider", nil, page.pane)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(SCROLLBAR_W)
  bar:SetPoint("TOPRIGHT", page.scroll, "TOPRIGHT", SCROLLBAR_W + 6, 0)
  bar:SetPoint("BOTTOMRIGHT", page.scroll, "BOTTOMRIGHT", SCROLLBAR_W + 6, 0)
  Fill(bar, C.line)
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetSize(SCROLLBAR_W, 32)
  SetColor(thumb, C.border)
  bar:SetThumbTexture(thumb)
  bar:SetScript("OnValueChanged", function(_, value) page.scroll:SetVerticalScroll(value) end)
  page.scroll:EnableMouseWheel(true)
  page.scroll:SetScript("OnMouseWheel", function(_, delta)
    local low, high = bar:GetMinMaxValues()
    bar:SetValue(math.max(low, math.min(high, bar:GetValue() - delta * WHEEL_STEP)))
  end)
  return bar
end

local function FlatButton(parent, text)
  local button = CreateFrame("Button", nil, parent)
  Fill(button, C.line)
  Border(button, C.border)
  Fill(button, C.hover, "HIGHLIGHT")
  button.text = Text(button, "GameFontHighlightSmall", C.text, "CENTER")
  button.text:SetPoint("CENTER")
  button.text:SetText(text)
  button:SetSize(button.text:GetStringWidth() + 24, 22)
  return button
end

local function BuildPane(page)
  local pane = CreateFrame("Frame", nil, page)
  pane:SetPoint("TOPLEFT", RAIL_W + PANE_PAD_X, -PANE_PAD_Y)
  pane:SetPoint("BOTTOMRIGHT", -PANE_PAD_X, FOOTER_H)
  page.pane = pane
  page.title = Text(pane, "GameFontHighlightLarge", C.text)
  page.title:SetPoint("TOPLEFT")
  page.subtitle = Text(pane, "GameFontHighlightSmall", C.dim)
  page.subtitle:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -4)
  page.subtitle:SetWordWrap(false)

  page.scroll = CreateFrame("ScrollFrame", nil, pane)
  page.scroll:SetPoint("TOPLEFT", 0, -HEADING_H)
  page.scroll:SetPoint("BOTTOMRIGHT", -(SCROLLBAR_W + 8), 0)
  page.content = CreateFrame("Frame", nil, page.scroll)
  page.content:SetSize(1, 1)
  page.scroll:SetScrollChild(page.content)
  page.scroll:SetScript("OnSizeChanged", function() page:Layout() end)
  page.bar = BuildScrollBar(page)

  page.rows, page.resultTitles = {}, {}
  for _, group in ipairs(ns.ui.settingGroups) do
    for _, def in ipairs(group.settings) do page.rows[def.key] = BuildRow(page.content, def) end
    local title = Text(page.content, "GameFontNormal", C.accent)
    title:SetText(group.title)
    title:Hide()
    page.resultTitles[group] = title
  end

  page.hint = Text(page, "GameFontHighlightSmall", C.faint)
  page.hint:SetPoint("BOTTOMLEFT", RAIL_W + PANE_PAD_X, 14)
  page.hint:SetText("A gold dot marks a group with changed settings.")
  page.resetGroup = FlatButton(page, "Reset this group")
  page.resetGroup:SetPoint("BOTTOMRIGHT", -PANE_PAD_X, 8)
  page.resetGroup:SetScript("OnClick", function()
    for _, row in pairs(page.rows) do DropFocus(row) end
    P.ResetGroup(page.selected)
    Changed()
  end)
end

local function Heading(page, sections)
  if page.query == "" then
    page.title:SetText(page.selected.title)
    page.subtitle:SetText(page.selected.subtitle or "")
    return
  end
  local found = 0
  for _, section in ipairs(sections) do found = found + #section.settings end
  page.title:SetText("Search: " .. page.query)
  page.subtitle:SetText(found == 0 and "No setting matches." or (found .. (found == 1 and " setting" or " settings") .. " found."))
end

-- Which rows show: the selected group's, or while searching every match under its group's title
local function Layout(page)
  local width, y = page.scroll:GetWidth(), 0
  if width == 0 then return end   -- not sized yet: OnSizeChanged lays it out
  for _, row in pairs(page.rows) do row:Hide() end
  for _, title in pairs(page.resultTitles) do title:Hide() end
  local searching = page.query ~= ""
  local sections = searching and P.Search(page.query) or { { group = page.selected, settings = page.selected.settings } }
  for _, section in ipairs(sections) do
    if searching then
      local title = page.resultTitles[section.group]
      title:ClearAllPoints()
      title:SetPoint("TOPLEFT", 0, -(y + 8))
      title:Show()
      y = y + RESULT_TITLE_H
    end
    for _, def in ipairs(section.settings) do y = y + PlaceRow(page.rows[def.key], width, y) end
  end
  page.content:SetSize(width, math.max(y, 1))
  page.subtitle:SetWidth(width)
  Heading(page, sections)
  local overflow = math.max(0, y - page.scroll:GetHeight())
  page.bar:SetMinMaxValues(0, overflow)
  page.bar:SetValue(0)
  page.scroll:SetVerticalScroll(0)
  page.bar:SetShown(overflow > 0)
  page.resetGroup:SetShown(not searching)
  for _, entry in ipairs(page.entries) do
    local on = not searching and entry.group == page.selected
    entry.fill:SetShown(on)
    entry.bar:SetShown(on)
    SetColor(entry.text, on and C.text or C.muted)
  end
end

local function Refresh(page)
  for _, row in pairs(page.rows) do RefreshRow(row) end
  for _, entry in ipairs(page.entries) do entry.dot:SetShown(P.GroupChanged(entry.group)) end
end

-- The page, filling parent below top
function P.Build(parent, top)
  local page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -top)
  page:SetPoint("BOTTOMRIGHT")
  Fill(page, C.page)
  page.selected, page.query = ns.ui.settingGroups[1], ""
  page.Layout, page.Refresh = Layout, Refresh
  BuildRail(page)
  BuildPane(page)
  page:SetScript("OnShow", function(self)
    self:Layout()
    self:Refresh()
  end)
  pages[#pages + 1] = page
  return page
end

-- Esc > Options > AddOns > MarketWall: the same page, built the first time it opens
if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
  local canvas = CreateFrame("Frame")
  canvas:SetScript("OnShow", function(self)
    if self.page then return end   -- built: the page's own OnShow redraws it
    self.page = P.Build(self, 0)
    self.page:Layout()
    self.page:Refresh()
  end)
  canvas:Hide()   -- or the game's first Show changes nothing, and OnShow doesn't run
  local category = Settings.RegisterCanvasLayoutCategory(canvas, "MarketWall")
  Settings.RegisterAddOnCategory(category)
end
