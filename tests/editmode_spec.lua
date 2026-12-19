-- Tests for Edit Mode integration hooks and frame scoping
local ns = _G._test_ns

local function makeManager()
  local manager = CreateFrame("Frame")
  manager.SelectSystem = function() end
  manager.ClearSelectedSystem = function() end
  manager.ExitEditMode = function() end
  _G.EditModeManagerFrame = manager
  return manager
end

local function makeDialog()
  local dialog = CreateFrame("Frame", "EditModeSystemSettingsDialog")
  dialog.UpdateSettings = function() end
  dialog.Border = CreateFrame("Frame", nil, dialog)
  dialog.Settings = CreateFrame("Frame", nil, dialog)
  dialog.Settings.Layout = function(self)
    self._layoutCalled = true
  end
  dialog._shown = true
  return dialog
end

local function countHooks(frame, method)
  local hooks = frame and frame._secureHooks and frame._secureHooks[method]
  return hooks and #hooks or 0
end

local function countEnhancedGlobals()
  local count = 0
  for key in pairs(_G) do
    if type(key) == "string" and key:match("^EnhancedCDM") then
      count = count + 1
    end
  end
  return count
end

describe("Edit Mode hook installation", function()
  it("reports partial setup errors and resumes without duplicating manager hooks", function()
    _WithAddon(nil, function(addon, client)
      local manager = client.CreateFrame("Frame")
      manager.SelectSystem = function() end
      manager.ClearSelectedSystem = function() end
      manager.ExitEditMode = function() end
      client.EditModeManagerFrame = manager
      local hook = client.hooksecurefunc
      client.hooksecurefunc = function(target, method, callback)
        if target == manager and method == "ExitEditMode" then
          error("injected Edit Mode hook failure")
        end
        hook(target, method, callback)
      end
      local ok, message = pcall(addon.SetupEditMode)
      expect(ok).to_equal(false)
      expect(message:find("injected Edit Mode hook failure", 1, true)).to_be_truthy()
      client.hooksecurefunc = hook
      addon.SetupEditMode()
      expect(#manager._secureHooks.SelectSystem).to_equal(1)
      expect(#manager._secureHooks.ExitEditMode).to_equal(1)
      local replacement = client.CreateFrame("Frame")
      replacement.SelectSystem = function() end
      replacement.ClearSelectedSystem = function() end
      replacement.ExitEditMode = function() end
      client.EditModeManagerFrame = replacement
      addon.SetupEditMode()
      expect(#replacement._secureHooks.SelectSystem).to_equal(1)
      client._RunHooks(manager, "ExitEditMode")
      expect(client._GetPendingTimerCount()).to_equal(0)
    end)
  end)

  it("installs dialog hooks when the dialog appears after manager setup", function()
    local manager = makeManager()
    _G.EditModeSystemSettingsDialog = nil

    ns.SetupEditMode()
    expect(countHooks(manager, "SelectSystem")).to_equal(1)

    local dialog = makeDialog()
    ns.SetupEditMode()

    expect(countHooks(dialog, "UpdateSettings")).to_equal(1)
  end)

  it("does not duplicate manager hooks on repeated setup", function()
    local manager = _G.EditModeManagerFrame
    local before = countHooks(manager, "SelectSystem")

    ns.SetupEditMode()

    expect(countHooks(manager, "SelectSystem")).to_equal(before)
  end)
end)

local function findAttachedFrame(relativeTo, frameType, point, relativePoint)
  relativePoint = relativePoint or point

  for _, frame in ipairs({ UIParent:GetChildren() }) do
    local anchor = frame._anchors and frame._anchors[point]
    if frame:GetObjectType() == frameType and anchor and anchor.relativeTo == relativeTo and anchor.relativePoint == relativePoint then
      return frame
    end
  end

  error("missing " .. frameType .. " anchored from " .. point .. " to " .. relativePoint)
end

local function expectCornerButton(toggle, frame, atlas)
  local anchor = toggle._anchors.TOPLEFT
  expect(anchor.relativeTo).to_equal(frame)
  expect(anchor.relativePoint).to_equal("TOPLEFT")
  expect(anchor.offsetX).to_equal(0)
  expect(anchor.offsetY).to_equal(0)
  expect(toggle:GetNormalTexture().atlas).to_equal(atlas)
  expect(toggle:GetPushedTexture().atlas).to_equal(atlas .. "-Pressed")

  for _, texture in ipairs({ toggle:GetNormalTexture(), toggle:GetPushedTexture() }) do
    expect(texture.left).to_equal(1)
    expect(texture.right).to_equal(0)
    expect(texture.top).to_equal(0)
    expect(texture.bottom).to_equal(1)
  end
end

describe("Edit Mode panel toggle", function()
  it("shares one unnamed toggle across cooldown groups and resets it on Edit Mode exit", function()
    local manager = makeManager()
    local dialog = makeDialog()
    local before = countEnhancedGlobals()
    ns.SetupEditMode()

    local function selectSystem(viewer)
      dialog.attachedToSystem = viewer
      _RunHooks(manager, "SelectSystem", viewer)
    end

    for _, kind in ipairs(ns.ViewerKinds) do
      _G[kind.global] = CreateFrame("Frame")
      ns[kind.key] = _G[kind.global]
    end

    selectSystem(ns.viewer)
    local wrapper = findAttachedFrame(dialog, "Frame", "BOTTOMRIGHT")
    local toggle = findAttachedFrame(wrapper, "Button", "TOPLEFT")
    toggle:GetScript("OnClick")(toggle, "LeftButton")
    selectSystem(CreateFrame("Frame"))
    expect(toggle:IsShown()).to_equal(false)
    expect(dialog.Border:IsShown()).to_equal(true)

    for _, kind in ipairs(ns.ViewerKinds) do
      selectSystem(ns[kind.key])
      expect(toggle:IsShown()).to_equal(true)
      expect(toggle._anchors.TOPLEFT.relativeTo).to_equal(dialog)
      expect(dialog.Border:IsShown()).to_equal(true)
    end
    expect(countEnhancedGlobals()).to_equal(before)

    _RunHooks(manager, "ClearSelectedSystem")
    expect(toggle:IsShown()).to_equal(false)
    selectSystem(ns.essentialViewer)
    expect(dialog.Border:IsShown()).to_equal(true)
    _RunHooks(manager, "ExitEditMode")
    expect(toggle:IsShown()).to_equal(false)
    selectSystem(ns.utilityViewer)
    expect(toggle._anchors.TOPLEFT.relativeTo).to_equal(wrapper)
    expect(dialog.Border:IsShown()).to_equal(false)
  end)

  it("moves the mirrored arrow button with the outer left corner and preserves edits", function()
    local manager = makeManager()
    local dialog = makeDialog()
    _G.BuffIconCooldownViewer = CreateFrame("Frame")
    ns.viewer = _G.BuffIconCooldownViewer
    dialog.attachedToSystem = ns.viewer
    ns.SetupEditMode()
    _RunHooks(manager, "SelectSystem", ns.viewer)

    local panel = findAttachedFrame(dialog, "Frame", "TOPRIGHT", "TOPLEFT")
    local wrapper = findAttachedFrame(dialog, "Frame", "BOTTOMRIGHT")
    local toggle = findAttachedFrame(wrapper, "Button", "TOPLEFT")
    expect(toggle:GetWidth()).to_equal(24)
    expect(toggle:GetHeight()).to_equal(24)
    expect(toggle._highlightAtlas).to_equal("RedButton-Highlight")
    expectCornerButton(toggle, wrapper, "RedButton-Condense")
    expect(dialog.Border:IsShown()).to_equal(false)

    local columns = panel.perRowSteppers
    columns._callbacks.OnValueChanged.callback(columns, 9)
    toggle:GetScript("OnEnter")(toggle)
    expect(GameTooltip:GetText()).to_equal("Collapse Enhanced CDM")
    toggle:GetScript("OnClick")(toggle, "LeftButton")
    expect(GameTooltip:IsShown()).to_equal(false)
    _RunHooks(dialog, "UpdateSettings", ns.viewer)
    expect(panel:IsShown()).to_equal(false)
    expect(wrapper:IsShown()).to_equal(false)
    expect(dialog:IsShown()).to_equal(true)
    expect(dialog.Border:IsShown()).to_equal(true)
    expect(toggle:IsShown()).to_equal(true)
    expectCornerButton(toggle, dialog, "RedButton-Expand")

    toggle:GetScript("OnEnter")(toggle)
    expect(GameTooltip:GetText()).to_equal("Expand Enhanced CDM")
    toggle:GetScript("OnLeave")(toggle)
    expect(GameTooltip:IsShown()).to_equal(false)
    toggle:GetScript("OnClick")(toggle, "LeftButton")
    expect(panel:IsShown()).to_equal(true)
    expect(wrapper:IsShown()).to_equal(true)
    expect(dialog.Border:IsShown()).to_equal(false)
    expectCornerButton(toggle, wrapper, "RedButton-Condense")
    expect(columns.Slider._value).to_equal(9)

    toggle:GetScript("OnEnter")(toggle)
    dialog:Hide()
    expect(GameTooltip:IsShown()).to_equal(false)
    expect(toggle:IsShown()).to_equal(false)
    expect(panel:IsShown()).to_equal(false)
    expect(wrapper:IsShown()).to_equal(false)
    expect(dialog.Border:IsShown()).to_equal(true)
  end)
end)
