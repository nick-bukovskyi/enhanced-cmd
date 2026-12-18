local _, ns = ...
local Profiles = {}
ns.Profiles = Profiles

local activeLayout, savedProfile
local layoutKeys
local pendingSave, copySource

local function InitializeStore(saved)
  if type(saved) == "table" and type(saved.profiles) == "table" then
    return saved
  end

  return { profiles = {}, original = saved }
end

function Profiles.Initialize()
  EnhancedCDMDB = InitializeStore(EnhancedCDMDB)
  EnhancedCDMCharacterDB = InitializeStore(EnhancedCDMCharacterDB)
  local original = not EnhancedCDMDB.schemaVersion and EnhancedCDMDB.original
  ns.db = ns.Settings.Repair(type(original) == "table" and ns.Settings.Copy(original, {}) or {})
end

local function LayoutStore(layout)
  if not layout then
    return
  end
  local types = Enum.EditModeLayoutType
  if layout.layoutType == types.Preset then
    return EnhancedCDMDB, layout.layoutIndex
  elseif layout.layoutType == types.Account then
    return EnhancedCDMDB, layout.layoutName
  elseif layout.layoutType == types.Character then
    return EnhancedCDMCharacterDB, layout.layoutName
  end
end

local function LoadLayout(manager)
  local layout = manager:GetActiveLayoutInfo()
  local store, key = LayoutStore(layout)
  if not key or key == "" then
    return
  end

  layoutKeys = {}
  for _, entry in ipairs(manager:GetLayouts()) do
    local _, entryKey = LayoutStore(entry)
    layoutKeys[entry] = entryKey
  end

  local firstLayout = not EnhancedCDMDB.schemaVersion
  savedProfile = ns.Settings.Repair(store.profiles[key] or (firstLayout and ns.db))
  store.profiles[key] = savedProfile
  if firstLayout then
    EnhancedCDMDB.schemaVersion = 1
  end

  activeLayout = layout
  ns.db = manager:IsEditModeActive() and ns.Settings.Copy(savedProfile, {}) or savedProfile
  ns.RefreshProfile()
end

function Profiles.MarkChanged(key)
  if not savedProfile or ns.db == savedProfile then
    return
  end

  local group = ns.Settings.Group(key)
  for _, kind in ipairs(ns.ViewerKinds) do
    if kind.group == group then
      local viewer = ns[kind.key]
      if viewer then
        viewer:SetHasActiveChanges(true)
      else
        EditModeManagerFrame:SetHasActiveChanges(true)
      end
      return
    end
  end
end

local function RevertViewer(_, viewer)
  local kind = ns.ViewerLifecycle.FindViewer(viewer)
  if kind and savedProfile and ns.db ~= savedProfile then
    ns.Settings.Copy(savedProfile, ns.db, kind.group)
    ns.RefreshProfile()
  end
end

-- Save and Switch can load the next layout before Blizzard's SaveLayouts returns
local function PrepareSave(manager)
  pendingSave = { layouts = manager:GetLayouts(), keys = layoutKeys, saved = savedProfile, draft = ns.db }
end

local function FinishSave(manager)
  local save = pendingSave
  pendingSave = nil
  if not save or not save.saved then
    return
  end

  if save.draft ~= save.saved then
    ns.Settings.Copy(save.draft, save.saved)
  end

  for _, layout in ipairs(save.layouts) do
    local store, key = LayoutStore(layout)
    local previous = save.keys[layout]
    if key and previous ~= key then
      if store.profiles[key] then
        store.archived = store.archived or {}
        table.insert(store.archived, { name = key, settings = store.profiles[key] })
      end
      if previous then
        store.profiles[key] = store.profiles[previous]
        store.profiles[previous] = nil
      else
        store.profiles[key] = nil
      end
      layoutKeys[layout] = key
    end
  end

  if ns.db ~= save.draft then
    LoadLayout(manager)
  end
end

local function RememberSource(manager, source)
  copySource = nil
  if source and source ~= activeLayout then
    local store, key = LayoutStore(source)
    copySource = store and store.profiles[key]
  elseif source or manager:HasActiveChanges() then
    copySource = ns.db
  end
end

local function CreateLayout(manager, layout, layoutType, layoutName, imported)
  local source = copySource
  copySource = nil
  if imported or not source or not layout or layout.layoutName ~= layoutName or layout.layoutType ~= layoutType then
    return
  end

  local store, key = LayoutStore(layout)
  store.profiles[key] = ns.Settings.Repair(ns.Settings.Copy(source, {}))
  local current = manager:GetActiveLayoutInfo()
  if current and current.layoutType == layoutType and current.layoutName == layoutName then
    LoadLayout(manager)
  end
end

local function HookManager(manager, method, callback)
  ns.ViewerLifecycle.HookMethod(manager, method, function(self, ...)
    if self == EditModeManagerFrame then
      callback(self, ...)
    end
  end)
end

function Profiles.Setup(manager)
  if not manager.GetActiveLayoutInfo then
    return
  end
  HookManager(manager, "UpdateLayoutInfo", LoadLayout)
  HookManager(manager, "EnterEditMode", LoadLayout)
  HookManager(manager, "RevertSystemChanges", RevertViewer)
  HookManager(manager, "PrepareSystemsForSave", PrepareSave)
  HookManager(manager, "SaveLayouts", FinishSave)
  HookManager(manager, "ShowNewLayoutDialog", RememberSource)
  HookManager(manager, "MakeNewLayout", CreateLayout)

  if manager:GetActiveLayoutInfo() ~= activeLayout then
    LoadLayout(manager)
  end
end
