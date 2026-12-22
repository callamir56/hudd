CruiseControl = CruiseControl or {}
CruiseControl.Client = CruiseControl.Client or {}

local NITROUS_CANCEL_GRACE_MS = 5000
local activeNitrousStates = {
  nitrous = true,
  purge = true
}

local isCruiseControlEnabled = false
local cruiseSpeed = 0.0
local lastNitrousVehicle = 0
local nitrousGraceEndsAt = 0

local function sendCruiseControlStatus()
  SendNUIMessage({
    type = "vehicleStatusUpdate",
    data = {
      cruiseControl = isCruiseControlEnabled
    }
  })
end

function CruiseControl.Client.IsEnabled()
  return isCruiseControlEnabled
end

function CruiseControl.Client.SetEnabled(enabled)
  isCruiseControlEnabled = enabled

  if not enabled then
    cruiseSpeed = 0.0
  end

  sendCruiseControlStatus()
end

RegisterNetEvent("jg-hud:client:setCruiseControl", function(enabled)
  CruiseControl.Client.SetEnabled(enabled == true)
end)

local function disableCruiseControl()
  CruiseControl.Client.SetEnabled(false)
end

local function markNitrousVehicle(vehicle)
  if not vehicle or vehicle == 0 then
    return
  end

  lastNitrousVehicle = vehicle
  nitrousGraceEndsAt = GetGameTimer() + NITROUS_CANCEL_GRACE_MS
end

local function isVehicleUsingNitrous(vehicle)
  if not vehicle or vehicle == 0 then
    return false
  end

  local state = Entity(vehicle).state
  return state and activeNitrousStates[state.nitrousFx] == true
end

local function shouldBlockCruiseForNitrous(vehicle)
  if isVehicleUsingNitrous(vehicle) then
    return true
  end

  if lastNitrousVehicle ~= vehicle then
    return false
  end

  if GetGameTimer() < nitrousGraceEndsAt then
    return true
  end

  lastNitrousVehicle = 0
  nitrousGraceEndsAt = 0
  return false
end

local function isVehicleDrifting(vehicle, threshold)
  threshold = threshold or 0.01

  local forwardVector = GetEntityForwardVector(vehicle)
  local velocity = GetEntityVelocity(vehicle)
  local speed = math.sqrt(velocity.x^2 + velocity.y^2 + velocity.z^2)

  if speed < 1.0 then
    return false, 0.0
  end

  local normalizedVelocity = {
    x = velocity.x / speed,
    y = velocity.y / speed,
    z = velocity.z / speed
  }

  local dotProduct =
    forwardVector.x * normalizedVelocity.x +
    forwardVector.y * normalizedVelocity.y +
    forwardVector.z * normalizedVelocity.z

  dotProduct = math.max(-1, math.min(1, dotProduct))

  local angleDegrees = math.deg(math.acos(dotProduct))
  return angleDegrees > (threshold * 180), angleDegrees
end

local function isPlayerBraking()
  return IsControlPressed(2, 76)
end

function CruiseControl.Client.Toggle(vehicle, seatIndex)
  if not Config.EnableCruiseControl then
    return
  end

  if isCruiseControlEnabled then
    disableCruiseControl()
    return
  end

  if not vehicle or vehicle == 0 then
    return
  end

  if seatIndex ~= nil and seatIndex ~= -1 then
    return
  end

  if Utils.Client.GetVehicleType(vehicle) ~= "land" then
    return
  end

  if GetEntitySpeed(vehicle) < 1.0 then
    return
  end

  if not GetIsVehicleEngineRunning(vehicle) then
    return
  end

  if isVehicleDrifting(vehicle) or isPlayerBraking() or shouldBlockCruiseForNitrous(vehicle) then
    return
  end

  CruiseControl.Client.SetEnabled(true)
  cruiseSpeed = GetEntitySpeed(vehicle)

  CreateThread(function()
    while cache.vehicle and isCruiseControlEnabled and Utils.Client.IsRunning() do
      local engineRunning = GetIsVehicleEngineRunning(vehicle)
      local currentSpeed = GetEntitySpeed(cache.vehicle)
      local braking = isPlayerBraking()

      if shouldBlockCruiseForNitrous(cache.vehicle) then
        disableCruiseControl()
        Wait(500)
        break
      end

      if not engineRunning or braking or currentSpeed < (cruiseSpeed - 1.5) then
        disableCruiseControl()
        Wait(500)
        break
      end

      if not braking and IsVehicleOnAllWheels(cache.vehicle) and currentSpeed < cruiseSpeed then
        SetVehicleForwardSpeed(cache.vehicle, cruiseSpeed)
      end

      if IsControlJustPressed(1, 246) then
        cruiseSpeed = GetEntitySpeed(cache.vehicle)
      end

      if IsControlJustPressed(2, 72) then
        disableCruiseControl()
        Wait(500)
        break
      end

      Wait(50)
    end
  end)
end

AddStateBagChangeHandler("nitrousFx", "", function(bagName, _, value)
  local vehicle = GetEntityFromStateBagName(bagName)

  if vehicle == 0 or vehicle ~= cache.vehicle then
    return
  end

  markNitrousVehicle(vehicle)

  if activeNitrousStates[value] and isCruiseControlEnabled then
    disableCruiseControl()
  end
end)

if Config.EnableCruiseControl and Config.CruiseControlKeybind then
  RegisterCommand("toggle_cruise", function()
    CruiseControl.Client.Toggle(cache.vehicle, cache.seat)
  end, false)

  RegisterKeyMapping("toggle_cruise", "Toggle cruise control", "keyboard", Config.CruiseControlKeybind or "J")
end
