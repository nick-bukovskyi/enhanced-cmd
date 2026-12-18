local _, ns = ...
local Visibility = {}
ns.Visibility = Visibility

local settings = Enum.EditModeCooldownViewerSetting
local FADE_IN = 0.15
local FADE_OUT = 0.20
local fadeFrame = CreateFrame("Frame")
local hovers = {}
local combatOpacity = {}
local ticker
local buffTop, buffBottom, buffLeft, buffRight = 0, 0, 0, 0

function Visibility.SetBuffBounds(top, bottom, left, right)
  buffTop, buffBottom, buffLeft, buffRight = top, bottom, left, right
end

local function SetProgress(viewer, hover, progress)
  hover.progress = progress
  local eased = progress * progress * (3 - 2 * progress)
  viewer:SetAlpha(hover.opacity * eased)
end

local function AdvanceFades(self, elapsed)
  local running = false
  for viewer, hover in pairs(hovers) do
    if hover.progress ~= hover.target then
      if hover.target == 1 then
        SetProgress(viewer, hover, math.min(1, hover.progress + elapsed / FADE_IN))
      else
        SetProgress(viewer, hover, math.max(0, hover.progress - elapsed / FADE_OUT))
      end
      running = running or hover.progress ~= hover.target
    end
  end
  if not running then
    self:SetScript("OnUpdate", nil)
  end
end

local function UpdateHover(viewer, hover, opacity)
  hover.opacity = opacity or hover.opacity
  local over
  if viewer == ns.viewer then
    over = viewer:IsMouseOver(buffTop, buffBottom, buffLeft, buffRight)
  else
    over = viewer:IsMouseOver()
  end
  if issecretvalue(over) then
    hover.progress, hover.target = nil, nil
    viewer:SetAlphaFromBoolean(over, hover.opacity, 0)
    return
  end

  local target = over and 1 or 0
  if opacity or not hover.progress then
    SetProgress(viewer, hover, hover.progress or target)
  end
  if target ~= hover.target and target ~= hover.progress then
    fadeFrame:SetScript("OnUpdate", AdvanceFades)
  end
  hover.target = target
end

local function CheckMouse()
  for viewer, hover in pairs(hovers) do
    UpdateHover(viewer, hover)
  end
end

local function SetItemMotion(item, enabled)
  local allowed = item:CanChangeProtectedState()
  if not issecretvalue(allowed) and allowed then
    item:SetMouseMotionEnabled(enabled)
  end
end

function Visibility.OnAcquireItem(viewer, item)
  if combatOpacity[viewer] then
    SetItemMotion(item, false)
  end
end

local function SetViewerMotion(viewer, enabled)
  for _, item in ipairs({ viewer:GetChildren() }) do
    if item.SetTooltipsShown then
      SetItemMotion(item, enabled)
    end
  end
end

function Visibility.Restore(viewer)
  local hover = hovers[viewer]
  local opacity = hover and hover.opacity or combatOpacity[viewer]
  if not opacity then
    return
  end
  hovers[viewer] = nil
  if ticker and not next(hovers) then
    ticker:Cancel()
    ticker = nil
    fadeFrame:SetScript("OnUpdate", nil)
  end
  if combatOpacity[viewer] then
    combatOpacity[viewer] = nil
    SetViewerMotion(viewer, viewer.tooltipsShown)
  end
  if viewer:HasSetting(settings.Opacity) then
    opacity = viewer:GetSettingValue(settings.Opacity) / 100
  end
  viewer:SetAlpha(opacity)
end

function Visibility.Apply(viewer, kind)
  local key = kind.group .. "_visibility"
  local mode = ns.db[key]
  if
    mode == ns.DEFAULTS[key]
    or viewer:GetSettingValue(settings.VisibleSetting) ~= Enum.CooldownViewerVisibleSetting.Always
    or not viewer:HasSetting(settings.Opacity)
    or viewer:IsEditing()
    or (EditModeManagerFrame and EditModeManagerFrame:IsEditModeActive())
    or (CooldownViewerSettings and CooldownViewerSettings:IsVisible())
  then
    Visibility.Restore(viewer)
    return
  end

  local shown = viewer:IsShown()
  if issecretvalue(shown) or not shown then
    Visibility.Restore(viewer)
    return
  end

  local opacity = viewer:GetSettingValue(settings.Opacity) / 100
  if mode == "MOUSEOVER" then
    if combatOpacity[viewer] then
      Visibility.Restore(viewer)
    end
    hovers[viewer] = hovers[viewer] or {}
    UpdateHover(viewer, hovers[viewer], opacity)
    if not ticker then
      ticker = C_Timer.NewTicker(0.05, CheckMouse)
    end
  elseif UnitAffectingCombat("player") then
    if hovers[viewer] then
      Visibility.Restore(viewer)
    end
    combatOpacity[viewer] = opacity
    viewer:SetAlpha(0)
    SetViewerMotion(viewer, false)
  else
    Visibility.Restore(viewer)
  end
end

function Visibility.Refresh()
  for _, kind in ipairs(ns.ViewerKinds) do
    local viewer = ns[kind.key]
    if viewer then
      Visibility.Apply(viewer, kind)
    end
  end
end
