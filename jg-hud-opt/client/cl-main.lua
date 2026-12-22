Utils = Utils or {}
Utils.Client = Utils.Client or {}

local isNuiReady = false
local nuiScreenResolution = {}
local isHudRunning = false
local isHudVisible = true
local isPauseMenuThreadRunning = false
local isInitializing = false

Locale = Locales[Config.Locale or "en"]

function Utils.Client.DebugPrint(message)
  if Config.Debug then
    print(("[JG HUD Debug]: %s"):format(message))
  end
end

function Utils.Client.IsRunning()
  return isHudRunning
end

function Utils.Client.IsVisible()
  return isHudVisible
end

function Utils.Client.SetRunning(running)
  isHudRunning = running
end

function Utils.Client.GetVehicleType(vehicle)
  if not DoesEntityExist(vehicle) or not IsEntityAVehicle(vehicle) then
    return nil
  end

  local model = GetEntityModel(vehicle)

  if IsThisModelABoat(model) or IsThisModelAJetski(model) then
    return "sea"
  elseif IsThisModelAHeli(model) or IsThisModelAPlane(model) then
    return "air"
  elseif IsThisModelATrain(model) then
    return "train"
  elseif IsThisModelABicycle(model) then
    return "bicycle"
  end

  return "land"
end

function Utils.Client.IsVehicleElectric(vehicle)
  if not vehicle or vehicle == 0 then
    return false
  end

  local vehicleName = GetEntityArchetypeName(vehicle)

  if GetGameBuildNumber() >= 3258 then
    if Citizen.InvokeNative(0x1FDE91D481B33EF9, GetEntityModel(vehicle)) == 1 then
      return true
    end
  end

  return lib.table.contains(Config.ElectricVehicles or {}, vehicleName)
end

function Utils.Client.GetScreenResolution()
  if nuiScreenResolution.width and nuiScreenResolution.height then
    return nuiScreenResolution.width, nuiScreenResolution.height
  end

  return GetActualScreenResolution()
end

function Utils.Client.GetAspectRatio()
  if nuiScreenResolution.width and nuiScreenResolution.height then
    return nuiScreenResolution.width / nuiScreenResolution.height
  end

  return GetAspectRatio(false)
end

local function toggleHudVisibility(visible)
  isHudVisible = visible

  if not visible then
    SetMinimapClipType(0)
    DisplayRadar(false)
    SendNUIMessage({ type = "hideHud" })
    return
  end

  SetMinimapClipType(UserSettings.Client.Get("radarStyle") == "circular" and 1 or 0)
  Radar.Client.DisplayConditionally()
  SendNUIMessage({ type = "showHud" })
end

local function createPauseMenuThread()
  if isPauseMenuThreadRunning then
    return
  end

  isPauseMenuThreadRunning = true
  local wasPauseMenuActive = IsPauseMenuActive()

  CreateThread(function()
    while isHudRunning do
      Wait(1000)

      local isPauseMenuActive = IsPauseMenuActive()
      if wasPauseMenuActive ~= isPauseMenuActive then
        wasPauseMenuActive = isPauseMenuActive
        toggleHudVisibility(not isPauseMenuActive)
      end
    end

    isPauseMenuThreadRunning = false
  end)
end

local function applyRadarSettings(layoutData, settingsData)
  local radarStyle = (settingsData and settingsData.radarStyle) or "rounded"
  local minimapData

  if layoutData then
    minimapData = layoutData[("%sMinimap"):format(radarStyle)]
  end

  local left, top, width, height = Radar.Client.SetMaskAndPosition(
    radarStyle,
    minimapData and minimapData.offset and minimapData.offset.offsetX,
    minimapData and minimapData.offset and minimapData.offset.offsetY,
    minimapData and minimapData.dimensions and minimapData.dimensions.width,
    minimapData and minimapData.dimensions and minimapData.dimensions.height,
    settingsData and settingsData.ignoreAspectRatioLimit,
    settingsData and settingsData.showNorthBlip
  )

  Radar.Client.DisplayConditionally()
  return left, top, width, height
end

function Utils.Client.StartThreads()
  if isHudRunning then
    return
  end

  isHudRunning = true

  Radar.Client.CreateRadarThread()
  Radar.Client.CreateHideHudComponentsThread()
  Ped.Client.CreateIsTalkingThread()
  Ped.Client.CreatePlayerThread()
  createPauseMenuThread()
  Weapons.Client.CheckOnLoad()
  Vehicle.Client.CheckOnLoad()
  Trains.Client.CheckOnLoad()
end

function Utils.Client.RestartThreads()
  isHudRunning = false
  Wait(100)
  Utils.Client.StartThreads()
end

local function initializeHud()
  if isHudRunning or isInitializing then
    return
  end

  isInitializing = true

  lib.waitFor(function()
    return cache.ped and isNuiReady
  end, "NUI wasn't ready or ped wasn't available; JG HUD has aborted initialisation!", 1000000)

  local layoutData, settingsData, defaultSettings = UserSettings.Client.GetAllHudSettings()
  Utils.Client.DebugPrint("1. Settings loaded")

  local left, top, width, height = applyRadarSettings(layoutData, settingsData)
  Utils.Client.DebugPrint("2. Minimap/radar loaded")

  local mugshot = Ped.Client.GenerateHeadshot()
  Utils.Client.DebugPrint("3. Ped headshot loaded/skipped successfully")

  local weaponData = Weapons.Client.GetData()
  Utils.Client.DebugPrint("4. Weapon data retrieved/skipped successfully")

  Utils.Client.DebugPrint("5. Sending initHud NUI event...")
  SendNUIMessage({
    type = "initHud",
    bounds = {
      left = left,
      top = top,
      width = width,
      height = height
    },
    isMinimapShowing = not IsRadarHidden(),
    showMinimapOnFoot = Config.ShowMinimapOnFoot,
    showCompassOnFoot = Config.ShowCompassOnFoot,
    mugshot = mugshot,
    weaponData = weaponData,
    layout = layoutData,
    settings = settingsData,
    defaultAllSettings = defaultSettings,
    showComponents = Config.ShowComponents,
    speedMeasurement = Config.SpeedMeasurement,
    distanceMeasurement = Config.DistanceMeasurement,
    allowLayoutEditing = Config.AllowUsersToEditLayout,
    allowSettingsEditing = Config.AllowPlayersToEditSettings,
    allowServerLogoEditing = Config.AllowServerLogoEditing,
    currency = Config.Currency,
    numberFormat = Config.NumberFormat,
    locale = Locale
  })

  Utils.Client.DebugPrint("6. Sent initHud NUI event")
  Wait(100)

  isInitializing = false
  Utils.Client.StartThreads()
  Utils.Client.DebugPrint("7. Started threads")
end

local function shutdownHud()
  if not isHudRunning then
    return
  end

  isHudRunning = false
  SendNUIMessage({ type = "unmountHud" })
end

RegisterNUICallback("get-bounds", function(data, cb)
  Utils.Client.DebugPrint(json.encode(data))
  nuiScreenResolution = data or {}

  local layoutData, settingsData = UserSettings.Client.GetAllHudSettings()
  local left, top, width, height = applyRadarSettings(layoutData, settingsData)

  cb({
    left = left,
    top = top,
    width = width,
    height = height
  })
end)

RegisterNUICallback("on-nui-ready", function(data, cb)
  nuiScreenResolution = data or {}
  isNuiReady = true

  Utils.Client.DebugPrint("NUI ready")
  Utils.Client.DebugPrint(json.encode(data))

  cb(true)
end)

CreateThread(function()
  Framework.Client.SetupPlayerLoginListeners()
  AddStateBagChangeHandler("jgHudPlayerLoggedIn", ("player:%s"):format(cache.serverId), function(_, _, loggedIn)
    if loggedIn then
      initializeHud()
    else
      shutdownHud()
    end
  end)

  if LocalPlayer.state.jgHudPlayerLoggedIn then
    initializeHud()
  end
end)

RegisterCommand(Config.ToggleHudCommand or "togglehud", function()
  toggleHudVisibility(not isHudVisible)
end)

exports("toggleHud", function(visible)
  toggleHudVisibility(visible)
end)

RegisterNetEvent("jg-hud:client:toggle-hud", function(visible)
  toggleHudVisibility(visible)
end)

if Config.CustomNamesShouldUpdateGameTextEntries then
  for hash, name in pairs(Config.CustomStreetNames) do
    AddTextEntryByHash(hash, name)
  end

  for zoneName, displayName in pairs(Config.CustomZoneNames) do
    AddTextEntryByHash(joaat(zoneName), displayName)
  end
end
