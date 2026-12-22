UserSettings = UserSettings or {}
UserSettings.Client = UserSettings.Client or {}

local isSettingsOpen = false
local performanceMode = nil
local userLayout = {}
local userSettings = {}

function UserSettings.Client.Get(key)
  if not key then
    return userSettings
  end

  return userSettings and userSettings[key]
end

function UserSettings.Client.GetLayout(key)
  if not key then
    return userLayout
  end

  return userLayout and userLayout[key]
end

function UserSettings.Client.IsOpen()
  return isSettingsOpen
end

function UserSettings.Client.GetAllHudSettings()
  local defaultData
  local fileData = LoadResourceFile(GetCurrentResourceName(), Config.DefaultSettingsData)

  if fileData and fileData ~= "" then
    defaultData = json.decode(fileData)
  else
    print(("Default settings error: Could not find %s file"):format(Config.DefaultSettingsData))
  end

  local defaultLayout
  local defaultSettings

  if defaultData and type(defaultData) == "table" then
    defaultLayout = defaultData.layout
    defaultSettings = defaultData.settings
  end

  local prefix = Config.DefaultSettingsKvpPrefix or "hud-"

  if Config.DevDeleteAllUserSettingsOnStart then
    DeleteResourceKvp(("%slayout"):format(prefix))
    DeleteResourceKvp(("%ssettings"):format(prefix))
  end

  local layout = defaultLayout or {}
  local savedLayout = json.decode(GetResourceKvpString(("%slayout"):format(prefix)) or "{}")

  if Config.AllowUsersToEditLayout and next(savedLayout) ~= nil then
    layout = savedLayout
  end

  userLayout = layout

  local settings = defaultSettings or {}
  local savedSettings = json.decode(GetResourceKvpString(("%ssettings"):format(prefix)) or "{}")

  if Config.AllowPlayersToEditSettings and next(savedSettings) ~= nil then
    settings = savedSettings
  end

  if savedSettings and savedSettings.performanceMode then
    settings.performanceMode = savedSettings.performanceMode
    performanceMode = savedSettings.performanceMode
  end

  userSettings = settings

  return layout, settings, defaultData
end

RegisterCommand(Config.OpenSettingsCommand or "settings", function()
  VehicleControls.Client.Toggle(false)
  DisplayRadar(false)
  TriggerScreenblurFadeIn(500)
  SetNuiFocus(true, true)
  SendNUIMessage({ type = "showSettings" })
  isSettingsOpen = true
end)

RegisterNUICallback("close-settings", function(_, cb)
  isSettingsOpen = false
  TriggerScreenblurFadeOut(500)
  SetNuiFocus(false, false)
  Radar.Client.DisplayConditionally()
  cb(true)
end)

RegisterNUICallback("save-hud-layout", function(layoutData, cb)
  if not Utils.Client.IsRunning() or not layoutData then
    return cb(false)
  end

  local radarStyle = UserSettings.Client.Get("radarStyle") or "rounded"
  local minimapData = layoutData[("%sMinimap"):format(radarStyle)]

  local left, top, width, height = Radar.Client.SetMaskAndPosition(
    radarStyle,
    minimapData and minimapData.offset and minimapData.offset.offsetX,
    minimapData and minimapData.offset and minimapData.offset.offsetY,
    minimapData and minimapData.dimensions and minimapData.dimensions.width,
    minimapData and minimapData.dimensions and minimapData.dimensions.height,
    UserSettings.Client.Get("ignoreAspectRatioLimit"),
    UserSettings.Client.Get("showNorthBlip")
  )

  local prefix = Config.DefaultSettingsKvpPrefix or "hud-"
  SetResourceKvp(("%slayout"):format(prefix), json.encode(layoutData))
  userLayout = layoutData

  cb({
    bounds = {
      left = left,
      top = top,
      width = width,
      height = height
    }
  })
end)

RegisterNUICallback("save-hud-settings", function(settingsData, cb)
  if not Utils.Client.IsRunning() or not settingsData then
    return cb(false)
  end

  local radarChanged = (
    settingsData.radarStyle ~= UserSettings.Client.Get("radarStyle") or
    settingsData.ignoreAspectRatioLimit ~= UserSettings.Client.Get("ignoreAspectRatioLimit") or
    settingsData.showNorthBlip ~= UserSettings.Client.Get("showNorthBlip")
  )

  local response = false

  if radarChanged then
    local minimapData = UserSettings.Client.GetLayout(("%sMinimap"):format(settingsData.radarStyle))
    local left, top, width, height = Radar.Client.SetMaskAndPosition(
      settingsData.radarStyle or "rounded",
      minimapData and minimapData.offset and minimapData.offset.offsetX,
      minimapData and minimapData.offset and minimapData.offset.offsetY,
      minimapData and minimapData.dimensions and minimapData.dimensions.width,
      minimapData and minimapData.dimensions and minimapData.dimensions.height,
      settingsData.ignoreAspectRatioLimit or false,
      settingsData.showNorthBlip or false
    )

    response = {
      bounds = {
        left = left,
        top = top,
        width = width,
        height = height
      }
    }
  end

  local prefix = Config.DefaultSettingsKvpPrefix or "hud-"
  SetResourceKvp(("%ssettings"):format(prefix), json.encode(settingsData))
  userSettings = settingsData

  if Utils.Client.IsRunning() then
    local newPerformanceMode = settingsData and settingsData.performanceMode

    if newPerformanceMode ~= performanceMode then
      performanceMode = newPerformanceMode
      Utils.Client.RestartThreads()

      if isSettingsOpen then
        DisplayRadar(false)
      end
    end
  end

  cb(response)
end)
