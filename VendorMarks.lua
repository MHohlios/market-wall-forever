-- MarketWall: while a merchant window is open, marks each bag item the vendor pays most for, by
-- Outlet's rule, with a gold border and a coin in the slot's corner: in Baganator's bags when it
-- is installed, otherwise in the game's own. Marks only: nothing is sold.
local _, ns = ...

local Outlet = ns.Outlet
local VendorMarks = {}
ns.VendorMarks = VendorMarks

local COIN = "Interface\\MoneyFrame\\UI-GoldIcon"
local BORDER = "Interface\\Common\\WhiteIconFrame"
local COIN_SIZE = 13

-- Whether an item with these Outlet values is marked: only at an open merchant, only with units
-- to sell beyond its keep rule (Shopping.Sellable), and only when the vendor is its best outlet
-- and pays something
function VendorMarks.Marked(merchantOpen, values, sellable)
  return merchantOpen and sellable > 0 and values.outlet == Outlet.VENDOR and values.vendor > 0
end

local valuesOf   -- Outlet.Game(), read on each refresh while a merchant is open; nil otherwise

local function IsMarked(id)
  return id ~= nil and valuesOf ~= nil and VendorMarks.Marked(true, valuesOf(id), ns.Shopping.Sellable(id))
end

-- A coin in owner and a gold border around button; the caller places the coin
local function AddMark(owner, button)
  local coin = owner:CreateTexture(nil, "OVERLAY", nil, 7)
  coin:SetTexture(COIN)
  coin:SetSize(COIN_SIZE, COIN_SIZE)
  local border = owner:CreateTexture(nil, "OVERLAY", nil, 7)
  border:SetTexture(BORDER)
  border:SetVertexColor(1, 0.82, 0)
  border:SetAllPoints(button)
  return coin, border
end

-- Baganator ---------------------------------------------------------------------------------

local function AddBaganatorWidget()
  Baganator.API.RegisterCornerWidget("MarketWall: vendor pays most", "marketwall_vendor",
    function(_, details) return IsMarked(ns.PriceKey(details.itemLink) or details.itemID) end,
    function(button)
      local mark = CreateFrame("Frame", nil, button)
      mark:SetSize(COIN_SIZE, COIN_SIZE)
      local coin = AddMark(mark, button)
      coin:SetAllPoints()
      return mark
    end,
    { corner = "top_left", priority = 1 })
end

-- The game's bags: only our own textures on its item buttons ------------------------------

local marks = setmetatable({}, { __mode = "k" })   -- [item button] = { coin, border }

local function SlotPriceKey(button)
  local bag = button.GetBagID and button:GetBagID() or button:GetParent():GetID()
  local info = C_Container.GetContainerItemInfo(bag, button:GetID())
  return info and (ns.PriceKey(ns.Readable(info.hyperlink)) or ns.Readable(info.itemID))
end

local function MarkButton(button)
  local mark = marks[button]
  if not (valuesOf or mark) then return end
  local marked = IsMarked(SlotPriceKey(button))
  if marked and not mark then
    mark = { AddMark(button, button) }
    mark[1]:SetPoint("TOPLEFT", 1, -1)
    marks[button] = mark
  end
  if mark then
    mark[1]:SetShown(marked)
    mark[2]:SetShown(marked)
  end
end

local function MarkFrame(frame)
  if frame.EnumerateValidItems then
    for _, button in frame:EnumerateValidItems() do MarkButton(button) end
  else
    local name = frame:GetName()
    for i = 1, frame.size or 0 do MarkButton(_G[name .. "Item" .. i]) end
  end
end

local function ContainerFrames()
  local frames = {}
  for i = 1, NUM_CONTAINER_FRAMES or 13 do frames[#frames + 1] = _G["ContainerFrame" .. i] end
  frames[#frames + 1] = ContainerFrameCombinedBags
  return frames
end

-- Every frame, hidden ones too, so a bag closed before the merchant loses its marks
local function MarkDefaultBags()
  for _, frame in ipairs(ContainerFrames()) do MarkFrame(frame) end
end

-- Bags opened or changed while the merchant is open mark themselves as they show or redraw;
-- Forever does not always redraw a bag as it opens
local function HookDefaultBags()
  if type(ContainerFrame_Update) == "function" then hooksecurefunc("ContainerFrame_Update", MarkFrame) end
  for _, frame in ipairs(ContainerFrames()) do
    frame:HookScript("OnShow", MarkFrame)
    if frame.UpdateItems then hooksecurefunc(frame, "UpdateItems", MarkFrame) end
  end
end

-- Both ------------------------------------------------------------------------------------

local merchantOpen = false

local function Redraw()
  valuesOf = merchantOpen and Outlet.Game() or nil
  if Baganator then Baganator.API.RequestItemButtonsRefresh() else MarkDefaultBags() end
end

-- Re-reads prices and settings for the marks while a merchant is open
function VendorMarks.Refresh()
  if merchantOpen then Redraw() end
end

if Baganator then AddBaganatorWidget() else HookDefaultBags() end

local events = CreateFrame("Frame")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_CLOSED")
events:RegisterEvent("BAG_UPDATE_DELAYED")   -- new items may have learned their vendor price
events:SetScript("OnEvent", function(_, event)
  if event == "BAG_UPDATE_DELAYED" then return VendorMarks.Refresh() end
  merchantOpen = event == "MERCHANT_SHOW"
  Redraw()
end)
