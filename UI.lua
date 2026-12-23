-- MarketWall: the pages of its auction house window (the window itself is Window.lua)
local _, ns = ...
local W = ns.Wall

local ui = { view = "watch", limits = {}, sort = { snipes = { col = 6, desc = true } } }   -- Snipes by Profit
ns.ui = ui

local ROWS, ROW_H = 22, 20   -- ROWS: the list pages' rows, the page area's full height
-- Settings, not yet redrawn, starts its contents CONTENT_TOP below the frame it is built on.
-- Window.lua lifts that frame so its first rows sit under its header.
local CONTENT_TOP = 56
local BUY, GAIN, WARN, GREY, LABEL = ns.COLOR.BUY, ns.COLOR.GAIN, ns.COLOR.WARN, ns.COLOR.GREY, ns.COLOR.LABEL

-------------------------------------------------------------------------------
-- The flat kit: one dark palette, and the widgets every page is built from
-------------------------------------------------------------------------------
ns.FLAT = {
  page = { 0.047, 0.051, 0.063, 1 },     -- the pane, and the inside of boxes
  bar = { 0.067, 0.075, 0.094, 1 },      -- title bars, table headers and a panel's footer
  rail = { 0.082, 0.090, 0.110, 1 },
  line = { 0.149, 0.165, 0.200, 1 },     -- dividers, a plain button
  border = { 0.220, 0.235, 0.290, 1 },   -- 1 px borders, a switch that is off
  rowLine = { 1, 1, 1, 0.06 },
  hover = { 1, 1, 1, 0.045 },
  accent = { 1, 0.761, 0.302, 1 },       -- gold: selection, changed values, a switch that is on
  selected = { 1, 0.761, 0.302, 0.10 },
  buy = { 0.373, 0.827, 0.373, 0.08 },   -- green: the listing levels Buy buys, watchlist items to buy
  text = { 0.933, 0.933, 1, 1 },
  muted = { 0.620, 0.651, 0.722, 1 },    -- rail entries, options not chosen
  dim = { 0.533, 0.565, 0.627, 1 },      -- descriptions, sub lines, column titles
  faint = { 0.400, 0.400, 0.467, 1 },    -- "Default", hints
}
local C = ns.FLAT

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

-- A 1 px line just inside one side of frame: "TOP", "BOTTOM", "LEFT" or "RIGHT"
local EDGE_ENDS = { TOP = { "TOPLEFT", "TOPRIGHT" }, BOTTOM = { "BOTTOMLEFT", "BOTTOMRIGHT" }, LEFT = { "TOPLEFT", "BOTTOMLEFT" }, RIGHT = { "TOPRIGHT", "BOTTOMRIGHT" } }
local function Edge(frame, side, color)
  local line = frame:CreateTexture(nil, "BORDER")
  line:SetPoint(EDGE_ENDS[side][1])
  line:SetPoint(EDGE_ENDS[side][2])
  if side == "TOP" or side == "BOTTOM" then line:SetHeight(1) else line:SetWidth(1) end
  SetColor(line, color or C.line)
  return line
end

-- A 1 px border just inside frame; frame:SetBorderColor recolours it
local function Border(frame, color)
  local edges = {}
  for i, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do edges[i] = Edge(frame, side, color) end
  function frame.SetBorderColor(_, to)
    for _, edge in ipairs(edges) do SetColor(edge, to) end
  end
end

local function MakeText(parent, font, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  t:SetJustifyH(justify or "LEFT")
  return t
end

local function ColorText(parent, font, color, justify)
  local text = MakeText(parent, font, justify)
  SetColor(text, color)
  return text
end

-- A flat button. primary makes it the gold one, for a page's main action. Greys out while
-- disabled. button:SetSelected(on) marks the one chosen in a row of choices, gold-tinted with
-- gold text as the rail's selected page is.
local function MakeButton(parent, text, width, primary)
  local fill, edge = primary and C.accent or C.line, primary and C.accent or C.border
  local button = CreateFrame("Button", nil, parent)
  button:SetSize(width or 110, 22)
  local background = Fill(button, fill)
  Border(button, edge)
  Fill(button, C.hover, "HIGHLIGHT")
  button:SetNormalFontObject(primary and "GameFontBlackSmall" or "GameFontHighlightSmall")
  button:SetDisabledFontObject("GameFontDisableSmall")
  button:SetText(text)
  button:SetScript("OnEnable", function(self)
    SetColor(background, fill)
    self:SetBorderColor(edge)
  end)
  button:SetScript("OnDisable", function(self)
    SetColor(background, C.line)
    self:SetBorderColor(C.border)
  end)
  function button.SetSelected(self, on)
    SetColor(background, on and C.selected or fill)
    self:SetBorderColor(on and C.accent or edge)
    self:SetNormalFontObject(on and "GameFontNormalSmall" or (primary and "GameFontBlackSmall" or "GameFontHighlightSmall"))
  end
  return button
end

-- A flat box. The script template keeps the game's focus handling, such as selecting the text
-- on focus, without its grey box.
local function MakeEdit(parent, width)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxScriptTemplate")
  e:SetSize(width, 20)
  e:SetAutoFocus(false)
  e:SetFontObject("GameFontHighlightSmall")
  e:SetTextInsets(6, 6, 0, 0)
  Fill(e, C.page)
  Border(e, C.border)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return e
end

-- A flat on/off switch, gold while on. A click calls onToggle(switch, on) with the flipped value;
-- switch:SetChecked(on) shows a value and switch:GetChecked() reads it. Dims while disabled.
local TOGGLE_W, TOGGLE_H, KNOB = 30, 16, 12
local function MakeToggle(parent, onToggle)
  local toggle = CreateFrame("Button", nil, parent)
  toggle:SetSize(TOGGLE_W, TOGGLE_H)
  local track = Fill(toggle, C.border)
  local knob = toggle:CreateTexture(nil, "ARTWORK")
  knob:SetSize(KNOB, KNOB)
  function toggle:SetChecked(on)
    self.checked = on and true or false
    SetColor(track, on and C.accent or C.border)
    SetColor(knob, on and C.rail or C.muted)
    knob:ClearAllPoints()
    knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
  end
  function toggle:GetChecked() return self.checked end
  toggle:SetScript("OnClick", function(self)
    self:SetChecked(not self.checked)
    onToggle(self, self.checked)
  end)
  toggle:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
  toggle:SetScript("OnDisable", function(self) self:SetAlpha(0.4) end)
  toggle:SetChecked(false)
  return toggle
end

-- Small gold capitals over a panel. title:SetTitle(text) capitalises plain text.
local function PanelTitle(parent)
  local title = ColorText(parent, "GameFontNormalSmall", C.accent)
  title:SetWordWrap(false)
  function title.SetTitle(self, to) self:SetText(to:upper()) end
  return title
end

-- A page's top strip, across the top of parent: bar.title, a grey bar.sub after it, and the
-- page's controls at the right, each added with bar:AddRight(control, gap) to the left of the
-- last, gap (TITLE_GAP by default) apart
local TITLE_BAR_H, TITLE_PAD, TITLE_GAP = 38, 14, 6
local MIN_SUB_W = 60   -- the sub line hides when a long title leaves it less
local function TitleBar(parent, title)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetPoint("TOPLEFT")
  bar:SetPoint("TOPRIGHT")
  bar:SetHeight(TITLE_BAR_H)
  Fill(bar, C.bar)
  Edge(bar, "BOTTOM")
  bar.title = ColorText(bar, "GameFontHighlightLarge", C.text)
  bar.title:SetPoint("LEFT", TITLE_PAD, 0)
  bar.title:SetText(title)
  bar.sub = ColorText(bar, "GameFontHighlightSmall", C.dim)
  bar.sub:SetPoint("LEFT", bar.title, "RIGHT", 10, 0)
  bar.sub:SetWordWrap(false)
  local last
  function bar.AddRight(self, control, gap)
    if last then
      control:SetPoint("RIGHT", last, "LEFT", -(gap or TITLE_GAP), 0)
    else
      control:SetPoint("RIGHT", self, "RIGHT", -TITLE_PAD, 0)
    end
    last = control
  end
  -- Sets a title anchored 8 after the control after: a long one ends gap short of the control
  -- before, cut short, and the sub line gives way to it when that leaves it under MIN_SUB_W
  function bar.FitTitle(self, text, after, before, gap)
    self.title:SetWidth(0)   -- unbounded, so the text measures its full width
    self.title:SetText(text)
    local left, right = after:GetRight(), before:GetLeft()
    local room = left and right and right - left - 8 - gap
    local width = room and math.min(self.title:GetStringWidth(), room)
    if width then self.title:SetWidth(width) end
    self.sub:SetShown(not room or room - width >= MIN_SUB_W)
  end
  return bar
end

-- A page's or panel's bottom strip, across the bottom of parent, with a line along its top
local FOOT_BAR_H = 34
local function FootBar(parent)
  local foot = CreateFrame("Frame", nil, parent)
  foot:SetPoint("BOTTOMLEFT")
  foot:SetPoint("BOTTOMRIGHT")
  foot:SetHeight(FOOT_BAR_H)
  Fill(foot, C.bar)
  Edge(foot, "TOP")
  return foot
end

-- Blizzard's top tab, sized to its label. Tabs are views; actions stay buttons.
local TAB_PADDING = 12
local function FitTab(tab) PanelTemplates_TabResize(tab, TAB_PADDING) end
local function MakeTab(parent, text)
  local tab = CreateFrame("Button", nil, parent, "PanelTopTabButtonTemplate")
  tab:SetText(text)
  tab:SetScript("OnShow", FitTab)   -- in place of the template's own sizing, which runs wider
  FitTab(tab)
  PanelTemplates_DeselectTab(tab)
  return tab
end

-- The selected tab joins the panel under it, with gold label text rather than Blizzard's white
local function SelectTab(tab, selected)
  if selected then
    PanelTemplates_SelectTab(tab)
    tab:SetDisabledFontObject(GameFontNormalSmall)
  else
    PanelTemplates_DeselectTab(tab)
  end
end

-- A row of tabs whose bottoms sit on a line across parent, y below its top, from x. The line
-- runs under them, so the selected tab reads as joined to the panel. Returns the tabs by key.
local TAB_LINE = { 0.35, 0.27, 0.13, 1 }
local function MakeTabRow(parent, x, y, defs, onSelect)
  local line = parent:CreateTexture(nil, "BACKGROUND", nil, 2)
  line:SetColorTexture(TAB_LINE[1], TAB_LINE[2], TAB_LINE[3], TAB_LINE[4])
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 0, -y)
  line:SetPoint("TOPRIGHT", 0, -y)
  local tabs, previous = {}, nil
  for _, def in ipairs(defs) do
    local tab = MakeTab(parent, def.label)
    if previous then tab:SetPoint("BOTTOMLEFT", previous, "BOTTOMRIGHT", 0, 0) else tab:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", x, -y) end
    tab:SetScript("OnClick", function() onSelect(def.key) end)
    tabs[def.key] = tab
    previous = tab
  end
  return tabs
end

-- A segmented control: the options side by side in one border, the selected one filled gold.
-- options: { { key, label } }; onSelect(key) runs when the player picks another option, and
-- switch:Select(key) shows one selected. As wide as its labels; anchor it by any point.
local SEGMENT_H, SEGMENT_PAD = 18, 9
local function MakeSwitch(parent, options, onSelect)
  local switch = CreateFrame("Frame", nil, parent)
  Border(switch, C.border)
  switch.buttons = {}
  local x = 1
  for i, option in ipairs(options) do
    local button = CreateFrame("Button", nil, switch)
    button.key = option.key
    button.fill = Fill(button, C.accent)
    button.fill:Hide()   -- until Select shows one
    Fill(button, C.hover, "HIGHLIGHT")
    button.text = ColorText(button, "GameFontHighlightSmall", C.muted, "CENTER")
    button.text:SetPoint("CENTER")
    button.text:SetText(option.label)
    local width = button.text:GetStringWidth() + 2 * SEGMENT_PAD
    button:SetSize(width, SEGMENT_H - 2)
    button:SetPoint("LEFT", x, 0)
    x = x + width
    button:SetScript("OnClick", function(self)
      if switch.selected == self.key then return end
      switch:Select(self.key)
      onSelect(self.key)
    end)
    switch.buttons[i] = button
  end
  switch:SetSize(x + 1, SEGMENT_H)

  function switch:Select(key)
    self.selected = key
    for _, button in ipairs(self.buttons) do
      local on = button.key == key
      button.fill:SetShown(on)
      SetColor(button.text, on and C.rail or C.muted)
    end
  end
  return switch
end

local function Pct(x)
  return string.format("%d%%", ns.Round(x * 100))
end

-- How long ago t was, for a table cell: "20 min", "2 h", "3 d"
local function ShortAge(t)
  local s = time() - t
  if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min" end
  if s < 86400 then return math.floor(s / 3600) .. " h" end
  return math.floor(s / 86400) .. " d"
end

local function ShowTip(owner, title, body, extra)
  if not GameTooltip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_TOP")
  if title == "" then   -- an untitled column's hover: the body leads, with no empty title line
    GameTooltip:SetText(body, 1, 1, 1, 1, true)
  else
    GameTooltip:SetText(title, 1, 0.82, 0)
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
  end
  if extra then GameTooltip:AddLine(extra, 0.6, 0.6, 0.6, true) end
  GameTooltip:Show()
end

local function HideTip()
  if GameTooltip then GameTooltip:Hide() end
end

-- Shift-clicking an item while the box has focus hands the item's link to onLink
local function OnLinkInsert(box, onLink)
  local function Insert(link)
    if box:IsVisible() and box:HasFocus() and type(link) == "string" then onLink(link) end
  end
  if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", Insert) end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", Insert) end
end

-------------------------------------------------------------------------------
-- Pop-up menu and text prompt
-------------------------------------------------------------------------------
local MENU_ROW_H, MENU_LINGER = 18, 1.5
local menu

local function MenuButton(i)
  local button = CreateFrame("Button", nil, menu)
  button:SetHeight(MENU_ROW_H)
  button:SetPoint("TOPLEFT", 6, -6 - (i - 1) * MENU_ROW_H)
  button:SetPoint("RIGHT", -6, 0)
  button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  button.text = MakeText(button, "GameFontHighlightSmall")
  button.text:SetPoint("LEFT", 4, 0)
  button:SetScript("OnClick", function(self)
    menu:Hide()
    self.item.onClick()
  end)
  return button
end

-- A menu at the cursor. items: { { text =, onClick =, color = }, ... }; an item with no onClick
-- is a heading, or greyed out when disabled is set; color (an ns.COLOR code) tints a choice, such
-- as red for one that deletes. It closes on a choice, on Escape, or once the mouse has been off
-- it for a moment.
local function ShowMenu(items)
  if not menu then
    menu = CreateFrame("Frame", "MarketWallMenu", UIParent)
    menu:SetFrameStrata("DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    local edge = menu:CreateTexture(nil, "BACKGROUND", nil, 0)
    edge:SetAllPoints()
    edge:SetColorTexture(0.35, 0.29, 0.16, 1)
    local bg = menu:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.05, 0.07, 0.07, 0.97)
    menu.buttons = {}
    menu:SetScript("OnUpdate", function(self, dt)
      self.away = self:IsMouseOver() and 0 or self.away + dt
      if self.away > MENU_LINGER then self:Hide() end
    end)
    table.insert(UISpecialFrames, "MarketWallMenu")
  end
  local width = 80
  for i, item in ipairs(items) do
    local button = menu.buttons[i] or MenuButton(i)
    menu.buttons[i] = button
    button.item = item
    local color = (item.disabled and GREY) or (not item.onClick and LABEL) or item.color or ""
    button.text:SetText(color .. item.text .. (color ~= "" and "|r" or ""))
    button:SetEnabled(item.onClick ~= nil and not item.disabled)
    button:Show()
    width = math.max(width, button.text:GetStringWidth())
  end
  for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
  menu:SetSize(width + 22, #items * MENU_ROW_H + 12)
  local x, y = GetCursorPosition()
  local scale = UIParent:GetEffectiveScale()
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 8, y / scale + 8)
  menu.away = 0
  menu:Show()
end

local function PromptBox(popup)
  return popup.editBox or popup.EditBox or popup:GetEditBox()
end

local function Answer(popup, data)
  local text = strtrim(PromptBox(popup):GetText() or "")
  if text ~= "" then data.onAccept(text) end
end

StaticPopupDialogs["MARKETWALL_PROMPT"] = {
  text = "%s",
  button1 = OKAY,
  button2 = CANCEL,
  hasEditBox = true,
  OnShow = function(self, data)
    local box = PromptBox(self)
    box:SetText(data and data.initial or "")
    box:HighlightText()
    box:SetFocus()
  end,
  OnAccept = Answer,
  EditBoxOnEnterPressed = function(box, data)
    local popup = box:GetParent()
    Answer(popup, data)
    popup:Hide()
  end,
  EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

-- Asks for a line of text, starting from initial; onAccept(text) gets it trimmed, never empty
local function Prompt(question, initial, onAccept)
  StaticPopup_Show("MARKETWALL_PROMPT", question, nil, { initial = initial, onAccept = onAccept })
end

StaticPopupDialogs["MARKETWALL_CONFIRM"] = {
  text = "%s",
  button2 = CANCEL,
  OnAccept = function(_, data) data.onAccept() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

-- Asks before something that cannot be undone: the question, a grey line on what it means, and
-- an accept button named for the action. onAccept() runs only on that button.
local function Confirm(question, detail, accept, onAccept)
  StaticPopupDialogs.MARKETWALL_CONFIRM.button1 = accept
  StaticPopup_Show("MARKETWALL_CONFIRM", question .. "\n\n" .. GREY .. detail .. "|r", nil, { onAccept = onAccept })
end

-------------------------------------------------------------------------------
-- Dropdown button and placeholder text
-------------------------------------------------------------------------------

-- A button that reads as a dropdown: a flat box, its text on the left, an arrow on the right.
-- Set its OnClick to show a menu; dropdown:SetLabel(text) sets the text.
local function MakeDropdown(parent, width)
  local dropdown = CreateFrame("Button", nil, parent)
  dropdown:SetSize(width, 22)
  Fill(dropdown, C.page)
  Border(dropdown, C.border)
  Fill(dropdown, C.hover, "HIGHLIGHT")
  local arrow = dropdown:CreateTexture(nil, "ARTWORK")
  arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  arrow:SetVertexColor(C.muted[1], C.muted[2], C.muted[3])
  arrow:SetSize(12, 12)
  arrow:SetPoint("RIGHT", -6, -2)
  dropdown.text = MakeText(dropdown, "GameFontHighlightSmall")
  dropdown.text:SetPoint("LEFT", 8, 0)
  dropdown.text:SetPoint("RIGHT", arrow, "LEFT", -2, 0)
  dropdown.text:SetWordWrap(false)
  function dropdown:SetLabel(text) self.text:SetText(text) end
  return dropdown
end

-- Grey text inside an empty edit box, saying what to type; it hides while the box has focus or text
local function SetPlaceholder(box, text)
  local placeholder = MakeText(box, "GameFontDisableSmall")
  placeholder:SetPoint("LEFT", 6, 0)   -- where MakeEdit's text starts
  placeholder:SetPoint("RIGHT", -4, 0)
  placeholder:SetWordWrap(false)
  placeholder:SetText(text)
  local function Update() placeholder:SetShown(box:GetText() == "" and not box:HasFocus()) end
  box:HookScript("OnTextChanged", Update)
  box:HookScript("OnEditFocusGained", Update)
  box:HookScript("OnEditFocusLost", Update)
  Update()
end

-------------------------------------------------------------------------------
-- Generic list: sortable headers with hover help, icon per row
-------------------------------------------------------------------------------

-- Text, then a suffix that always stays visible: the text loses characters from its end, behind
-- an ellipsis, until both fit the cell. Keeps a colour code wrapped around the text.
local function FitText(cell, text, suffix)
  local color, plain = text:match("^(|c%x%x%x%x%x%x%x%x)(.*)|r$")
  plain = plain or text
  local function Show(shown)
    cell:SetText((color and color .. shown .. "|r" or shown) .. suffix)
  end
  Show(plain)
  local limit = cell:GetWidth()
  while plain ~= "" and cell:GetStringWidth() > limit do
    plain = plain:gsub("[\1-\127\192-\255][\128-\191]*$", "")   -- one whole UTF-8 character
    Show(plain .. "…")
  end
end
-- A cell's text: a money column's copper as short money, its coins faded in a grey column, and
-- a dash for a missing amount
local function CellText(col, value)
  if not col.money or type(value) == "string" then return value or "" end
  return col.grey and ns.MoneyShortFaded(value) or ns.MoneyShort(value)
end
ui.CellText = CellText   -- for specs

-- A cell's text in its column's colour: green for the answer column, grey for supporting
-- numbers, white otherwise. Text that brings its own colour keeps it.
local function ColumnColor(col, text)
  if text == "" or text:find("^|c") then return text end
  if col.answer then return GAIN .. text .. "|r" end
  if col.grey then return GREY .. text .. "|r" end
  return text
end

-- A thin scrollbar just outside a list's right edge, top below the list's top (22, under its
-- column titles, by default), so it never covers the last column; a list needs SCROLLBAR_W of
-- room to its right. Dragging it sets list.offset and calls list:Refresh(); the mouse wheel
-- still scrolls too. The list calls bar:Sync(offset, maxOffset) as it redraws, and the bar
-- shows only while there is more to scroll.
local SCROLLBAR_W = 8
local function CreateScrollBar(list, top)
  local bar = CreateFrame("Slider", nil, list)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(SCROLLBAR_W)
  bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 0, -(top or 22))
  bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT")
  bar:SetValueStep(1)
  bar:SetObeyStepOnDrag(true)
  Fill(bar, C.line)
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  SetColor(thumb, C.border)
  thumb:SetSize(SCROLLBAR_W, 28)
  bar:SetThumbTexture(thumb)
  bar:SetScript("OnValueChanged", function(_, value)
    if list.syncingBar then return end   -- the list moving the bar, not the player
    local offset = math.floor(value + 0.5)
    if offset ~= list.offset then
      list.offset = offset
      list:Refresh()
    end
  end)
  function bar.Sync(self, offset, maxOffset)
    self:SetShown(maxOffset > 0)
    if maxOffset <= 0 then return end
    -- a shrinking range clamps the bar's old value; that must not move the list
    list.syncingBar = true
    self:SetMinMaxValues(0, maxOffset)
    self:SetValue(offset)
    list.syncingBar = false
  end
  bar:Hide()
  return bar
end

-- The sorted column's gold marker
local SORT_DOWN = "|TInterface\\Buttons\\Arrow-Down-Up:10:10:0:-1:16:16:0:16:0:16:255:194:77|t"
local SORT_UP = "|TInterface\\Buttons\\Arrow-Up-Up:10:10:0:1:16:16:0:16:0:16:255:194:77|t"
local CLEAR = { 0, 0, 0, 0 }

local function CreateList(parent, rows)
  local size = rows or ROWS
  local list = CreateFrame("Frame", nil, parent)
  list.headers, list.rows, list.data, list.offset = {}, {}, {}, 0
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta)
    local maxOffset = math.max(0, #self.data - size)
    self.offset = math.max(0, math.min(maxOffset, self.offset - delta * 3))
    self:Refresh()
  end)
  list.scrollBar = CreateScrollBar(list)
  -- the column titles' darker bar, with a line under it
  list.headerBar = CreateFrame("Frame", nil, list)
  list.headerBar:SetPoint("TOPLEFT")
  list.headerBar:SetPoint("TOPRIGHT")
  list.headerBar:SetHeight(22)
  Fill(list.headerBar, C.bar)
  Edge(list.headerBar, "BOTTOM")
  for i = 1, size do
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -22 - (i - 1) * ROW_H)
    row:SetPoint("RIGHT")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    Edge(row, "BOTTOM", C.rowLine)
    row.bar = row:CreateTexture(nil, "BORDER")   -- an entry's share, as a bar from the left
    row.bar:SetPoint("TOPLEFT")
    row.bar:SetPoint("BOTTOMLEFT")
    row.bar:SetColorTexture(0.96, 0.77, 0.09, 0.18)
    Fill(row, C.hover, "HIGHLIGHT")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 8, 0)
    row.cells, row.hits = {}, {}
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
      local handler = button == "RightButton" and list.onRightClick or list.onClick
      if self.entry and handler then handler(self.entry) end
    end)
    row:SetScript("OnEnter", function(self)
      if self.entry and self.entry.id and GameTooltip and GameTooltip.SetItemByID then
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT")
        ns.SetTooltipItem(GameTooltip, self.entry.id)
        if self.entry.itemTip then GameTooltip:AddLine(self.entry.itemTip, 1, 0.69, 0.34, true) end
        GameTooltip:Show()
      elseif self.entry and self.entry.tip then
        ShowTip(self, self.entry.tip)
      end
    end)
    row:SetScript("OnLeave", HideTip)
    list.rows[i] = row
  end
  list.count = MakeText(list, "GameFontDisableSmall", "RIGHT")
  list.count:SetPoint("TOPRIGHT", list, "BOTTOMRIGHT", -8, -2)
  -- an empty list hides its column titles and shows this, about mid-height
  list.empty = MakeText(list, "GameFontDisable", "CENTER")
  list.empty:SetPoint("TOP", 0, -math.floor(size * ROW_H * 0.4))
  list.empty:SetWidth(560)
  list.empty:SetSpacing(4)

  local function Header(c)
    local header = list.headers[c]
    if header then return header end
    header = CreateFrame("Button", nil, list.headerBar)
    header:SetHeight(18)
    header.label = ColorText(header, "GameFontHighlightSmall", C.dim)
    header.label:SetAllPoints()
    header.index = c
    header:SetScript("OnClick", function(self)
      if list.onHeader then list.onHeader(self.index) end
    end)
    header:SetScript("OnEnter", function(self)
      if self.tip then ShowTip(self, self.title, self.tip, "Click to sort. Click again to reverse.") end
    end)
    header:SetScript("OnLeave", HideTip)
    list.headers[c] = header
    return header
  end

  -- A cell's hover text: a money cell's exact amount when the cell rounds it, then the row's
  -- own text for the cell from entry.cellTips
  local function CellTip(entry, c)
    local tip = entry.cellTips and entry.cellTips[c]
    local copper = list.columns[c].money and type(entry.cells[c]) == "number" and entry.cells[c]
    if copper and ns.Money(copper) ~= ns.MoneyShort(copper) then
      tip = tip and (ns.Money(copper) .. "\n" .. tip) or ns.Money(copper)
    end
    return tip
  end

  -- A hover area over one row's cell, for columns marked cellTip or money. Clicks pass through
  -- to the row; with nothing to say about the cell, the row's own hover shows.
  local function CellHit(row, c)
    local hit = row.hits[c]
    if hit then return hit end
    hit = CreateFrame("Frame", nil, row)
    hit:SetMouseMotionEnabled(true)
    hit:SetMouseClickEnabled(false)
    hit:SetScript("OnEnter", function(self)
      local tip = row.entry and CellTip(row.entry, c)
      if tip then ShowTip(self, self.title, tip) else row:GetScript("OnEnter")(row) end
    end)
    hit:SetScript("OnLeave", HideTip)
    row.hits[c] = hit
    return hit
  end

  -- columns: { {title, width, justify, tip, cellTip = true?, money = true?, answer = true?,
  -- grey = true?}, ... }   sortCol/sortDesc mark the active sort. A money column's cells hold
  -- copper, shown in the compact form, or nil for a dash, or text to show as it is. The answer
  -- column, one per table, is green and a size larger; grey columns hold supporting numbers.
  -- Laid out again only when the columns or the sort change, not on every redraw.
  local laidOut = {}
  function list:SetColumns(columns, sortCol, sortDesc)
    if laidOut[1] == columns and laidOut[2] == sortCol and laidOut[3] == sortDesc then return end
    laidOut = { columns, sortCol, sortDesc }
    self.columns = columns
    local x = 8
    for c = 1, math.max(#columns, #self.headers) do
      local col = columns[c]
      local header = Header(c)
      local cellX = (c == 1) and (x + 22) or x
      for i = 1, size do
        local row = self.rows[i]
        if not row.cells[c] then row.cells[c] = MakeText(row, "GameFontHighlightSmall") end
        local cell = row.cells[c]
        cell.shownText = false   -- a new width or font fits its text again
        if col then
          cell:ClearAllPoints()
          cell:SetPoint("LEFT", row, "LEFT", cellX, 0)
          cell:SetWidth(col[2] - 8 - (cellX - x))
          cell:SetJustifyH(col[3] or "LEFT")
          cell:SetFontObject(col.answer and "GameFontHighlight" or "GameFontHighlightSmall")
          cell:SetWordWrap(false)
          cell:Show()
        else
          cell:Hide()
        end
        if col and (col.cellTip or col.money) then
          local hit = CellHit(row, c)
          hit:ClearAllPoints()
          hit:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
          hit:SetSize(col[2], ROW_H)
          hit.title = col[1]
          hit:Show()
        elseif row.hits[c] then
          row.hits[c]:Hide()
        end
      end
      if col then
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", self, "TOPLEFT", x, -2)
        header:SetWidth(col[2] - 8)
        header.label:SetJustifyH(col[3] or "LEFT")
        local arrow = ""
        if sortCol == c then arrow = " " .. (sortDesc and SORT_DOWN or SORT_UP) end
        header.label:SetText(col[1] .. arrow)
        header.title, header.tip = col[1], col[4]
        header:Show()
        x = x + col[2]
      else
        header:Hide()
      end
    end
  end

  function list:SetData(data, emptyText)
    self.data = data
    self.emptyText = emptyText
    local maxOffset = math.max(0, #data - size)
    if self.offset > maxOffset then self.offset = maxOffset end
    self:Refresh()
  end

  -- The game lays text out again on every SetText, so a redraw sets only the cells that changed
  local function ShowCell(cell, text, suffix)
    if cell.shownText == text and cell.shownSuffix == (suffix or false) then return end
    cell.shownText, cell.shownSuffix = text, suffix or false
    if suffix then FitText(cell, text, suffix) else cell:SetText(text) end
  end

  function list:Refresh()
    local data = self.data
    for i = 1, size do
      local row = self.rows[i]
      local entry = data[i + self.offset]
      row.entry = entry
      if entry then
        for c = 1, #self.columns do
          local text = ColumnColor(self.columns[c], CellText(self.columns[c], entry.cells[c]))
          ShowCell(row.cells[c], text, entry.suffixes and entry.suffixes[c])
        end
        local icon = entry.id and ns.Icon(entry.id) or false
        if row.shownIcon ~= icon then
          row.shownIcon = icon
          row.icon:SetTexture(icon or nil)
        end
        row:SetAlpha(entry.dim and 0.45 or 1)
        row.bar:SetShown(entry.bar ~= nil)
        if entry.bar then row.bar:SetWidth(math.max(1, entry.bar * self:GetWidth())) end
        -- entry.selected paints the row gold, entry.buyLevel green, entry.tint any colour
        SetColor(row.bg, (entry.selected and C.selected) or (entry.buyLevel and C.buy) or entry.tint or CLEAR)
        row:Show()
      else
        row:Hide()
      end
    end
    self.headerBar:SetShown(#data > 0)
    for c, header in ipairs(self.headers) do header:SetShown(#data > 0 and self.columns[c] ~= nil) end
    self.empty:SetText(#data == 0 and self.emptyText or "")
    self.empty:SetShown(#data == 0)
    -- a list longer than it shows says which rows are on screen, "1–16 of 105", and scrolls
    local scrolls = #data > size
    self.count:SetText(scrolls and string.format("%d–%d of %d", self.offset + 1, self.offset + size, #data) or "")
    self.scrollBar:Sync(self.offset, #data - size)
  end
  return list
end

-------------------------------------------------------------------------------
-- Columns and view data. Each entry carries raw values in entry.sort for header sorting.
-------------------------------------------------------------------------------
local WALL_TIP = "The item's real price: the lowest price level that has meaningful supply behind it. A few stray cheap units do not move it."
-- An Item column's hover says a low-data item ends its name with an orange " · N d".
-- cellTip: rows carry a hover text for this column's cells in entry.cellTips.
local LOW_DATA_TIP = "An orange \" · N d\" after a name: only N days of data, fewer than the \"Days before data is reliable\" setting, so the normal price may be off."
local WATCH_COLUMNS = {
  { "Item", 152, nil, "Items you are tracking. Click a row for its chart and live listings. " .. LOW_DATA_TIP },
  { "Wall", 80, "RIGHT", WALL_TIP, money = true },
  { "Lowest", 80, "RIGHT", "The single cheapest listing right now, even if it is only one unit.", money = true, grey = true },
  { "Normal range", 150, "RIGHT", "Where the wall price usually sits: the middle half of its daily history. On an item's first day, today's wall. Hover a cell for the exact range and the item's days of data.", cellTip = true, grey = true },
  { "Buy below", 80, "RIGHT", "Your buy threshold. Units listed under this price count as deals. Set it on the item's page.", money = true },
  { "Sell at", 80, "RIGHT", "Your target resale price. The row says Sell when the wall price reaches it.", money = true },
  { "Under buy", 70, "RIGHT", "How many units are listed under your buy price as of the last scan." },
  { "Status", 85, "RIGHT", "Buy: units are under your buy price. Sell: the wall reached your sell price. Old: the price has not been scanned recently, with its age. A dash: nothing to do.", answer = true },
}
local SNIPE_COLUMNS = {
  { "Item", 220, nil, "Items with listings priced under their wall. Click a row to load live listings before buying. " .. LOW_DATA_TIP },
  { "Cheapest", 90, "RIGHT", "The lowest listing found in the scan.", money = true },
  { "Units", 55, "RIGHT", "Units listed under the wall that would still profit after the auction house cut." },
  { "Cost", 95, "RIGHT", "What it costs to buy all of those units.", money = true, grey = true },
  { "Sells at (wall)", 110, "RIGHT", WALL_TIP, money = true, grey = true },
  { "Profit", 110, "RIGHT", "Expected profit if you resell at the normal price, after the auction house cut. Uses the lower of today's wall and the historical median.", money = true, answer = true },
  { "Under normal", 100, "RIGHT", "How far the average cost of those units is below the normal price." },
}
local DIP_COLUMNS = {
  { "Item", 260, nil, "Items whose wall price dropped suddenly compared with their own history. " .. LOW_DATA_TIP },
  { "Wall now", 95, "RIGHT", WALL_TIP, money = true },
  { "Normal", 95, "RIGHT", "The median wall price over the history window.", money = true, grey = true },
  { "Under by", 80, "RIGHT", "How far today's wall is below the normal price." },
  { "Supply", 80, "RIGHT", "Total units listed. More supply means the dip is real, not one seller.", grey = true },
  { "Profit each", 110, "RIGHT", "Expected profit per unit if the price returns to normal, after the auction house cut.", money = true, answer = true },
}
local DISENCHANT_COLUMNS = {
  { "Item", 220, nil, "Weapons and armor, uncommon or better, listed under what disenchanting them is worth. Click a row to load live listings before buying." },
  { "Price", 90, "RIGHT", "The cheapest buyout found in the scan.", money = true },
  { "Net DE value", 130, "RIGHT", "Expected value of the materials from one disenchant, at their wall prices, after the auction house cut and the deposit to list each material, as the item tooltip's Disenchant (net) shows it.", money = true, grey = true },
  { "Profit", 100, "RIGHT", "Net disenchant value minus the price.", money = true, answer = true },
  { "Profit %", 80, "RIGHT", "Profit as a share of the price." },
  { "Odds from", 150, nil, "Where the material odds come from: the Classic table or a Forever estimate, blended with your own disenchants (recorded by MarketWall) as they add up. \"Table + 34 yours\" is the Classic table and your 34 disenchants; hover a cell for its full source.", cellTip = true, grey = true },
}
local COLUMNS = { watch = WATCH_COLUMNS, snipes = SNIPE_COLUMNS, dips = DIP_COLUMNS, disenchant = DISENCHANT_COLUMNS }
ui.COLUMNS = COLUMNS   -- for specs

-- The Status answer: green Buy and Sell, a grey dash when there is nothing to do
local STATUS_TEXT = {
  buy = GAIN .. "Buy|r", sell = GAIN .. "Sell|r", normal = GREY .. "-|r", nodata = GREY .. "Not scanned|r",
}
local STATUS_ORDER = { buy = 1, sell = 2, normal = 3, old = 4, nodata = 5 }

local function WatchData()
  local r = ns.R()
  local data = {}
  local staleAfter = ns.Cfg("staleMinutes") * 60
  for id, entry in pairs(r.watch) do
    local cur = entry.cur or {}
    local stats = ns.StatsFor(id)
    local status = ns.WatchStatus(id)
    local statusText = STATUS_TEXT[status]
    local stale = status ~= "nodata" and cur.t and (time() - cur.t > staleAfter)
    if stale then
      status = "old"
      statusText = WARN .. "Old · " .. ShortAge(cur.t) .. "|r"
    end
    local range, exactRange = "building", nil
    if stats.n > 0 then
      range = ns.MoneyShortFaded(stats.p25) .. " – " .. ns.MoneyShortFaded(stats.p75)
      exactRange = ns.Money(stats.p25) .. " to " .. ns.Money(stats.p75)
    end
    local under = cur.under and tostring(cur.under) or "-"
    if under == "0" or under == "-" then under = GREY .. under .. "|r" end
    local name = ns.Name(id)
    local days = ns.DaysOfData(id)
    data[#data + 1] = {
      id = id, status = status, name = name, tint = status == "buy" and C.buy or nil, dim = stale,
      cells = { ns.ColorName(id), cur.w, cur.m, range, entry.buy, entry.sell, under, statusText },
      sort = { name, cur.w, cur.m, stats.n > 0 and stats.p25 or nil, entry.buy, entry.sell, cur.under, -STATUS_ORDER[status] },
      suffixes = { ns.DataSuffix(days) }, itemTip = ns.LowDataTip(days),
      cellTips = { [4] = exactRange and (exactRange .. "\n" .. ns.DataBadgeTip(days)) or ns.DataBadgeTip(days) },
    }
  end
  table.sort(data, function(a, b)
    if STATUS_ORDER[a.status] ~= STATUS_ORDER[b.status] then return STATUS_ORDER[a.status] < STATUS_ORDER[b.status] end
    return a.name < b.name
  end)
  return data
end
ui.WatchData = WatchData   -- for specs

-- The lists show the last full scan's candidates that pass the thresholds as they are now
local function SnipeData()
  local data = {}
  for i, s in ipairs(ns.PassingSnipes()) do
    data[i] = { id = s.id,
      cells = { ns.ColorName(s.id), s.min, tostring(s.units), s.cost, s.wall, s.profit, Pct(s.discount) },
      sort = { ns.Name(s.id), s.min, s.units, s.cost, s.wall, s.profit, s.discount },
      suffixes = { ns.DataSuffix(s.days) }, itemTip = ns.LowDataTip(s.days),
    }
  end
  return data
end
ui.SnipeData = SnipeData   -- for specs

local function DipData()
  local data = {}
  for i, d in ipairs(ns.PassingDips()) do
    data[i] = { id = d.id,
      cells = { ns.ColorName(d.id), d.wall, d.median, Pct(d.under), tostring(d.total), d.profit },
      sort = { ns.Name(d.id), d.wall, d.median, d.under, d.total, d.profit },
      suffixes = { ns.DataSuffix(d.days) }, itemTip = ns.LowDataTip(d.days),
    }
  end
  return data
end
ui.DipData = DipData   -- for specs

-- The Odds from cell's short form of a blended source, which the column is too narrow for:
-- "Classic table + your 34 disenchants" is "Table + 34 yours"
local function ShortOdds(source)
  local prior, n = source:match("^(.-) %+ your (%d+) disenchants?$")
  if not prior then return source end
  return (prior == "Classic table" and "Table" or "Estimate") .. " + " .. n .. " yours"
end
ui.ShortOdds = ShortOdds   -- for specs

-- Deals that pass the thresholds and this character can disenchant, or all that pass when the
-- box is ticked or the skill is unknown. Also returns the skill, how many passing deals it hides
-- and how many of the scan's deals it lets the thresholds show.
local function DisenchantData()
  local skill = ns.EnchantingSkill()
  local showAll = ns.Cfg("disenchantShowAll") or skill == nil
  local data, hidden, showable = {}, 0, 0
  for _, d in ipairs(ns.DisenchantDeals()) do
    local withinSkill = showAll or d.skill <= skill
    local passes = ns.PassesDisenchant(d)
    if withinSkill then showable = showable + 1 end
    if passes and withinSkill then
      data[#data + 1] = { id = d.id,
        cells = { ns.ColorName(d.id), d.price, d.value, d.profit, Pct(d.pct), ShortOdds(d.odds) },
        cellTips = { [6] = d.odds },
        sort = { ns.Name(d.id), d.price, d.value, d.profit, d.pct, d.odds },
      }
    elseif passes then
      hidden = hidden + 1
    end
  end
  return data, skill, hidden, showable
end
ui.DisenchantData = DisenchantData   -- for specs

local function ApplySort(view, data)
  local sort = ui.sort[view]
  if not sort then return end
  local col, desc = sort.col, sort.desc
  table.sort(data, function(a, b)
    local x, y = a.sort[col], b.sort[col]
    if x == y then return a.sort[1] < b.sort[1] end
    if x == nil then return false end   -- rows without a value always go last
    if y == nil then return true end
    if desc then return x > y end
    return x < y
  end)
end

local function HeaderClicked(col)
  local view = ui.view
  local sort = ui.sort[view]
  if sort and sort.col == col then
    sort.desc = not sort.desc
  else
    -- names start A to Z, numbers start biggest first
    ui.sort[view] = { col = col, desc = (col ~= 1) }
  end
  ui.list.offset = 0
  ns.RefreshUI()
end

-------------------------------------------------------------------------------
-- Chart
-------------------------------------------------------------------------------
local function CreateChart(parent)
  local chart = CreateFrame("Frame", nil, parent)
  chart:SetSize(470, 190)
  local bg = chart:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.35)
  chart.band = chart:CreateTexture(nil, "BORDER")
  chart.band:SetColorTexture(0.96, 0.77, 0.09, 0.13)
  chart.lines, chart.bars, chart.used, chart.usedBars = {}, {}, 0, 0
  chart.yLabels = { MakeText(chart, "GameFontDisableSmall", "RIGHT"), MakeText(chart, "GameFontDisableSmall", "RIGHT"), MakeText(chart, "GameFontDisableSmall", "RIGHT") }
  chart.yLabels[1]:SetPoint("TOPRIGHT", chart, "TOPLEFT", -4, 0)
  chart.yLabels[2]:SetPoint("RIGHT", chart, "LEFT", -4, 0)
  chart.yLabels[3]:SetPoint("BOTTOMRIGHT", chart, "BOTTOMLEFT", -4, 0)
  chart.xFirst = MakeText(chart, "GameFontDisableSmall", "LEFT")
  chart.xFirst:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -3)
  chart.xLast = MakeText(chart, "GameFontDisableSmall", "RIGHT")
  chart.xLast:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, -3)
  chart.note = MakeText(chart, "GameFontDisable", "CENTER")
  chart.note:SetPoint("CENTER")
  chart.legend = MakeText(chart, "GameFontDisableSmall", "LEFT")
  chart.legend:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", -50, -17)
  chart.legend:SetWidth(540)

  local function Line(x1, y1, x2, y2, r, g, b, a, thickness)
    chart.used = chart.used + 1
    local line = chart.lines[chart.used]
    if not line then
      line = chart:CreateLine(nil, "ARTWORK")
      chart.lines[chart.used] = line
    end
    line:SetColorTexture(r, g, b, a)
    line:SetThickness(thickness)
    line:SetStartPoint("BOTTOMLEFT", chart, x1, y1)
    line:SetEndPoint("BOTTOMLEFT", chart, x2, y2)
    line:Show()
  end

  function chart:Draw(series, buy, sell, stats)
    for i = 1, #self.lines do self.lines[i]:Hide() end
    for i = 1, #self.bars do self.bars[i]:Hide() end
    self.used, self.usedBars = 0, 0
    self.band:Hide()
    local width, height = self:GetWidth(), self:GetHeight()
    if #series == 0 then
      self.note:SetText("No history yet. Scan this item to start recording.")
      self.note:Show()
      for i = 1, 3 do self.yLabels[i]:SetText("") end
      self.xFirst:SetText("") self.xLast:SetText("") self.legend:SetText("")
      return
    end
    self.note:Hide()

    local lo, hi, maxQ = math.huge, -math.huge, 0
    local function span(v) if v then if v < lo then lo = v end if v > hi then hi = v end end end
    for i = 1, #series do
      span(series[i].w)
      if series[i].q and series[i].q > maxQ then maxQ = series[i].q end
    end
    span(buy) span(sell)
    if stats and stats.n > 0 then span(stats.p25) span(stats.p75) end
    local pad = math.max((hi - lo) * 0.12, hi * 0.03, 1)
    lo, hi = math.max(0, lo - pad), hi + pad
    local function Y(v) return math.max(0, math.min(height, (v - lo) / (hi - lo) * height)) end

    local t0, t1 = math.huge, -math.huge
    for i = 1, #series do if series[i].t < t0 then t0 = series[i].t end if series[i].t > t1 then t1 = series[i].t end end
    local function X(t) if t1 <= t0 then return width / 2 end return (t - t0) / (t1 - t0) * width end

    -- supply bars along the bottom
    if maxQ > 0 then
      local barWidth = math.max(2, math.min(14, width / #series * 0.6))
      for i = 1, #series do
        local q = series[i].q
        if q and q > 0 then
          self.usedBars = self.usedBars + 1
          local bar = self.bars[self.usedBars]
          if not bar then
            bar = self:CreateTexture(nil, "BORDER")
            bar:SetColorTexture(0.6, 0.65, 0.65, 0.22)
            self.bars[self.usedBars] = bar
          end
          bar:ClearAllPoints()
          bar:SetPoint("BOTTOM", self, "BOTTOMLEFT", math.max(barWidth / 2, math.min(width - barWidth / 2, X(series[i].t))), 0)
          bar:SetSize(barWidth, math.max(1, q / maxQ * height * 0.28))
          bar:Show()
        end
      end
    end

    if stats and stats.n > 0 then
      self.band:ClearAllPoints()
      self.band:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, Y(stats.p25))
      self.band:SetPoint("TOPRIGHT", self, "BOTTOMRIGHT", 0, Y(stats.p75))
      self.band:Show()
      Line(0, Y(stats.median), width, Y(stats.median), 0.96, 0.77, 0.09, 0.6, 1)
    end
    if buy then Line(0, Y(buy), width, Y(buy), 0.49, 0.75, 1, 0.9, 1) end
    if sell then Line(0, Y(sell), width, Y(sell), 0.31, 0.76, 0.42, 0.9, 1) end

    if #series == 1 then
      local x = math.max(6, math.min(width - 6, X(series[1].t)))
      Line(x - 6, Y(series[1].w), x + 6, Y(series[1].w), 1, 1, 1, 1, 3)
    else
      for i = 2, #series do
        Line(X(series[i - 1].t), Y(series[i - 1].w), X(series[i].t), Y(series[i].w), 1, 1, 1, 1, 2)
      end
    end

    self.yLabels[1]:SetText(ns.MoneyShort(hi))
    self.yLabels[2]:SetText(ns.MoneyShort((hi + lo) / 2))
    self.yLabels[3]:SetText(ns.MoneyShort(lo))
    self.xFirst:SetText(date("%b %d %H:%M", t0))
    self.xLast:SetText(date("%b %d %H:%M", t1))
    local legend = "White: wall price   " .. BUY .. "Blue: buy below|r   " .. GAIN .. "Green: sell at|r   " .. LABEL .. "Gold band: normal range|r   Bars: supply"
    self.legend:SetText(legend)
  end
  return chart
end
ns.widgets = {
  MakeButton = MakeButton, MakeText = MakeText, MakeEdit = MakeEdit, ShowTip = ShowTip, HideTip = HideTip,
  OnLinkInsert = OnLinkInsert, CreateList = CreateList, ShortAge = ShortAge, MakeTabRow = MakeTabRow, SelectTab = SelectTab, MakeSwitch = MakeSwitch, FitText = FitText, CreateChart = CreateChart, ShowMenu = ShowMenu, Prompt = Prompt, Confirm = Confirm,
  MakeDropdown = MakeDropdown, SetPlaceholder = SetPlaceholder, ListHeight = function(rows) return 22 + rows * ROW_H end,
  SetColor = SetColor, Fill = Fill, Border = Border, Edge = Edge, ColorText = ColorText, MakeToggle = MakeToggle,
  PanelTitle = PanelTitle, TitleBar = TitleBar, FootBar = FootBar, TITLE_BAR_H = TITLE_BAR_H, SCROLLBAR_W = SCROLLBAR_W,
  CreateScrollBar = CreateScrollBar,
}

-------------------------------------------------------------------------------
-- Item page
-- Title bar: back to the page it came from, the item, its wall, median and how many you have,
-- and at the right Refresh, the watch button and Sell.
-- Left: the price history chart with its stats line, your limits, then the item's notes.
-- Right: the price levels listed now, and along the bottom what is under your buy price with
-- the gold Buy all button.
-------------------------------------------------------------------------------
local ITEM_LEFT_W = 470
local ITEM_TITLE_Y, ITEM_VIEW_TOP, ITEM_CHART_H = -8, -24, 200
local ITEM_LIMITS_TOP = ITEM_VIEW_TOP - ITEM_CHART_H - 30   -- under the chart's stats line
local ITEM_LEVEL_ROWS = 21   -- the rows fill the panel above its foot
local BACK_W = 90

local function Limits(id)
  local entry = ns.R().watch[id]
  if entry then return entry end
  local l = ui.limits[id]
  if not l then
    l = {}
    local held = ns.ladders[id]
    local wall
    if held then wall = W.Compute(held.ladder, held.total, ns.Cfg("wallShare"), ns.Cfg("wallMinUnits")) end
    l.buy, l.sell = W.Suggest(wall, ns.StatsFor(id), ns.Cfg("ahCut"))
    if l.buy then ui.limits[id] = l end
  end
  return l
end

-- The back button: "< Snipes", naming the page by its rail entry
function ui.BackLabel(view)
  local rail = { ns.Window.RAIL_BOTTOM }
  for _, group in ipairs(ns.Window.RAIL) do
    for _, entry in ipairs(group.pages) do rail[#rail + 1] = entry end
  end
  for _, entry in ipairs(rail) do
    if entry.key == view then return "< " .. entry.label end
  end
end

-- The title bar's sub line: "Wall 71s · median 69s · you have 40"
function ui.ItemSubLine(wall, stats, have)
  local parts = { wall and ("Wall " .. ns.Money(wall)) or "No wall" }
  if stats.n > 0 then parts[#parts + 1] = "median " .. ns.Money(stats.median) end
  parts[#parts + 1] = "you have " .. have
  return table.concat(parts, " · ")
end

-- The listings' foot: "20 units under your buy price · 7g 62s", or why there is no count
function ui.UnderBuyLine(held, buy)
  if not held then return "" end
  if held.kind == "scan" then return GREY .. "From the last full scan. Refresh first.|r" end
  if not buy then return "" end
  local units, cost = W.UnitsUnder(held.ladder, buy)
  if units == 0 then return "Nothing is listed under your buy price." end
  return string.format("%d unit%s under your buy price · %s", units, units == 1 and "" or "s", ns.Money(cost))
end

local function RefreshItem()
  local page, id = ui.item, ui.itemID
  if not id then return end
  local held = ns.ladders[id]
  local limits = Limits(id)
  local stats = ns.StatsFor(id)
  local cut = ns.Cfg("ahCut")
  local watched = ns.IsWatched(id)

  page.icon:SetTexture(ns.Icon(id))
  page.bar:FitTitle(ns.ColorName(id), page.icon, page.refresh, 16)   -- a long name ends before Refresh
  page.back:SetText(ui.BackLabel(ui.lastList or "watch"))
  page.watch:SetText(watched and "Stop watching" or "Add to watchlist")
  page.buyButton:SetEnabled(ns.CanTrade())
  page.refresh:SetEnabled(ns.CanTrade())
  if not page.buy:HasFocus() then page.buy:SetText(limits.buy and ns.MoneyText(limits.buy) or "") end
  if not page.sell:HasFocus() then page.sell:SetText(limits.sell and ns.MoneyText(limits.sell) or "") end

  local wall
  if held and held.total > 0 then
    wall = W.Compute(held.ladder, held.total, ns.Cfg("wallShare"), ns.Cfg("wallMinUnits"))
  end
  page.bar.sub:SetText(ui.ItemSubLine(wall, stats, ns.Shopping.Have(id)))

  -- listings: the levels under your buy price in green, with the wall's and bait's notes
  local rows = ns.SellPricing.ListingRows(held and held.ladder, wall, ns.R().bait[id])
  for _, row in ipairs(rows) do row.buyLevel = limits.buy and row.price < limits.buy end
  page.levels:SetData(rows, held and "Nothing listed right now." or "Not scanned yet. Press Refresh with the auction house open.")
  page.levelsTitle:SetTitle(held and ("Listed now · " .. held.total .. " units") or "Listed now")
  page.levelsAge:SetText(held and (GREY .. (held.kind == "scan" and "full scan, " or "live, ") .. ns.Ago(held.t) .. "|r") or "")
  page.underBuy:SetText(ui.UnderBuyLine(held, limits.buy))

  -- notes
  local lines = {}
  local lowData = ns.LowDataText(ns.DaysOfData(id))
  if lowData then lines[#lines + 1] = WARN .. lowData .. "|r" end
  if stats.n > 0 then
    lines[#lines + 1] = string.format("Normal: median %s, range %s to %s, from %d %s", ns.Money(stats.median), ns.Money(stats.p25), ns.Money(stats.p75), stats.n, stats.n == 1 and "day" or "days")
  else
    lines[#lines + 1] = GREY .. "No normal range yet: no scans in the history window.|r"
  end
  if held and limits.buy and held.kind ~= "scan" then
    local units, cost = W.UnitsUnder(held.ladder, limits.buy)
    if units > 0 then
      local text = "Under your buy price: break-even resale " .. ns.Money(math.ceil(cost / units / (1 - cut)))
      if limits.sell then
        text = text .. string.format("    Profit at sell price %s", ns.Money(units * limits.sell * (1 - cut) - cost))
      end
      lines[#lines + 1] = text
    end
  end
  local pos = ns.R().pos[id]
  if pos and pos.qty > 0 then
    local each = pos.cost / pos.qty
    lines[#lines + 1] = string.format("Bought through this addon: %d units at about %s each. Break-even resale %s.", pos.qty, ns.Money(each), ns.Money(math.ceil(each / (1 - cut))))
  end
  if limits.buy and limits.sell and limits.sell * (1 - cut) <= limits.buy then
    lines[#lines + 1] = WARN .. "Warning: selling at that price loses money after the " .. Pct(cut) .. " cut.|r"
  end
  -- day/night and day-of-week pattern
  local cycle = ns.Cycle(id)
  local function Cell(label, g)
    if not g or g.n < 3 then return GREY .. label .. " n/a|r" end
    local diff = ns.Round((g.r - 1) * 100)
    local color = diff <= -2 and BUY or ns.COLOR.VALUE
    return string.format("%s%s %+d%%|r", color, label, diff)
  end
  local parts = {}
  for i = 1, 4 do parts[i] = Cell(ns.PART_NAMES[i], cycle.parts[i]) end
  lines[#lines + 1] = "By time of day:  " .. table.concat(parts, "   ")
  lines[#lines + 1] = "By day:  " .. Cell("Weekdays", cycle.weekday) .. "   " .. Cell("Weekends", cycle.weekend)
    .. GREY .. "    (needs 3 scans per slot; blue is cheaper than normal)|r"
  page.facts:SetText(table.concat(lines, "\n"))

  page.view:SetItem(id, limits.buy, limits.sell)
end

local function SaveLimit(field, box)
  local id = ui.itemID
  if not id then return end
  local value = ns.ParseMoney(box:GetText())
  local limits = Limits(id)
  if value and value > 0 then
    limits[field] = value
    if not ns.IsWatched(id) then ui.limits[id] = limits end
    ns.RecalcWatch(id)
  end
  box:ClearFocus()
  RefreshItem()
end

local function ItemPanel(page, x, width)
  local panel = CreateFrame("Frame", nil, page)
  panel:SetPoint("TOPLEFT", x, -TITLE_BAR_H)
  panel:SetSize(width, ns.Window.PAGE_H - TITLE_BAR_H)
  return panel
end

local function ItemPanelTitle(panel, text, y)
  local title = PanelTitle(panel)
  title:SetPoint("TOPLEFT", 12, y or ITEM_TITLE_Y)
  title:SetTitle(text)
  return title
end

local function Label(parent, text)
  local label = ColorText(parent, "GameFontHighlightSmall", C.muted)
  label:SetText(text)
  return label
end

-- The price history chart with its stats line, your limits under it, then the item's notes
local function BuildItemHistory(page)
  local left = ItemPanel(page, 0, ITEM_LEFT_W)
  Edge(left, "RIGHT")
  ItemPanelTitle(left, "Price history")
  local function BesideTitle(switch) switch:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, ITEM_TITLE_Y + 4) end
  page.view = ns.PriceView.CreateView(left, {
    width = ITEM_LEFT_W - 20, chartHeight = ITEM_CHART_H, ranges = true, placeRanges = BesideTitle, statsLine = true,
  })
  page.view:SetPoint("TOPLEFT", 8, ITEM_VIEW_TOP)

  ItemPanelTitle(left, "Your limits", ITEM_LIMITS_TOP)
  local buyLabel = Label(left, "Buy below")
  buyLabel:SetPoint("TOPLEFT", 12, ITEM_LIMITS_TOP - 24)
  page.buy = MakeEdit(left, 90)
  page.buy:SetPoint("LEFT", buyLabel, "RIGHT", 8, 0)
  page.buy:SetScript("OnEnterPressed", function(self) SaveLimit("buy", self) end)
  local sellLabel = Label(left, "Sell at")
  sellLabel:SetPoint("LEFT", page.buy, "RIGHT", 20, 0)
  page.sell = MakeEdit(left, 90)
  page.sell:SetPoint("LEFT", sellLabel, "RIGHT", 8, 0)
  page.sell:SetScript("OnEnterPressed", function(self) SaveLimit("sell", self) end)
  local hint = ColorText(left, "GameFontHighlightSmall", C.faint)
  hint:SetPoint("TOPLEFT", 12, ITEM_LIMITS_TOP - 42)
  hint:SetText("Type a price like 80c or 1s 20c, then press Enter.")

  -- the chart's legend, which the view hides, heads the notes: it names the limits' lines
  local legend = page.view.chart.legend
  legend:ClearAllPoints()
  legend:SetPoint("TOPLEFT", left, "TOPLEFT", 12, ITEM_LIMITS_TOP - 64)
  legend:SetWidth(ITEM_LEFT_W - 24)
  legend:Show()
  page.facts = MakeText(left, "GameFontHighlightSmall")
  page.facts:SetPoint("TOPLEFT", legend, "BOTTOMLEFT", 0, -8)
  page.facts:SetWidth(ITEM_LEFT_W - 24)
  page.facts:SetSpacing(3)
end

-- The price levels listed now, and along the bottom what is under your buy price
local function BuildItemListings(page)
  local width = ns.Window.PAGE_W - ITEM_LEFT_W
  local right = ItemPanel(page, ITEM_LEFT_W, width)
  page.levelsTitle = ItemPanelTitle(right, "Listed now")
  page.levelsAge = MakeText(right, "GameFontHighlightSmall", "RIGHT")
  page.levelsAge:SetPoint("TOPRIGHT", -12, ITEM_TITLE_Y)

  local listWidth = width - SCROLLBAR_W
  page.levels = CreateList(right, ITEM_LEVEL_ROWS)
  page.levels:SetPoint("TOPLEFT", 0, ITEM_VIEW_TOP)
  page.levels:SetSize(listWidth, ns.widgets.ListHeight(ITEM_LEVEL_ROWS))
  page.levels:SetColumns({
    { "Price each", 96, nil, "Each price level listed right now, cheapest first. Green: under your buy price." },
    { "Units", 56, "RIGHT", "Units listed at this price." },
    { "Running total", 90, "RIGHT", "Units listed at this price or cheaper." },
    { "", listWidth - 16 - 242, "RIGHT", cellTip = true },
  })
  page.levels.empty:SetWidth(listWidth - 20)

  local foot = FootBar(right)
  page.buyButton = MakeButton(foot, "Buy all under", 96, true)   -- short, so the line beside it fits
  page.buyButton:SetPoint("RIGHT", -12, 0)
  page.buyButton:SetScript("OnClick", function()
    if ui.itemID then ns.BuyUnder(ui.itemID, Limits(ui.itemID).buy) end
  end)
  page.underBuy = ColorText(foot, "GameFontHighlightSmall", C.dim)
  page.underBuy:SetPoint("LEFT", 12, 0)
  page.underBuy:SetPoint("RIGHT", page.buyButton, "LEFT", -10, 0)
end

-- The back button, the item and its sub line, and at the right Refresh, the watch button and Sell
local function BuildItemTitleBar(page)
  local bar = TitleBar(page, "")
  page.bar = bar
  page.back = MakeButton(bar, "", BACK_W)
  page.back:SetPoint("LEFT", TITLE_PAD, 0)
  page.back:SetScript("OnClick", function() ui.Show(ui.lastList or "watch") end)
  page.icon = bar:CreateTexture(nil, "ARTWORK")
  page.icon:SetSize(22, 22)
  page.icon:SetPoint("LEFT", page.back, "RIGHT", 10, 0)
  bar.title:ClearAllPoints()
  bar.title:SetPoint("LEFT", page.icon, "RIGHT", 8, 0)

  page.sellButton = MakeButton(bar, "Sell", 60)
  bar:AddRight(page.sellButton)
  page.sellButton:SetScript("OnClick", function()
    if ui.itemID then ns.ShowSell(ui.itemID) end
  end)
  page.sellButton:SetScript("OnEnter", function(self)
    ShowTip(self, "Sell", "Opens the Sell page with this item from your bags selected.")
  end)
  page.sellButton:SetScript("OnLeave", HideTip)
  page.watch = MakeButton(bar, "Add to watchlist", 110)
  bar:AddRight(page.watch)
  page.refresh = MakeButton(bar, "Refresh", 70)
  bar:AddRight(page.refresh)
  bar.sub:SetPoint("RIGHT", page.refresh, "LEFT", -16, 0)   -- a long sub line gives way
  page.refresh:SetScript("OnClick", function()
    if ui.itemID then ns.StartWatchScan({ ui.itemID }) end
  end)
  page.watch:SetScript("OnClick", function()
    local id = ui.itemID
    if not id then return end
    if ns.IsWatched(id) then
      ns.Unwatch(id)
    else
      local typed = ui.limits[id]
      ns.Watch(id)
      local entry = ns.R().watch[id]
      if typed then
        entry.buy, entry.sell = typed.buy or entry.buy, typed.sell or entry.sell
      end
      ns.RecalcWatch(id)
    end
    RefreshItem()
  end)
end

local function BuildItemPage(parent)
  local page = CreateFrame("Frame", nil, parent)
  page:SetPoint("TOPLEFT", 0, -ns.Window.PAGE_TOP)
  page:SetPoint("BOTTOMRIGHT")
  BuildItemTitleBar(page)
  BuildItemHistory(page)
  BuildItemListings(page)
  return page
end

function ui.ShowItem(id)
  ui.itemID = id
  if ui.view ~= "item" then ui.lastList = ui.view end
  ui.Show("item")
  local held = ns.ladders[id]
  if ns.CanTrade() and not ns.scanState.running and not ns.fullScanRunning
    and (not held or held.kind == "scan" or time() - held.t > 30) then
    ns.StartWatchScan({ id })
  end
end

-------------------------------------------------------------------------------
-- Settings page
-------------------------------------------------------------------------------
-- Three-way modes as stored, shown as Auto / On / Off
local MOB_MODES = { { key = "auto", label = "Auto" }, { key = "always", label = "On" }, { key = "never", label = "Off" } }
local SALVAGER_MODES = { { key = "auto", label = "Auto" }, { key = "on", label = "On" }, { key = "off", label = "Off" } }
-- The deal thresholds filter the last full scan's list each time it is shown
local ON_LAST_SCAN = " Applies to the last full scan right away, and can also be set above its list."

-- Every setting, in named groups: one rail entry each on the Settings page (SettingsPage.lua),
-- with subtitle under the group's title. A label stays short because its group names the
-- subject; tip is the description under it, and what search reads.
local SETTING_GROUPS = {
  { title = "Prices and data", subtitle = "How MarketWall reads prices, and when it trusts its data.", settings = {
    { key = "ahCut", label = "Auction house cut", kind = "pct",
      tip = "The share of each sale the auction house keeps. Used for every profit and break-even number." },
    { key = "wallShare", label = "Wall share", kind = "pct",
      tip = "How much of an item's total supply a price level must reach, counting up from the cheapest, to be the wall. Higher ignores bigger cheap batches." },
    { key = "minHistoryDays", label = "Days before data is reliable", kind = "int", min = 1, max = ns.cfgDefaults.baselineDays + 1,
      tip = "Items with fewer days of scans than this get an orange low-data flag. It only sets the flag; nothing is hidden. 1 to " .. (ns.cfgDefaults.baselineDays + 1) .. "." },
    { key = "minSupply", label = "Minimum supply", kind = "int",
      tip = "Items with fewer units listed than this are left out of Snipes and Dips, because thin markets give unreliable prices. Tooltips and the Sell page call such a market thin but still use its price. Applies to Snipes and Dips from the last full scan right away, and can also be set above the Dips list. Thin labels elsewhere, mob values included, change at the next scan." },
  } },
  { title = "Snipes and Dips", subtitle = "Which deals the last full scan lists. Changes apply to that list right away.", settings = {
    { key = "minSnipeProfit", label = "Minimum snipe profit", kind = "money",
      tip = "Snipes with less total profit than this, after the cut, are left out." .. ON_LAST_SCAN },
    { key = "minSnipeDiscount", label = "Minimum snipe discount", kind = "pct",
      tip = "Snipe units must cost at least this much less than the normal price." .. ON_LAST_SCAN },
    { key = "dipPct", label = "Dip size", kind = "pct",
      tip = "How far below its normal price the wall must fall to count as a dip." .. ON_LAST_SCAN },
  } },
  { title = "Disenchant", subtitle = "Which disenchant deals the last full scan lists, and Salvager's bonus.", settings = {
    { key = "minDisenchantProfit", label = "Minimum profit", kind = "money",
      tip = "Disenchant deals with less profit per item than this, after the cut and deposits on the materials, are left out." .. ON_LAST_SCAN },
    { key = "minDisenchantPct", label = "Minimum profit %", kind = "pct",
      tip = "Disenchant deals must profit at least this share of their price." .. ON_LAST_SCAN },
    { key = "salvagerMode", label = "Salvager", kind = "mode", modes = SALVAGER_MODES,
      tip = "Count Salvager's disenchant bonus. Auto: while the buff is up. Imported once from Disenchantry, so Reset this group keeps it." },
    { key = "salvagerBonus", label = "Salvager bonus", kind = "points",
      tip = "Extra materials Salvager gives, in percent. Imported once from Disenchantry, so Reset this group keeps it." },
  } },
  { title = "Scanning and alerts", subtitle = "When MarketWall scans, and how it tells you about deals.", settings = {
    { key = "autoScan", label = "Daily full scan on open", kind = "bool",
      tip = "Start a full scan when you open the auction house, if none has run today." },
    { key = "sound", label = "Sound on deals", kind = "bool",
      tip = "Play a sound when a scan finds units under your buy price or new snipes." },
    { key = "staleMinutes", label = "Grey out watchlist after", kind = "int", unit = "min",
      tip = "Watchlist rows are greyed out when their last scan is older than this many minutes." },
  } },
  { title = "Bait Detect", subtitle = "How Bait Detect searches, which levels it flags, and how it buys.", settings = {
    { key = "baitSearchGap", label = "Search gap", kind = "secs", unit = "s",
      tip = "Bait Detect waits at least this many seconds between searches. Never less than 1 second." },
    { key = "baitMinUnder", label = "Minimum under the wall", kind = "pct", min = ns.Bait.MIN_UNDER, max = ns.Bait.MAX_UNDER,
      tip = "Bait Detect flags a cheapest level only when it sits at least this far under the wall. Ordinary undercutting stays close to the wall. 10% to 95%." },
    { key = "baitConfirmPress", label = "Confirm each purchase", kind = "bool",
      tip = "Bait Detect confirms each purchase with its own press of the button. Turn off to confirm straight after the price quote." },
  } },
  { title = "Mob values", subtitle = "What a mob's values count, and when they are reliable.", settings = {
    { key = "mobDisenchant", label = "Disenchanting", kind = "mode", modes = MOB_MODES,
      tip = "Include disenchanting in a mob's Optimal value. Auto: when this character has Enchanting. On suits an enchanter alt." },
    { key = "mobSkinning", label = "Skinning", kind = "mode", modes = MOB_MODES,
      tip = "Include skinning in a mob's Optimal value. Auto: when this character has Skinning." },
    { key = "mobRareShare", label = "Rare drop threshold", kind = "pct",
      tip = "Drops seen in fewer kills than this count as rare, and are left out of the values without rare drops." },
    { key = "mobMinKills", label = "Kills before reliable", kind = "int",
      tip = "A mob's values show from its first kill with loot seen. Under this many, an orange kill count after its name flags the values as rough." },
  } },
  { title = "Interface", subtitle = "MarketWall's button on the minimap.", settings = {
    { key = "minimapButton", label = "Minimap button", kind = "bool",
      tip = "Show the MW button on the minimap, which opens the item search window. /mw minimap does the same." },
  } },
  { title = "Professions", subtitle = "What MarketWall adds to the game's profession window.", settings = {
    { key = "professionPanel", label = "Profession panel", kind = "bool",
      tip = "Show MarketWall's cost panel beside the game's profession window: the selected recipe's sale price, reagent costs, profit and missing reagents." },
    { key = "professionRowProfit", label = "Profit in recipe list", kind = "bool",
      tip = "Show each recipe's profit per craft at the right of its row in the game's profession window." },
  } },
}
ui.settingGroups = SETTING_GROUPS

local SETTING_EDIT_W = 54

-- A setting's value as its box shows it: the stored value, or value when given
local function FormatSetting(def, value)
  if value == nil then value = ns.Cfg(def.key) end
  if def.kind == "pct" then return ns.Round(value * 1000) / 10 .. "%" end
  if def.kind == "points" then return value .. "%" end
  if def.kind == "money" then return ns.MoneyText(value) end
  if def.unit then return value .. " " .. def.unit end
  return tostring(value)
end

local function ParseSetting(def, text)
  if def.unit then text = text:gsub("%s*" .. def.unit .. "%s*$", "") end
  if def.kind == "pct" then
    local n = tonumber((text:gsub("%%", "")))
    n = n and n / 100
    if n and n >= (def.min or 0) and n <= (def.max or n) and n < 1 then return n end
  elseif def.kind == "points" then   -- stored as the percent itself, 5 for 5%
    local n = tonumber((text:gsub("%%", "")))
    if n and n >= 0 and n <= 1000 then return n end
  elseif def.kind == "money" then
    local n = ns.ParseMoney(text)
    if n and n >= 0 then return n end
  elseif def.kind == "secs" then
    local n = tonumber(text)
    if n and n >= 1 then return n end
  else
    local n = tonumber(text)
    n = n and math.floor(n)
    if n and n >= (def.min or 0) and n <= (def.max or n) then return n end
  end
  return nil
end
ui.ParseSetting = ParseSetting

local function SaveSetting(key, value)
  MarketWallDB.cfg[key] = value
  ns.Mobs.Invalidate()   -- prices, the cut and the mob settings all feed mob values
end
ui.FormatSetting, ui.SaveSetting = FormatSetting, SaveSetting

-- The full tip shows while the pointer is on the box. Hooked, so the box's own hover behavior keeps running.
local function TipOnHover(frame, def)
  frame:HookScript("OnEnter", function() ShowTip(frame, def.label, def.tip) end)
  frame:HookScript("OnLeave", HideTip)
end

-- A box for one setting, on the Settings page or over a list: it saves what it reads, on Enter
-- or on leaving the box, shows the stored value again, then calls onSaved if the value changed
function ui.SettingEdit(parent, def, onSaved)
  local edit = MakeEdit(parent, SETTING_EDIT_W)
  -- Returns true only when the setting changed; untouched text is its rounded display
  local function Save(self)
    local text = self:GetText() or ""
    if text == FormatSetting(def) then return false end
    local value = ParseSetting(def, text)
    if value == nil or value == ns.Cfg(def.key) then return false end
    SaveSetting(def.key, value)
    return true
  end
  -- Shown only once the typed text is saved, so the rounded display is never saved again
  local function Show(self, saved)
    self:SetText(FormatSetting(def))
    if saved and onSaved then onSaved() end
  end
  edit:SetScript("OnEnterPressed", function(self)
    local saved = Save(self)
    self:ClearFocus()   -- leaving the box saves the same typed text again
    Show(self, saved)
  end)
  edit:SetScript("OnEditFocusLost", function(self) Show(self, Save(self)) end)
  TipOnHover(edit, def)
  return edit
end

-------------------------------------------------------------------------------
-- List title bars: a deal list's thresholds right over it, the same settings as on the Settings page
-------------------------------------------------------------------------------
local TUNE_SETTINGS = {
  snipes = { { key = "minSnipeProfit", label = "Min profit" }, { key = "minSnipeDiscount", label = "Min discount" } },
  dips = { { key = "dipPct", label = "Dip size" }, { key = "minSupply", label = "Min supply" } },
  disenchant = { { key = "minDisenchantProfit", label = "Min profit" }, { key = "minDisenchantPct", label = "Min profit %" } },
}

local function SettingDef(key)
  for _, group in ipairs(SETTING_GROUPS) do
    for _, def in ipairs(group.settings) do
      if def.key == key then return def end
    end
  end
end

-- A threshold changed: the list re-filters the last full scan from its top, and a finished
-- scan's message gives way to the status line's new count
local function Retune()
  ui.list.offset = 0
  ns.statusTime = nil
  ns.RefreshUI()
end

-- Puts a list's thresholds back to their defaults
function ui.ResetTune(view)
  for _, setting in ipairs(TUNE_SETTINGS[view]) do MarketWallDB.cfg[setting.key] = nil end
  Retune()
end

local function BuildResetLink(bar, view)
  local link = CreateFrame("Button", nil, bar)
  link:SetSize(44, 18)
  local text = ColorText(link, "GameFontHighlightSmall", C.faint, "RIGHT")
  text:SetPoint("RIGHT")
  text:SetText("Default")
  link:SetScript("OnClick", function() ui.ResetTune(view) end)
  link:SetScript("OnEnter", function(self)
    SetColor(text, C.text)
    ShowTip(self, "Default", "Puts this screen's values back to their defaults. Every change applies to the last scan right away.")
  end)
  link:SetScript("OnLeave", function()
    SetColor(text, C.faint)
    HideTip()
  end)
  return link
end

-- Disenchant's skill filter, at the right of its title bar
local function BuildShowAllSwitch(bar)
  ui.showAllBox = MakeToggle(bar, function(_, on)
    MarketWallDB.cfg.disenchantShowAll = on
    Retune()
  end)
  bar:AddRight(ui.showAllBox)
  local label = ColorText(bar, "GameFontHighlightSmall", C.muted)
  label:SetText("Show items I can't disenchant yet")
  bar:AddRight(label)
end

-- A list page's title bar: its title, a sub line ListView fills, and at the right the list's
-- thresholds, the same settings as on the Settings page. bar.edits holds the threshold boxes.
local LIST_TITLES = { watch = "Watchlist", snipes = "Snipes", dips = "Dips", disenchant = "Disenchant" }
local FIELD_GAP = 16   -- between one threshold and the next
local function BuildListBar(parent, view)
  local bar = TitleBar(parent, LIST_TITLES[view])
  bar.edits = {}
  local settings = TUNE_SETTINGS[view]
  if not settings then return bar end
  if view == "disenchant" then BuildShowAllSwitch(bar) end
  bar:AddRight(BuildResetLink(bar, view), view == "disenchant" and FIELD_GAP or nil)
  local label
  for i = #settings, 1, -1 do   -- the bar fills from the right
    local def = SettingDef(settings[i].key)
    local edit = ui.SettingEdit(bar, def, Retune)
    bar:AddRight(edit, FIELD_GAP)
    label = ColorText(bar, "GameFontHighlightSmall", C.muted)
    label:SetText(settings[i].label)
    bar:AddRight(label)
    table.insert(bar.edits, 1, { def = def, edit = edit })
  end
  bar.sub:SetPoint("RIGHT", label, "LEFT", -FIELD_GAP, 0)   -- a long count gives way to the controls
  return bar
end

local function RefreshTune(bar)
  for _, item in ipairs(bar.edits) do
    if not item.edit:HasFocus() then item.edit:SetText(FormatSetting(item.def)) end
  end
end
ui.BuildListBar, ui.RefreshTune = BuildListBar, RefreshTune   -- for specs

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
local function AddFromBox()
  local text = ui.addBox:GetText()
  local id, err = ns.ResolveItem(text)
  if id then
    ui.addBox:SetText("")
    ui.addBox:ClearFocus()
    ui.ShowItem(id)
  else
    ns.Print(err or "Item not found.")
  end
end

-- Shows a page, opening the window first while the auction house is open; its OnShow comes back here
local function ShowPage(view)
  ui.view = view
  if not ui.frame then return end
  if ns.ahOpen and not ui.frame:IsShown() then
    ns.Window.ShowOurs()
    return
  end
  local isItem, isSettings, isSell, isBait, isCrafting = (view == "item"), (view == "settings"), (view == "sell"), (view == "bait"), (view == "crafting")
  local isShopping, isBuy = view == "shopping", view == "buy"
  local isList = not isItem and not isSettings and not isSell and not isBait and not isCrafting and not isShopping and not isBuy
  ui.item:SetShown(isItem)
  ui.settings:SetShown(isSettings)
  ui.sell:SetShown(isSell)
  ui.bait:SetShown(isBait)
  ui.crafting:SetShown(isCrafting)
  ui.shopping:SetShown(isShopping)
  ui.buy:SetShown(isBuy)
  ui.listPage:SetShown(isList)
  for name, bar in pairs(ui.bars) do bar:SetShown(name == view) end
  ui.footer:SetShown(view == "watch")
  ns.Window.Select(view)
  ui.list.offset = 0
  ns.RefreshUI()
end

-- /mw timing (MarketWallDB.timing): each page switch and scan finish prints in chat its time, the
-- KB of Lua memory it took, and how long until the next frame began, which adds the game's
-- drawing and any garbage collection it set off. So does any other redraw slower than this.
local SLOW_REDRAW_MS = 10
local timing = false   -- an action prints its own line, its redraws and the window's OnShow included
local timed = {}   -- lines waiting for the next frame: { label =, ms =, kb =, start = }
ui.timingFrame = CreateFrame("Frame")

local function PrintTimed(frame)
  frame:SetScript("OnUpdate", nil)
  local now = debugprofilestop()
  for _, t in ipairs(timed) do
    ns.Print(string.format("Timing: %s in %.1f ms, %d KB, next frame after %.1f ms",
      t.label, t.ms, t.kb, now - t.start))
  end
  timed = {}
end

-- Runs fn(...) and, while timing is on, prints its line on the next frame when it takes over
-- slowerThan ms
function ns.Timed(label, slowerThan, fn, ...)
  if not MarketWallDB.timing or timing then return fn(...) end
  local start, kb = debugprofilestop(), collectgarbage("count")
  timing = true
  local ok, err = pcall(fn, ...)
  timing = false   -- even after an error, or timing would go silent
  if not ok then error(err, 0) end
  local ms = debugprofilestop() - start
  if ms <= slowerThan then return end
  timed[#timed + 1] = { label = label, ms = ms, kb = collectgarbage("count") - kb, start = start }
  ui.timingFrame:SetScript("OnUpdate", PrintTimed)
end

function ui.Show(view)
  if not (ui.frame and ui.frame:IsShown()) then return ShowPage(view) end
  ns.Timed(view .. " page shown", 0, ShowPage, view)
end

-- An empty list's message: a white headline, then grey detail under it
local function EmptyText(title, body)
  return ns.COLOR.VALUE .. title .. "|r" .. (body and ("\n" .. body) or "")
end
ns.widgets.EmptyText = EmptyText

-- Empty-list text: noneText after a full scan this session, else when to run one
function ui.WaitingText(noneText, neverText)
  if not ns.lastFullScan then
    local r = ns.R()
    if r.lastFull then return EmptyText("Results are from this session only.", "Run a full scan to refresh the list. Last full scan: " .. ns.Ago(r.lastFull) .. ".") end
    return EmptyText(neverText)
  end
  return EmptyText(noneText)
end

-- "1 snipe", "105 snipes"
local function Count(n, noun)
  return n .. " " .. noun .. (n == 1 and "" or "s")
end

-- A deal list's count for the status line: "41 of 103 snipes", or "103 snipes" when all pass
function ui.CountOf(shown, total, noun)
  if shown == total then return Count(total, noun) end
  return shown .. " of " .. Count(total, noun)
end

-- An empty deal list's message: that nothing passes the thresholds, or ui.WaitingText's
local function DealsEmptyText(total, noun, noneText, neverText)
  if total == 0 then return ui.WaitingText(noneText, neverText) end
  return EmptyText("No " .. noun .. "s pass these thresholds.",
    Count(total, noun) .. " in the last full scan; lower the values above to see them.")
end

-- A list page's title bar sub line: "7 of 212 under their wall", or nothing with nothing to count
local SUB_LINES = { watch = "to buy", snipes = "under their wall", dips = "under their normal price" }
function ui.SubLine(view, shown, total)
  if total == 0 then return "" end
  return shown .. " of " .. total .. " " .. SUB_LINES[view]
end

-- note: the view's own part of the status line, such as its count; sub: its title bar's sub
-- line, note when nil
local function ListView(view, data, emptyText, hint, note, sub)
  ApplySort(view, data)
  local sort = ui.sort[view]
  ui.list:SetColumns(COLUMNS[view], sort and sort.col, sort and sort.desc)
  ui.list:SetData(data, emptyText)
  ui.hint:SetText(hint)
  ui.bars[view].sub:SetText(sub or note or "")
  ui.statusNote = note
end

-- Why the Disenchant list is empty, and what the controls above it do about it. hidden: deals
-- that pass the thresholds but need more skill; total: the last full scan's deals before both.
function ui.DisenchantEmptyText(skill, hidden, total)
  if not ns.lastFullScan then
    return ui.WaitingText(nil, "Run a full scan to look for gear listed under its disenchant value.")
  end
  local title, body = "No disenchant deals in the last full scan.", {}
  if hidden > 0 then
    title = "No deals at your Enchanting skill."
  elseif total > 0 then
    title = "No deals pass these thresholds."
    body[1] = Count(total, "deal") .. " in the last full scan; lower the values above to see them."
  end
  if skill == 0 then body[#body + 1] = "Your Enchanting is 0, so only items you can't disenchant yet would show." end
  if hidden > 0 then
    body[#body + 1] = string.format("%s in the last scan %s more skill; turn on the switch above to see them.",
      Count(hidden, "deal"), hidden == 1 and "needs" or "need")
  end
  return EmptyText(title, #body > 0 and table.concat(body, "\n") or nil)
end

local function RefreshDisenchant()
  local data, skill, hidden, showable = DisenchantData()
  local total = #ns.DisenchantDeals()
  -- the status line ends before the scan buttons, so its note stays short; the hint explains
  local skillNote = skill and ("Enchanting " .. ns.COLOR.VALUE .. skill .. "|r") or (WARN .. "Enchanting unknown|r")
  local hint = "Click a row to load live listings before buying."
  if not skill then hint = hint .. " Your Enchanting skill is unknown, so every item is shown." end
  ListView("disenchant", data, ui.DisenchantEmptyText(skill, hidden, total), hint,
    ui.CountOf(#data, showable, "deal") .. " · " .. skillNote)
  ui.showAllBox:SetChecked(ns.Cfg("disenchantShowAll") and true or false)
end

local function RefreshWatch()
  local data = WatchData()
  local toBuy = 0
  for _, entry in ipairs(data) do
    if entry.status == "buy" then toBuy = toBuy + 1 end
  end
  ListView("watch", data,
    EmptyText("Your watchlist is empty.", "Add items you buy or sell often, and MarketWall tells you when to buy and when to sell."),
    #data > 0 and "Click a row for its chart and listings." or "", nil, ui.SubLine("watch", toBuy, #data))
end

local function Redraw()
  ui.statusNote = nil
  local view = ui.view
  if view == "item" then
    RefreshItem()
  elseif view == "settings" then
    ui.settings:Refresh()
  elseif view == "sell" then
    ns.RefreshSell()
  elseif view == "bait" then
    ns.RefreshBait()
  elseif view == "crafting" then
    ui.crafting:Refresh()
  elseif view == "shopping" then
    ui.shopping:Refresh()
  elseif view == "buy" then
    ui.buy:Refresh()
  elseif view == "watch" then
    RefreshWatch()
  elseif view == "snipes" then
    local data = SnipeData()
    ListView("snipes", data,
      DealsEmptyText(#ns.snipes, "snipe", "No snipes in the last full scan.", "Run a full scan to look for listings priced under the wall."),
      "Click a row to load live listings before buying. " .. WARN .. "Orange days|r: little data, normal price may be off.",
      ui.CountOf(#data, #ns.snipes, "snipe"), ui.SubLine("snipes", #data, #ns.snipes))
  elseif view == "dips" then
    local data = DipData()
    ListView("dips", data,
      DealsEmptyText(#ns.dips, "dip", "No dips in the last full scan.", "Run a full scan. Dips compare today's wall price with each item's own history."),
      "Items need a day of history before they can dip; items sliding for days are left out.",
      ui.CountOf(#data, #ns.dips, "dip"), ui.SubLine("dips", #data, #ns.dips))
  elseif view == "disenchant" then
    RefreshDisenchant()
  end
  if ui.bars[view] then RefreshTune(ui.bars[view]) end
  ns.Window.RefreshBadges()
  ns.UpdateStatus()
end

function ns.RefreshUI()
  ns.RefreshSearch()   -- the search window stands apart from the auction house
  if not ui.frame or not ui.frame:IsShown() then return end
  ns.Timed(ui.view .. " page redrawn", SLOW_REDRAW_MS, Redraw)
end

-- The idle status line: "Full scan just now · Watchlist scan never · 105 snipes", grey with
-- the times in white. Bait Detect's list comes from full scans and its own live searches.
-- At the neutral Auction House, where nothing scans, it leaves out the watchlist and the prompt.
function ui.StatusLine()
  local r = ns.R()
  local function Value(text) return "|r" .. ns.COLOR.VALUE .. text .. "|r" .. GREY end
  local parts = { "Full scan " .. Value(ns.Ago(r.lastFull)) }
  if ui.view == "bait" then
    parts[1] = parts[1] .. ", updated by live searches"
  elseif not ns.neutralAH then
    parts[#parts + 1] = "Watchlist scan " .. Value(ns.Ago(r.lastWatch))
  end
  parts[#parts + 1] = ui.statusNote
  local text = GREY .. table.concat(parts, " · ") .. "|r"
  if not ns.neutralAH and (not r.lastFull or ns.DayOf(r.lastFull) ~= ns.Today()) then
    text = text .. GREY .. " · |r" .. WARN .. "No full scan yet today|r"
  end
  return text
end

-- Status text led by the faction whose history it shows: "Alliance · Full scan just now"
function ui.WithFaction(text)
  return LABEL .. ns.Faction() .. "|r" .. GREY .. " · |r" .. text
end

-- The neutral Auction House's note, naming the history shown
function ui.NeutralNote()
  return WARN .. ns.NEUTRAL_REFUSAL .. " Your " .. ns.Faction() .. " history is shown as it was.|r"
end

-- At the neutral Auction House the footer ends with its note
local function ShowNeutralNote(shown)
  if ui.neutralNote:IsShown() == shown then return end
  ui.neutralNote:SetText(shown and ui.NeutralNote() or "")
  ui.neutralNote:SetShown(shown)
end

-- Status line, progress bar, the scan buttons and the Full scan button's cooldown, and the
-- window's header
function ns.UpdateStatus()
  if not ui.status then return end
  local busy = ns.scanState.running or ns.fullScanRunning
  local text = ns.statusText
  if not busy and (not text or not ns.statusTime or GetTime() - ns.statusTime > 8) then
    text = ui.StatusLine()
  end
  ui.status:SetText(ui.WithFaction(text or ""))
  ShowNeutralNote(ns.neutralAH == true)
  ui.scanButton:SetEnabled(not ns.neutralAH)
  if busy and ns.progress then
    ui.bar:SetValue(ns.progress)
    ui.bar:Show()
  else
    ui.bar:Hide()
  end
  local left = ns.FullScanCooldown()
  if ns.fullScanRunning then
    ui.fullButton:SetText("Scanning...")
    ui.fullButton:Disable()
  elseif ns.neutralAH then
    ui.fullButton:SetText("Full scan")
    ui.fullButton:Disable()
  elseif left > 0 then
    ui.fullButton:SetText(string.format("Full scan %d:%02d", math.floor(left / 60), left % 60))
    ui.fullButton:Disable()
  else
    ui.fullButton:SetText("Full scan")
    ui.fullButton:Enable()
  end
  ns.Window.RefreshHeader()
end

-- The Item column takes the width the others leave, so the list runs the page's full width
local function StretchItemColumn(columns, width)
  local rest = 0
  for c = 2, #columns do rest = rest + columns[c][2] end
  columns[1][2] = width - 16 - rest   -- the cells start 8 in and end 8 short of the edge
end

-- The four list pages: a title bar per list, the list down the page, and the Add row and hint
-- along the bottom
local function BuildListPage(stage)
  local page = CreateFrame("Frame", nil, stage)
  page:SetPoint("TOPLEFT", 0, -ns.Window.PAGE_TOP)
  page:SetPoint("BOTTOMRIGHT")
  ui.listPage = page
  ui.bars = {}
  for view in pairs(LIST_TITLES) do ui.bars[view] = BuildListBar(page, view) end

  local listWidth = ns.Window.PAGE_W - SCROLLBAR_W
  for _, columns in pairs(COLUMNS) do StretchItemColumn(columns, listWidth) end
  ui.list = CreateList(page, ROWS)
  ui.list:SetPoint("TOPLEFT", 0, -TITLE_BAR_H)
  ui.list:SetSize(listWidth, 22 + ROWS * ROW_H)
  ui.list.onClick = function(entry) ui.ShowItem(entry.id) end
  ui.list.onHeader = HeaderClicked

  local foot = FootBar(page)
  ui.hint = ColorText(foot, "GameFontHighlightSmall", C.faint, "RIGHT")
  ui.hint:SetPoint("RIGHT", -14, 0)

  -- the watchlist's Add row
  ui.footer = CreateFrame("Frame", nil, foot)
  ui.footer:SetAllPoints()
  local label = ColorText(ui.footer, "GameFontHighlightSmall", C.dim)
  label:SetPoint("LEFT", 14, 0)
  label:SetText("Add item")
  ui.addBox = MakeEdit(ui.footer, 300)
  ui.addBox:SetPoint("LEFT", label, "RIGHT", 10, 0)
  ui.addBox:SetScript("OnEnterPressed", AddFromBox)
  SetPlaceholder(ui.addBox, "Type a name or shift-click an item")
  local add = MakeButton(ui.footer, "Add", 60)
  add:SetPoint("LEFT", ui.addBox, "RIGHT", 6, 0)
  add:SetScript("OnClick", AddFromBox)
end

local function Build()
  -- f is the window; the pages go on stage, under its header and right of its rail
  local f, stage = ns.Window.Build()
  ui.frame = f

  BuildListPage(stage)
  ui.item = BuildItemPage(stage)
  ui.item:Hide()
  ui.settings = ns.SettingsPage.Build(stage, CONTENT_TOP)
  ui.settings:Hide()
  ui.sell = ns.BuildSellPage(stage)
  ui.sell:Hide()
  ui.bait = ns.BuildBaitPage(stage)
  ui.bait:Hide()
  -- clicking a pattern opens its item page, which loads its live listings; buying stays a press
  ui.crafting = ns.CraftingView.Build(stage, { page = true, onPattern = ui.ShowItem })
  ui.crafting:Hide()
  ui.shopping = ns.ShoppingView.Build(stage)
  ui.shopping:Hide()
  ui.buy = ns.BuyView.Build(stage)
  ui.buy:Hide()

  -- item names and icons arrive late; redraw at most twice a second while that happens.
  -- The same tick keeps the status line and the cooldown on the Full scan button current.
  f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  f:RegisterEvent("ITEM_KEY_ITEM_INFO_RECEIVED")   -- a suffix item's name, see ns.Name
  f:SetScript("OnEvent", function() ui.dirty = true end)
  local elapsed, slow = 0, 0
  f:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed > 0.5 then
      slow = slow + elapsed
      elapsed = 0
      if ui.dirty then
        ui.dirty = false
        ns.RefreshUI()
      else
        ns.UpdateStatus()
      end
      -- once a minute, redraw the watchlist so rows grey out as they age
      if slow > 60 then
        slow = 0
        if ui.view == "watch" then ns.RefreshUI() end
      end
    end
  end)
  f:SetScript("OnShow", function() ui.Show(ui.view) end)

  OnLinkInsert(ui.addBox, function(link) ui.addBox:SetText(link) end)
end

-- The auction house opened: MarketWall's window or the game's, whichever was used last
function ns.OnAuctionHouseShow()
  if not ui.frame then Build() end
  ns.Window.Open()
  ns.MaybeAutoScan()
end
