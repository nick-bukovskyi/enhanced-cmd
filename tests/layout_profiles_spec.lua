local types = Enum.EditModeLayoutType
local visibility = Enum.CooldownViewerVisibleSetting
local setting = Enum.EditModeCooldownViewerSetting
local viewers = { "EssentialCooldownViewer", "UtilityCooldownViewer", "BuffIconCooldownViewer", "BuffBarCooldownViewer" }

local function makeViewer(client, name, manager)
  local viewer = client.CreateFrame("Frame", name)
  viewer.opacity, viewer.alpha, viewer.tooltipsShown = 75, 0.75, true
  viewer.visibleSetting = visibility.Always
  viewer.settingDisplayInfoMap = {
    [setting.VisibleSetting] = {
      options = {
        { text = "Always", value = visibility.Always },
        { text = "In Combat", value = visibility.InCombat },
        { text = "Hidden", value = visibility.Hidden },
      },
    },
  }
  function viewer:GetSettingValue(key)
    if key == setting.Opacity then
      return self.opacity
    end
    assert(key == setting.VisibleSetting)
    return self.visibleSetting
  end
  function viewer:HasSetting(key)
    return key == setting.Opacity or key == setting.VisibleSetting
  end
  function viewer:SetHasActiveChanges(changed)
    self.changed = changed
    manager.changed = changed
  end
  function viewer:IsEditing()
    return manager.editing
  end
  function viewer:IsMouseOver(top, bottom, left, right)
    self.bounds = { top, bottom, left, right }
    return self.over == true
  end
  function viewer:SetAlpha(alpha)
    self.alpha = alpha
  end
  function viewer:SetAlphaFromBoolean(condition, on, off)
    assert(type(condition) == "boolean")
    self.alpha = condition and on or off
  end
  function viewer:UpdateShownState()
    client._RunHooks(self, "UpdateShownState")
  end
  function viewer:UpdateSystemSettingOpacity()
    self:SetAlpha(self.opacity / 100)
    client._RunHooks(self, "UpdateSystemSettingOpacity")
  end
  return viewer
end

local function setup(client, active)
  local manager = client.CreateFrame("Frame", "EditModeManagerFrame")
  manager.layouts = {
    { layoutName = "Modern", layoutType = types.Preset, layoutIndex = 0 },
    { layoutName = "Raid", layoutType = types.Account },
    { layoutName = "Solo", layoutType = types.Character },
  }
  manager.active = active
  function manager:GetActiveLayoutInfo()
    return self.layouts[self.active]
  end
  function manager:GetLayouts()
    return self.layouts
  end
  function manager:IsEditModeActive()
    return self.editing
  end
  function manager:HasActiveChanges()
    return self.changed
  end
  function manager:EnterEditMode()
    self.editing = true
    client._RunHooks(self, "EnterEditMode")
  end
  function manager:UpdateLayoutInfo(info)
    self.active = info.activeLayout
    self.changed = false
    client._RunHooks(self, "UpdateLayoutInfo", info)
  end
  function manager:ExitEditMode()
    self.editing = false
    self:UpdateLayoutInfo({ activeLayout = self.active })
    client._RunHooks(self, "ExitEditMode")
  end
  function manager:RevertSystemChanges(viewer)
    client._RunHooks(self, "RevertSystemChanges", viewer)
  end
  function manager:PrepareSystemsForSave()
    client._RunHooks(self, "PrepareSystemsForSave")
  end
  function manager:SaveLayouts()
    self:PrepareSystemsForSave()
    self.changed = false
    if self.switchOnSave then
      self:UpdateLayoutInfo({ activeLayout = self.switchOnSave })
    end
    client._RunHooks(self, "SaveLayouts")
  end
  function manager:ShowNewLayoutDialog(source)
    client._RunHooks(self, "ShowNewLayoutDialog", source)
  end
  function manager:MakeNewLayout(layout, layoutType, name, imported)
    self:UpdateLayoutInfo({ activeLayout = self.active })
    layout.layoutName, layout.layoutType = name, layoutType
    table.insert(self.layouts, layout)
    self:SaveLayouts()
    self:UpdateLayoutInfo({ activeLayout = #self.layouts })
    client._RunHooks(self, "MakeNewLayout", layout, layoutType, name, imported)
  end
  function client.UnitAffectingCombat(unit)
    assert(unit == "player")
    return client.inCombat == true
  end
  function client.issecretvalue(value)
    return false
  end
  for _, name in ipairs(viewers) do
    makeViewer(client, name, manager)
  end
  client._FireEvent("PLAYER_ENTERING_WORLD")
  client._RunPendingTimers()
  return manager
end

local function visibilityMenu(client, viewer)
  local dialog = client.EditModeSystemSettingsDialog
  if not dialog then
    dialog = client.CreateFrame("Frame", "EditModeSystemSettingsDialog")
    dialog.Settings = client.CreateFrame("Frame", nil, dialog)
    dialog.row = client.CreateFrame("Frame", nil, dialog.Settings)
    dialog.row.setting = setting.VisibleSetting
    dialog.row.Dropdown = client.CreateFrame("DropdownButton", nil, dialog.row)
    function dialog:UpdateSettings(system)
      assert(self.attachedToSystem == system)
      client._RunHooks(self, "UpdateSettings", system)
    end
    function dialog:OnSettingValueChanged(key, value)
      assert(key == setting.VisibleSetting and (value == 0 or value == 1 or value == 2))
      local system = self.attachedToSystem
      if system.visibleSetting ~= value then
        system.visibleSetting = value
        system:SetHasActiveChanges(true)
        self:UpdateSettings(system)
        system:UpdateShownState()
      end
    end
    client._FireEvent("COOLDOWN_VIEWER_DATA_LOADED")
  end
  dialog.attachedToSystem = viewer
  dialog:UpdateSettings(viewer)
  local menu = {}
  function menu:CreateRadio(label, selected, choose, value)
    assert(not self[label])
    self[label] = {
      checked = function()
        return selected(value)
      end,
      click = function()
        choose(value)
      end,
    }
  end
  dialog.row.Dropdown._menuGenerator(dialog.row.Dropdown, menu)
  return menu
end

describe("Layout profiles", function()
  it("waits for the active layout, migrates once, and leaves other characters and the original settings intact", function()
    local legacy = {
      maxPerRow = 9,
      utility_hotkeys_show = true,
      essential_feedback_show = false,
      buffs_stacks_offsetX = 17,
      bars_colors = { [32] = { sR = 0.7, sG = 0.1, sB = 0.4, eR = 0.3, eG = 0.9, eB = 0.5 } },
    }
    _WithAddon(legacy, function(ns, client)
      local manager = setup(client)
      expect(next(client.EnhancedCDMDB.profiles)).to_be_nil()
      manager:UpdateLayoutInfo({ activeLayout = 3 })
      expect(ns.db.maxPerRow).to_equal(9)
      expect(ns.db.utility_hotkeys_show).to_equal(true)
      expect(ns.db.essential_feedback_show).to_equal(false)
      expect(ns.db.buffs_stacks_offsetX).to_equal(17)
      expect(ns.db.bars_colors[32].eG).to_equal(0.9)
      client._startCapture()
      client.SlashCmdList.ENHANCEDCDM("rows 12")
      client._stopCapture()
      ns.Settings.SetBarColor(32, "e", 0.5, 0.5, 0.5)
      expect(legacy.bars_colors[32].eG).to_equal(0.9)
      expect(client.EnhancedCDMDB.original.maxPerRow).to_equal(9)
      manager:UpdateLayoutInfo({ activeLayout = 2 })
      expect(ns.db.maxPerRow).to_equal(6)
      expect(next(ns.db.bars_colors)).to_be_nil()
      ns.Settings.Set("maxPerRow", 15)
      _WithAddon(client.EnhancedCDMDB, function(reloaded, other)
        local alt = setup(other, 3)
        expect(reloaded.db.maxPerRow).to_equal(6)
        alt:UpdateLayoutInfo({ activeLayout = 2 })
        expect(reloaded.db.maxPerRow).to_equal(15)
      end)
      _WithAddon(client.EnhancedCDMDB, function(reloaded, same)
        setup(same, 3)
        expect(reloaded.db.maxPerRow).to_equal(12)
        expect(reloaded.db.bars_colors[32].eG).to_equal(0.5)
      end, client.EnhancedCDMCharacterDB)
    end)
  end)

  it("keeps the upgrade pending across a reload until WoW supplies the player's layout", function()
    _WithAddon({ maxPerRow = 14, bars_align = "UP" }, function(_, first)
      local manager = setup(first)
      manager.layouts[4] = { layoutType = types.Override, layoutName = "Temporary" }
      manager:UpdateLayoutInfo({ activeLayout = 4 })
      _WithAddon(first.EnhancedCDMDB, function(ns, client)
        local ready = setup(client, 2)
        expect(ns.db.maxPerRow).to_equal(14)
        expect(ns.db.bars_align).to_equal("UP")
        ready:UpdateLayoutInfo({ activeLayout = 1 })
        expect(ns.db.maxPerRow).to_equal(6)
        ready:UpdateLayoutInfo({ activeLayout = 2 })
        expect(ns.db.maxPerRow).to_equal(14)
      end)
    end)
  end)

  it("reverts one group, saves before switching, and discards unsaved changes on exit", function()
    _WithAddon({ maxPerRow = 8 }, function(ns, client)
      local manager = setup(client, 2)
      manager:EnterEditMode()
      ns.Settings.Set("maxPerRow", 11)
      ns.Settings.Set("essential_hotkeys_show", true)
      ns.Settings.SetBarColor(42, "s", 0.1, 0.2, 0.3)
      expect(client.BuffIconCooldownViewer.changed).to_equal(true)
      expect(manager:HasActiveChanges()).to_equal(true)
      manager:RevertSystemChanges(client.BuffIconCooldownViewer)
      expect(ns.db.maxPerRow).to_equal(8)
      expect(ns.db.essential_hotkeys_show).to_equal(true)
      manager.switchOnSave = 3
      manager:SaveLayouts()
      expect(ns.db.essential_hotkeys_show).to_equal(false)
      expect(ns.db.bars_colors[42]).to_be_nil()
      manager:UpdateLayoutInfo({ activeLayout = 2 })
      ns.Settings.Set("essential_hotkeys_show", false)
      ns.Settings.ClearBarColors()
      manager:ExitEditMode()
      expect(ns.db.essential_hotkeys_show).to_equal(true)
      expect(ns.db.bars_colors[42].sG).to_equal(0.2)
    end)
  end)

  it("refreshes existing icons, pressed key feedback, stack text and bar colors when the active layout changes", function()
    local saved = { essential_hotkeys_show = true, essential_stacks_fontSize = 21, bars_colors = { [44] = { sR = 0.25 } } }
    _WithAddon(saved, function(_, client)
      local manager = setup(client, 2)
      local icon = client.CreateFrame("Frame", nil, client.EssentialCooldownViewer)
      icon.cooldownID, icon.layoutIndex, icon.rangeCheckSpellID = 43, 1, 123
      icon.Applications = { Applications = icon:CreateFontString() }
      local button = client.CreateFrame("Button", "ActionButton1")
      button:SetAttribute("action", 1)
      client._stubActionInfo[1] = { type = "spell", id = 123 }
      client._stubSpellActionButtons[123] = { 1 }
      client._stubBindingKeys.ACTIONBUTTON1 = "Q"
      local bar = client.CreateFrame("Frame", nil, client.BuffBarCooldownViewer)
      bar.cooldownID, bar.layoutIndex = 44, 1
      local fill = client.CreateFrame("StatusBar", nil, bar)
      local texture = {}
      function texture:SetGradient(orientation, startColor, endColor)
        self.red = startColor.r
      end
      fill._statusBarTexture = texture
      client._FireEvent("PLAYER_ENTERING_WORLD")
      button:SetButtonState("PUSHED")
      expect(icon._ecdmPushedTex:IsShown()).to_equal(true)
      manager:UpdateLayoutInfo({ activeLayout = 3 })
      expect(icon._ecdmPushedTex:IsShown()).to_equal(false)
      expect(icon._ecdmHotkeyText._shown).to_equal(false)
      expect(icon.Applications.Applications._fontSize).to_equal(12)
      expect(texture.red).to_equal(1)
      manager:UpdateLayoutInfo({ activeLayout = 2 })
      expect(icon._ecdmHotkeyText._text).to_equal("Q")
      expect(icon._ecdmHotkeyText._shown).to_equal(true)
      expect(icon.Applications.Applications._fontSize).to_equal(21)
      expect(texture.red).to_equal(0.25)
    end)
  end)

  it("starts new and imported layouts at defaults, copies settings independently and follows renames", function()
    _WithAddon({ layout = "DYNAMIC", bars_colors = { [27] = { sR = 0.7 } } }, function(ns, client)
      local manager = setup(client, 2)
      manager:EnterEditMode()
      manager:ShowNewLayoutDialog()
      manager:MakeNewLayout({}, types.Account, "New", false)
      expect(ns.db.layout).to_equal("STATIC")
      expect(next(ns.db.bars_colors)).to_be_nil()
      manager:ShowNewLayoutDialog(manager.layouts[2])
      manager:MakeNewLayout({}, types.Character, "Copy", false)
      expect(ns.db.layout).to_equal("DYNAMIC")
      expect(ns.db.bars_colors[27].sR).to_equal(0.7)
      ns.Settings.SetBarColor(27, "s", 0.3, 0.4, 0.5)
      manager:SaveLayouts()
      manager.layouts[2].layoutName = "Renamed"
      manager:SaveLayouts()
      manager:UpdateLayoutInfo({ activeLayout = 2 })
      expect(ns.db.bars_colors[27].sR).to_equal(0.7)
      manager:MakeNewLayout({}, types.Account, "Raid", true)
      expect(next(ns.db.bars_colors)).to_be_nil()
    end)
  end)

  it("saves a changed preset into its new layout without modifying the preset", function()
    _WithAddon({ utility_align = "RIGHT" }, function(ns, client)
      local manager = setup(client, 1)
      manager:EnterEditMode()
      ns.Settings.Set("utility_align", "LEFT")
      manager:ShowNewLayoutDialog()
      manager:MakeNewLayout({}, types.Account, "Heals", false)
      expect(ns.db.utility_align).to_equal("LEFT")
      manager:UpdateLayoutInfo({ activeLayout = 1 })
      expect(ns.db.utility_align).to_equal("RIGHT")
    end)
  end)

  it("keeps reused layout names independent and ignores color picker callbacks from the previous layout", function()
    _WithAddon({ maxPerRow = 16, bars_colors = { [73] = { sR = 0.2 } } }, function(ns, client)
      local manager = setup(client, 2)
      local bar = client.CreateFrame("Frame")
      bar.cooldownID = 73
      client.CreateFrame("StatusBar", nil, bar)
      local menu = client.MenuUtil.CreateContextMenu(bar, function(_, root)
        root:SetTag("MENU_COOLDOWN_SETTINGS_ITEM")
      end)
      for _, option in ipairs(menu.entries) do
        if option.text == "Set Start Color" then
          option.callback()
        end
      end
      local picker = client.ColorPickerFrame
      picker._rgb = { 0.5, 0.5, 0.5 }
      picker._info.swatchFunc()
      expect(ns.db.bars_colors[73].sR).to_equal(0.5)
      manager:UpdateLayoutInfo({ activeLayout = 1 })
      table.remove(manager.layouts, 2)
      manager:SaveLayouts()
      manager:ShowNewLayoutDialog()
      manager:MakeNewLayout({}, types.Account, "Raid", false)
      picker._info.swatchFunc()
      picker._info.cancelFunc(picker._previous)
      expect(ns.db.maxPerRow).to_equal(6)
      expect(ns.db.bars_colors[73]).to_be_nil()
      expect(client.EnhancedCDMDB.archived[1].settings.bars_colors[73].sR).to_equal(0.5)
    end)
  end)
end)

local function advanceFrame(client, elapsed)
  local updated = false
  for _, frame in ipairs(client._allFrames) do
    local onUpdate = frame:GetScript("OnUpdate")
    if onUpdate and frame:IsVisible() then
      onUpdate(frame, elapsed)
      updated = true
    end
  end
  return updated
end

describe("Cooldown viewer visibility", function()
  it("offers five exclusive options for each group and preserves Blizzard's native selections", function()
    _WithAddon(nil, function(ns, client)
      local manager = setup(client, 2)
      manager:EnterEditMode()
      for _, name in ipairs(viewers) do
        local viewer = client[name]
        viewer.visibleSetting = visibility.InCombat
        local menu = visibilityMenu(client, viewer)
        expect(menu["In Combat"].checked()).to_equal(true)
        menu["Out of Combat"].click()
        expect(viewer.visibleSetting).to_equal(visibility.Always)
        expect(menu["Out of Combat"].checked()).to_equal(true)
        expect(menu.Always.checked()).to_equal(false)
        menu["On Mouseover"].click()
        expect(menu["Out of Combat"].checked()).to_equal(false)
        expect(menu["On Mouseover"].checked()).to_equal(true)
        menu.Hidden.click()
        expect(viewer.visibleSetting).to_equal(visibility.Hidden)
        menu.Always.click()
        expect(menu.Always.checked()).to_equal(true)
        menu["In Combat"].click()
        expect(viewer.visibleSetting).to_equal(visibility.InCombat)
      end
      manager:SaveLayouts()
      manager:ExitEditMode()
      expect(client._GetTickerCount()).to_equal(0)
    end)
  end)

  it("tracks the whole grid while preserving opacity, previews, and independent layout choices", function()
    _WithAddon(nil, function(ns, client)
      local manager = setup(client, 2)
      local buffs = client.BuffIconCooldownViewer
      local utility = client.UtilityCooldownViewer
      buffs.Selection = client.CreateFrame("Frame", nil, buffs)
      for index = 1, 7 do
        local icon = client.CreateFrame("Frame", nil, buffs)
        icon.cooldownID, icon.layoutIndex = index, index
        icon:SetSize(40, 40)
      end
      manager:EnterEditMode()
      visibilityMenu(client, buffs)["On Mouseover"].click()
      visibilityMenu(client, utility)["On Mouseover"].click()
      expect(manager.changed).to_equal(true)
      expect(client._GetTickerCount()).to_equal(0)
      manager:SaveLayouts()
      manager:ExitEditMode()
      client._RunPendingTimers()
      expect(client._GetTickerCount()).to_equal(1)
      expect(utility.alpha).to_equal(0)
      buffs.over = true
      client._TickTimers()
      expect(buffs.bounds[2]).to_equal(-40)
      advanceFrame(client, 0.075)
      expect(buffs.alpha).to_equal(0.375)
      client._TickTimers()
      advanceFrame(client, 0.075)
      expect(buffs.alpha).to_equal(0.75)
      expect(utility.alpha).to_equal(0)
      expect(advanceFrame(client, 0.01)).to_equal(false)
      buffs.over = false
      utility.over = true
      client._TickTimers()
      advanceFrame(client, 0.1)
      expect(buffs.alpha).to_equal(0.375)
      assert(utility.alpha > 0 and utility.alpha < 0.75)
      advanceFrame(client, 0.1)
      expect(buffs.alpha).to_equal(0)
      expect(utility.alpha).to_equal(0.75)
      manager:EnterEditMode()
      expect(buffs.alpha).to_equal(0.75)
      expect(client._GetTickerCount()).to_equal(0)
      utility.opacity = 60
      utility:UpdateSystemSettingOpacity()
      manager:ExitEditMode()
      expect(utility.alpha).to_equal(0.6)
      manager:UpdateLayoutInfo({ activeLayout = 3 })
      expect(buffs.alpha).to_equal(0.75)
      expect(client._GetTickerCount()).to_equal(0)
      manager:UpdateLayoutInfo({ activeLayout = 2 })
      expect(buffs.alpha).to_equal(0)
      local replacement = makeViewer(client, "BuffIconCooldownViewer", manager)
      client._FireEvent("PLAYER_ENTERING_WORLD")
      expect(replacement.alpha).to_equal(0)
      expect(buffs.alpha).to_equal(0.75)
      buffs:UpdateShownState()
      client._TickTimers()
      expect(buffs.alpha).to_equal(0.75)
    end)
  end)

  it("reverses a partial hover fade without jumping and stops fading when Edit Mode opens", function()
    _WithAddon({ utility_visibility = "MOUSEOVER" }, function(_, client)
      local manager = setup(client, 2)
      local viewer = client.UtilityCooldownViewer
      viewer.over = true
      client._TickTimers()
      advanceFrame(client, 0.09)
      local partial = viewer.alpha
      assert(partial > 0 and partial < 0.75)
      viewer.over = false
      client._TickTimers()
      expect(viewer.alpha).to_equal(partial)
      advanceFrame(client, 0.05)
      assert(viewer.alpha > 0 and viewer.alpha < partial)
      manager:EnterEditMode()
      expect(viewer.alpha).to_equal(0.75)
      expect(advanceFrame(client, 0.3)).to_equal(false)
      manager:ExitEditMode()
      expect(viewer.alpha).to_equal(0)
    end)
  end)

  it("hands restricted mouse checks to WoW and resumes fading when checks are readable", function()
    _WithAddon({ utility_visibility = "MOUSEOVER" }, function(_, client)
      setup(client, 2)
      local viewer = client.UtilityCooldownViewer
      local restricted = {}
      function client.issecretvalue(value)
        return value == restricted
      end
      function viewer:IsMouseOver()
        return self.over
      end
      function viewer:SetAlphaFromBoolean(value, on, off)
        assert(value == restricted and on == 0.75 and off == 0)
        self.alpha = off
      end
      viewer.over = true
      client._TickTimers()
      advanceFrame(client, 0.05)
      viewer.over = restricted
      client._TickTimers()
      advanceFrame(client, 0.2)
      expect(viewer.alpha).to_equal(0)
      viewer.over = false
      client._TickTimers()
      viewer.over = true
      client._TickTimers()
      advanceFrame(client, 0.075)
      expect(viewer.alpha).to_equal(0.375)
    end)
  end)

  it("hides out-of-combat groups during combat and restores tooltip preferences and settings previews", function()
    _WithAddon(nil, function(ns, client)
      local manager = setup(client, 2)
      local viewer = client.EssentialCooldownViewer
      local item = client.CreateFrame("Frame", nil, viewer)
      function item:SetTooltipsShown() end
      function item:CanChangeProtectedState()
        return true
      end
      function item:SetMouseMotionEnabled(enabled)
        self.motion = enabled
      end
      manager:EnterEditMode()
      visibilityMenu(client, viewer)["Out of Combat"].click()
      manager:SaveLayouts()
      manager:ExitEditMode()
      expect(viewer.alpha).to_equal(0.75)
      client.inCombat = true
      viewer:UpdateShownState()
      expect(viewer.alpha).to_equal(0)
      expect(item.motion).to_equal(false)
      expect(client.UtilityCooldownViewer.alpha).to_equal(0.75)
      local preview = client.CreateFrame("Frame", "CooldownViewerSettings")
      viewer:UpdateShownState()
      expect(viewer.alpha).to_equal(0.75)
      expect(item.motion).to_equal(true)
      preview:Hide()
      viewer:UpdateShownState()
      expect(viewer.alpha).to_equal(0)
      viewer.tooltipsShown = false
      client.inCombat = false
      viewer:UpdateShownState()
      expect(viewer.alpha).to_equal(0.75)
      expect(item.motion).to_equal(false)
      expect(client._GetTickerCount()).to_equal(0)
    end)
  end)
end)
