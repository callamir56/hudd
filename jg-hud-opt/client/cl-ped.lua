Ped = Ped or {}
Ped.Client = Ped.Client or {}

local GetGameplayCamRot = GetGameplayCamRot
local GetEntityHeading = GetEntityHeading
local GetEntityCoords = GetEntityCoords
local GetStreetNameAtCoord = GetStreetNameAtCoord
local GetStreetNameFromHashKey = GetStreetNameFromHashKey
local GetNameOfZone = GetNameOfZone
local GetLabelText = GetLabelText
local GetEntityHealth = GetEntityHealth
local GetPedArmour = GetPedArmour
local GetPlayerSprintStaminaRemaining = GetPlayerSprintStaminaRemaining
local IsEntityInWater = IsEntityInWater
local GetPlayerUnderwaterTimeRemaining = GetPlayerUnderwaterTimeRemaining
local NetworkIsPlayerTalking = NetworkIsPlayerTalking
local GetClockHours = GetClockHours
local GetClockMinutes = GetClockMinutes
local GetPlayerMaxStamina = GetPlayerMaxStamina

local pedHeadshotHandle

local function cleanupPedHeadshot()
  if pedHeadshotHandle and IsPedheadshotValid(pedHeadshotHandle) then
    UnregisterPedheadshot(pedHeadshotHandle)
  end

  pedHeadshotHandle = nil
end

local function getBase64PedHeadshot()
  if GetResourceState("MugShotBase64") ~= "started" then
    return false
  end

  local success, mugshot = pcall(function()
    return exports["MugShotBase64"]:GetMugShotBase64(cache.ped, false)
  end)

  if success and mugshot and mugshot ~= "" then
    return mugshot
  end

  return false
end

local function getCurrentTime()
  if UserSettings.Client.Get("playerInfoTime") == "local" then
    local _, _, hours, minutes = GetLocalTime()
    return ("%02d:%02d"):format(hours, minutes)
  end

  return ("%02d:%02d"):format(GetClockHours(), GetClockMinutes())
end

local function getCompassHeading()
  if UserSettings.Client.Get("compassFollowCamera") then
    local camRot = GetGameplayCamRot(0)
    return (camRot.z + 360.0) % 360.0
  end

  return GetEntityHeading(cache.ped)
end

local function getStreetName(streetHash)
  return (Config.CustomStreetNames and Config.CustomStreetNames[streetHash & 0xFFFFFFFF])
    or GetStreetNameFromHashKey(streetHash)
    or "Unknown"
end

local function getStreetNamesAtCoords(coords)
  local mainStreet, crossStreet = GetStreetNameAtCoord(coords.x, coords.y, coords.z)

  if mainStreet == 0 and crossStreet == 0 then
    return false
  end

  local mainStreetName = getStreetName(mainStreet)
  local fullStreetName = mainStreetName

  if crossStreet > 0 then
    fullStreetName = ("%s / %s"):format(mainStreetName, getStreetName(crossStreet))
  end

  return mainStreetName, fullStreetName
end

local function getSpeedLimitForStreet(streetName)
  if not streetName or type(Config.SpeedLimits) ~= "table" then
    return false
  end

  return Config.SpeedLimits[streetName] or false
end

local function getCardinalDirection()
  local heading = getCompassHeading()
  local directions = {"N", "NW", "W", "SW", "S", "SE", "E", "NE"}
  local index = math.floor((heading + 22.5) / 45) + 1

  if index > 8 then
    index = 1
  end

  return directions[index], heading
end

local function getZoneName(zoneName)
  return (Config.CustomZoneNames and Config.CustomZoneNames[zoneName]) or GetLabelText(zoneName)
end

local function getZoneAtCoords(coords)
  local zoneName = GetNameOfZone(coords.x, coords.y, coords.z)
  local displayName = getZoneName(zoneName)

  if displayName == "NULL" or not displayName then
    return zoneName
  end

  return displayName
end

function Ped.Client.GenerateHeadshot()
  if not Config.ShowComponents.pedAvatar then
    return false
  end

  lib.waitFor(function()
    return cache.ped and DoesEntityExist(cache.ped)
  end, nil, 5000)

  local base64Mugshot = getBase64PedHeadshot()
  if base64Mugshot then
    return base64Mugshot
  end

  cleanupPedHeadshot()

  pedHeadshotHandle = RegisterPedheadshot(cache.ped)

  lib.waitFor(function()
    return IsPedheadshotReady(pedHeadshotHandle) and IsPedheadshotValid(pedHeadshotHandle)
  end, "Could not load ped headshot", 5000)

  local txdString = GetPedheadshotTxdString(pedHeadshotHandle)
  local mugshotUrl = ("https://nui-img/%s/%s?t=%s"):format(txdString, txdString, GetGameTimer())

  return mugshotUrl
end

AddEventHandler("onResourceStop", function(resourceName)
  if resourceName == GetCurrentResourceName() then
    cleanupPedHeadshot()
  end
end)

local function getUpdateInterval()
  local performanceMode = UserSettings.Client.Get("performanceMode")

  if performanceMode == "ultra" then
    return 50
  elseif performanceMode == "performance" then
    return 250
  elseif performanceMode == "lowResmon" then
    return 1000
  end

  -- Default to lowResmon behaviour when no mode is set
  return 1000
end

local isTalkingThreadRunning = false

function Ped.Client.CreateIsTalkingThread()
  if isTalkingThreadRunning then
    return
  end

  isTalkingThreadRunning = true

  -- 500ms is imperceptible for a mic indicator; was 200ms
  CreateThread(function()
    local lastTalking = false

    while Utils.Client.IsRunning() do
      local talking = NetworkIsPlayerTalking(cache.playerId)

      -- Only send NUI message when state actually changes, or every ~2s to keep NUI in sync
      if talking ~= lastTalking then
        lastTalking = talking
        SendNUIMessage({
          type = "isTalking",
          isTalking = talking
        })
      end

      Wait(500)
    end

    isTalkingThreadRunning = false
  end)
end

local isPlayerThreadRunning = false
local isPlayerDead = false
local deathCheckCounter = 0

function Ped.Client.CreatePlayerThread()
  if isPlayerThreadRunning then
    return
  end

  isPlayerThreadRunning = true

  Framework.Client.CreateEventListeners()
  local updateInterval = getUpdateInterval()

  CreateThread(function()
    while Utils.Client.IsRunning() do
      if not cache.ped then
        break
      end

      if deathCheckCounter == 0 then
        isPlayerDead = Framework.Client.IsPlayerDead()
        deathCheckCounter = 5
      else
        deathCheckCounter = deathCheckCounter - 1
      end

      local health = isPlayerDead and 0 or (GetEntityHealth(cache.ped) - 100)
      local armour = GetPedArmour(cache.ped)
      local oxygen = 100

      if isPlayerDead then
        oxygen = 0
      elseif IsEntityInWater(cache.ped) then
        if IsPedSwimmingUnderWater(cache.ped) then
          oxygen = GetPlayerUnderwaterTimeRemaining(cache.playerId) * 10
        else
          oxygen = GetPlayerStamina(cache.playerId)
        end
      elseif not cache.vehicle then
        local stamina = math.max(0, GetPlayerSprintStaminaRemaining(cache.playerId))
        local maxStamina = GetPlayerMaxStamina(cache.playerId)
        oxygen = (1 - (stamina / maxStamina)) * 100
      end

      local coords = GetEntityCoords(cache.ped)
      local cardinalDirection, heading = getCardinalDirection()
      local mainStreet, fullStreet = getStreetNamesAtCoords(coords)
      local areaName = getZoneAtCoords(coords)

      SendNUIMessage({
        type = "pedData",
        pedData = {
          health = health,
          armour = armour,
          food = Framework.CachedPlayerData.hunger or false,
          water = Framework.CachedPlayerData.thirst or false,
          oxygen = oxygen or false,
          stress = Framework.CachedPlayerData.stress or false,
          job = Framework.CachedPlayerData.job,
          gang = Framework.CachedPlayerData.gang,
          time = getCurrentTime(),
          playerId = cache.serverId,
          cash = Framework.CachedPlayerData.cash,
          bank = Framework.CachedPlayerData.bank,
          dirtyMoney = Framework.CachedPlayerData.dirtyMoney,
          micRange = Framework.CachedPlayerData.micRange,
          radioActive = Framework.CachedPlayerData.radioActive,
          radioChannel = LocalPlayer.state.radioChannel or 0,
          voiceModes = Framework.CachedPlayerData.voiceModes,
          cardinalDirection = cardinalDirection,
          heading = heading,
          streetName = fullStreet or areaName,
          areaName = areaName,
          nearestPostal = NearestPostal.Client.Get(coords),
          speedLimit = getSpeedLimitForStreet(mainStreet)
        }
      })

      Wait(updateInterval)
    end

    isPlayerThreadRunning = false
  end)
end
