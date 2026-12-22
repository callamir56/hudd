Indicators = Indicators or {}
Indicators.Client = Indicators.Client or {}

local enableIndicatorCoronas = true
local enableAutoCancel = true

local CORONA = {
  size = 1.15,
  red = 255,
  green = 90,
  blue = 0,
  alpha = 145,
  intensity = 0.55,
  dayAlpha = 255,
  dayIntensity = 1.65,
  zBias = 0.2,
  viewThreshold = 0.0,
  innerAngle = 0.0,
  outerAngle = 180.0,
  flags = 0
}

local TAILLIGHT_CORONA = {
  red = 255,
  green = 35,
  blue = 0
}

local INDICATOR_BONES = {
  [1] = {"indicator_rf", "indicator_rr"},
  [2] = {"indicator_lf", "indicator_lr"}
}

local REAR_INDICATOR_BONES = {
  [1] = {"indicator_rr"},
  [2] = {"indicator_lr"}
}

local TAILLIGHT_BONES = {
  [1] = {"taillight_r"},
  [2] = {"taillight_l"}
}

local AUTO_CANCEL = {
  minTurnDegrees = 50.0,
  minCancelSpeed = 0.75,
  maxSettledHeadingChange = 0.75,
  settledTicks = 6,
  minActiveMs = 1200,
  tickMs = 100
}

local function getAttachedTrailer(vehicle)
  if not vehicle or vehicle == 0 then
    return nil
  end

  local hasTrailer, trailer = GetVehicleTrailerVehicle(vehicle)
  if not hasTrailer or trailer == 0 or not DoesEntityExist(trailer) then
    return nil
  end

  return trailer
end

local function applyIndicatorLights(vehicle, state)
  if not vehicle or vehicle == 0 or not state then
    return
  end

  for index, isOn in ipairs(state) do
    SetVehicleIndicatorLights(vehicle, index - 1, isOn)
  end
end

local function hasAnyIndicator(state)
  return state and (state[1] or state[2]) or false
end

local function getIndicatorType(state)
  if not state then
    return nil
  end

  if state[1] and state[2] then
    return "hazards"
  elseif state[1] then
    return "right"
  elseif state[2] then
    return "left"
  end

  return nil
end

local function headingDelta(fromHeading, toHeading)
  return ((toHeading - fromHeading + 540.0) % 360.0) - 180.0
end

local function shouldDrawCoronas(vehicle, state)
  if not enableIndicatorCoronas or not vehicle or vehicle == 0 or not hasAnyIndicator(state) then
    return false
  end

  return lib.table.contains(Config.AddIndicatorCoronas or {}, GetEntityArchetypeName(vehicle))
end

local function getDayBlend()
  local hour = GetClockHours() + (GetClockMinutes() / 60)

  if hour >= 9.0 and hour < 17.0 then
    return 1.0
  elseif hour >= 7.0 and hour < 9.0 then
    return (hour - 7.0) / 2.0
  elseif hour >= 17.0 and hour < 19.0 then
    return (19.0 - hour) / 2.0
  end

  return 0.0
end

local function autoCancelEnabled()
  return enableAutoCancel and UserSettings.Client.Get("autoCancelIndicators") ~= false
end

function Indicators.Client.GetState(vehicle)
  if not vehicle or vehicle == 0 then
    return {false, false}
  end

  return Entity(vehicle).state.indicate or {false, false}
end

function Indicators.Client.IsIndicating(vehicle, direction)
  local state = Indicators.Client.GetState(vehicle)
  return getIndicatorType(state) == direction
end

local function createAutoCancelStarter()
  local activeTrackers = {}

  local function canCancel(vehicle, indicatorType, startedAt, totalTurnDegrees, settledTicks)
    if GetGameTimer() - startedAt < AUTO_CANCEL.minActiveMs then
      return false
    end

    if totalTurnDegrees < AUTO_CANCEL.minTurnDegrees then
      return false
    end

    if GetEntitySpeed(vehicle) < AUTO_CANCEL.minCancelSpeed then
      return false
    end

    if settledTicks < AUTO_CANCEL.settledTicks then
      return false
    end

    return Indicators.Client.IsIndicating(vehicle, indicatorType)
  end

  return function(vehicle, state)
    if not autoCancelEnabled() or vehicle ~= cache.vehicle or cache.seat ~= -1 then
      return
    end

    local indicatorType = getIndicatorType(state)
    if indicatorType ~= "left" and indicatorType ~= "right" then
      return
    end

    local existingTracker = activeTrackers[vehicle]
    if existingTracker and existingTracker.indicatorType == indicatorType then
      return
    end

    local trackerId = (existingTracker and existingTracker.id or 0) + 1
    activeTrackers[vehicle] = {
      id = trackerId,
      indicatorType = indicatorType
    }

    CreateThread(function()
      local startedAt = GetGameTimer()
      local totalTurnDegrees = 0.0
      local settledTicks = 0
      local previousHeading = GetEntityHeading(vehicle)

      while cache.vehicle == vehicle
        and cache.seat == -1
        and activeTrackers[vehicle]
        and activeTrackers[vehicle].id == trackerId
        and autoCancelEnabled()
      do
        local currentState = Indicators.Client.GetState(vehicle)
        if getIndicatorType(currentState) ~= indicatorType then
          break
        end

        local currentHeading = GetEntityHeading(vehicle)
        local delta = headingDelta(previousHeading, currentHeading)
        local turnAmount = indicatorType == "left" and delta or -delta

        if turnAmount > 0.0 then
          totalTurnDegrees = totalTurnDegrees + turnAmount
        end

        if math.abs(delta) <= AUTO_CANCEL.maxSettledHeadingChange then
          settledTicks = settledTicks + 1
        else
          settledTicks = 0
        end

        if canCancel(vehicle, indicatorType, startedAt, totalTurnDegrees, settledTicks) then
          Entity(vehicle).state:set("indicate", {false, false}, true)
          break
        end

        previousHeading = currentHeading
        Wait(AUTO_CANCEL.tickMs)
      end

      if activeTrackers[vehicle] and activeTrackers[vehicle].id == trackerId then
        activeTrackers[vehicle] = nil
      end
    end)
  end
end

local startAutoCancel = createAutoCancelStarter()

function Indicators.Client.Indicate(direction)
  if not cache.vehicle or cache.seat ~= -1 or IsPauseMenuActive() then
    return false
  end

  local newState = {false, false}

  if direction == "left" then
    if not Indicators.Client.IsIndicating(cache.vehicle, "left") then
      newState = {false, true}
    end
  elseif direction == "right" then
    if not Indicators.Client.IsIndicating(cache.vehicle, "right") then
      newState = {true, false}
    end
  elseif direction == "hazards" then
    if not Indicators.Client.IsIndicating(cache.vehicle, "hazards") then
      newState = {true, true}
    end
  end

  Entity(cache.vehicle).state:set("indicate", newState, true)
  startAutoCancel(cache.vehicle, newState)
end

local function drawCoronaAtCoords(x, y, z, color)
  local dayBlend = getDayBlend()
  local alpha = math.floor(CORONA.alpha + ((CORONA.dayAlpha - CORONA.alpha) * dayBlend))
  local intensity = CORONA.intensity + ((CORONA.dayIntensity - CORONA.intensity) * dayBlend)

  DrawCorona(
    x, y, z,
    CORONA.size,
    alpha,
    color.red,
    color.green,
    color.blue,
    intensity,
    CORONA.zBias,
    0.0, 0.0, 0.0,
    CORONA.viewThreshold,
    CORONA.innerAngle,
    CORONA.outerAngle,
    CORONA.flags
  )
end

local function boneExists(vehicle, boneName)
  return GetEntityBoneIndexByName(vehicle, boneName) ~= -1
end

local function drawCoronaAtBone(vehicle, boneName, color)
  local boneIndex = GetEntityBoneIndexByName(vehicle, boneName)
  if boneIndex == -1 then
    return false
  end

  local coords = GetWorldPositionOfEntityBone(vehicle, boneIndex)
  drawCoronaAtCoords(coords.x, coords.y, coords.z, color)
  return true
end

local function drawCoronasForBones(vehicle, boneNames, color)
  local drewAny = false

  for _, boneName in ipairs(boneNames) do
    if drawCoronaAtBone(vehicle, boneName, color) then
      drewAny = true
    end
  end

  return drewAny
end

local function drawIndicatorCoronas(vehicle, state)
  if not shouldDrawCoronas(vehicle, state) then
    return
  end

  for indicatorIndex, isOn in ipairs(state) do
    if isOn then
      local drewIndicatorBones = drawCoronasForBones(vehicle, INDICATOR_BONES[indicatorIndex], CORONA)

      if not (drewIndicatorBones and boneExists(vehicle, REAR_INDICATOR_BONES[indicatorIndex][1])) then
        drawCoronasForBones(vehicle, TAILLIGHT_BONES[indicatorIndex], TAILLIGHT_CORONA)
      end
    end
  end
end

local activeCoronaThreads = {}

local function ensureCoronaThread(vehicle, state)
  if not enableIndicatorCoronas or not hasAnyIndicator(state) or activeCoronaThreads[vehicle] then
    return
  end

  activeCoronaThreads[vehicle] = true

  CreateThread(function()
    while DoesEntityExist(vehicle) do
      local currentState = Indicators.Client.GetState(vehicle)
      if not hasAnyIndicator(currentState) then
        break
      end

      local trailer = getAttachedTrailer(vehicle)
      local shouldBlink = (GetGameTimer() % 1000) < 500

      if shouldBlink then
        drawIndicatorCoronas(vehicle, currentState)
        drawIndicatorCoronas(trailer, currentState)
      end

      Wait(0)
    end

    activeCoronaThreads[vehicle] = nil
  end)
end

local function applyIndicatorState(vehicle, state)
  if not vehicle or vehicle == 0 or not state then
    return
  end

  local trailer = getAttachedTrailer(vehicle)
  applyIndicatorLights(vehicle, state)
  applyIndicatorLights(trailer, state)
  startAutoCancel(vehicle, state)

  if shouldDrawCoronas(vehicle, state) or shouldDrawCoronas(trailer, state) then
    ensureCoronaThread(vehicle, state)
  end
end

local function resyncNearbyIndicators()
  CreateThread(function()
    for _ = 1, 5 do
      Wait(500)

      for _, vehicle in ipairs(GetGamePool("CVehicle")) do
        applyIndicatorState(vehicle, Indicators.Client.GetState(vehicle))
      end
    end
  end)
end

AddStateBagChangeHandler("indicate", "", function(bagName, _, value)
  local vehicle = GetEntityFromStateBagName(bagName)
  if vehicle == 0 or not value then
    return
  end

  applyIndicatorState(vehicle, value)

  if vehicle == cache.vehicle then
    SendNUIMessage({
      type = "vehicleStatusUpdate",
      data = {
        indicators = value
      }
    })
  end
end)

resyncNearbyIndicators()

if Config.IndicatorLeftKeybind then
  RegisterCommand("indicate_left", function()
    Indicators.Client.Indicate("left")
  end)

  RegisterKeyMapping("indicate_left", "Vehicle indicate left", "keyboard", Config.IndicatorLeftKeybind or "LEFT")
end

if Config.IndicatorRightKeybind then
  RegisterCommand("indicate_right", function()
    Indicators.Client.Indicate("right")
  end)

  RegisterKeyMapping("indicate_right", "Vehicle indicate right", "keyboard", Config.IndicatorRightKeybind or "RIGHT")
end

if Config.IndicatorHazardsKeybind then
  RegisterCommand("hazards", function()
    Indicators.Client.Indicate("hazards")
  end)

  RegisterKeyMapping("hazards", "Vehicle hazards", "keyboard", Config.IndicatorHazardsKeybind or "UP")
end
