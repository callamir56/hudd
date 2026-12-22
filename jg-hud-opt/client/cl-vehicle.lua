Vehicle = Vehicle or {}
Vehicle.Client = Vehicle.Client or {}

local GetIsVehicleEngineRunning = GetIsVehicleEngineRunning
local GetEntitySpeed = GetEntitySpeed
local GetVehicleCurrentGear = GetVehicleCurrentGear
local GetEntityVelocity = GetEntityVelocity
local GetEntityForwardVector = GetEntityForwardVector
local GetVehicleCurrentRpm = GetVehicleCurrentRpm
local GetEntityCoords = GetEntityCoords
local GetEntityRotation = GetEntityRotation
local GetVehicleLightsState = GetVehicleLightsState
local GetVehicleEngineHealth = GetVehicleEngineHealth
local GetLandingGearState = GetLandingGearState
local GetTrainDoorCount = GetTrainDoorCount
local GetTrainDoorOpenRatio = GetTrainDoorOpenRatio
local IsBoatAnchored = IsBoatAnchored
local GetEntityModel = GetEntityModel

local legacyDmcStarted = GetResourceState("legacydmc_dynamic") == "started"
local isTelemetryThreadRunning = false
local isStatusThreadRunning = false

local function onEnteredVehicle(vehicle)
  SendNUIMessage({
    type = "enteredVehicle",
    vehicleType = Utils.Client.GetVehicleType(vehicle)
  })

  if not (Config.ShowMinimapOnFoot and UserSettings.Client.Get("showMinimapOnFoot")) then
    DisplayRadar(true)
  end
end

local function onExitedVehicle()
  SendNUIMessage({ type = "exitedVehicle" })

  if not (Config.ShowMinimapOnFoot and UserSettings.Client.Get("showMinimapOnFoot")) then
    DisplayRadar(false)
  end
end

local function getTelemetryUpdateInterval()
  local performanceMode = UserSettings.Client.Get("performanceMode")

  if performanceMode == "ultra" then
    return 50
  elseif performanceMode == "performance" then
    return 75
  elseif performanceMode == "lowResmon" then
    return 150
  end

  -- Default to lowResmon behaviour when no mode is set
  return 150
end

local function getVehicleDirectionDot(vehicle)
  local velocity = GetEntityVelocity(vehicle)
  local forwardVector = GetEntityForwardVector(vehicle)

  return (velocity.x * forwardVector.x) + (velocity.y * forwardVector.y)
end

local function getLandVehicleGear(vehicle, speed, isElectric)
  local gear = GetVehicleCurrentGear(vehicle)
  local dotProduct = getVehicleDirectionDot(vehicle)

  if dotProduct < -0.1 and speed > 0.5 then
    return "R"
  end

  if isElectric then
    return speed < 0.5 and "N" or "D"
  end

  if gear and gear > 0 then
    return tostring(gear)
  end

  return speed < 0.3 and "N" or "1"
end

local function getRpmData(vehicle, engineOn, maxRpm)
  maxRpm = maxRpm or 8000

  local currentRpm = 0
  if engineOn then
    currentRpm = math.floor(math.min(1.0, GetVehicleCurrentRpm(vehicle) - 0.05) * 8500)
  end

  return {
    currentRpm = currentRpm,
    redline = 6000,
    maxRpm = maxRpm
  }
end

local function applyLegacyDmcTelemetry(telemetryData)
  if not legacyDmcStarted then
    return
  end

  local ok, legacyTelemetry = pcall(function()
    return exports.legacydmc_dynamic:getGlobalTelemetryData()
  end)

  if not ok or not legacyTelemetry then
    return
  end

  if legacyTelemetry.engineRpm and telemetryData.rpm then
    local rpm = math.floor(legacyTelemetry.engineRpm)
    telemetryData.rpm.currentRpm = math.max(0, math.min(telemetryData.rpm.maxRpm, rpm))
  end

  if legacyTelemetry.gear then
    telemetryData.gear = legacyTelemetry.gear == 0 and "R" or legacyTelemetry.gear
  end
end

local function addElectricTelemetry(telemetryData, vehicle, engineOn, speed, isBraking)
  local batteryLevel = Framework.Client.VehicleGetFuel(vehicle)
  local currentRpm = engineOn and math.min(1.0, GetVehicleCurrentRpm(vehicle) - 0.05) or 0.0
  local brakeInput = GetControlNormal(0, 72)

  local powerState = "ECO"
  local powerValue = 0.0

  if not engineOn then
    powerState = "CHG"
  elseif isBraking and speed > 0.5 then
    powerState = "CHG"
    powerValue = math.min(1.0, brakeInput * 0.8)
  elseif currentRpm > 0.05 then
    powerState = "PWR"
    powerValue = currentRpm
  end

  telemetryData.batteryLevel = batteryLevel
  telemetryData.powerState = powerState
  telemetryData.powerValue = powerState == "ECO" and 0.0 or powerValue
  telemetryData.isCharging = powerState == "CHG"
  telemetryData.isPowerMode = powerState == "PWR"
  telemetryData.isEcoMode = powerState == "ECO"
end

local function createVehicleTelemetryThread(vehicle)
  local vehicleType = Utils.Client.GetVehicleType(vehicle)
  local isElectric = vehicleType == "land" and Utils.Client.IsVehicleElectric(vehicle)
  local updateInterval = getTelemetryUpdateInterval()

  CreateThread(function()
    if isTelemetryThreadRunning then
      return
    end

    isTelemetryThreadRunning = true

    while cache.vehicle and Utils.Client.IsRunning() do
      local veh = cache.vehicle
      local engineOn = GetIsVehicleEngineRunning(veh)
      local speed = GetEntitySpeed(veh)

      local telemetryData = {
        speed = Framework.Client.ConvertSpeed(speed, UserSettings.Client.Get("speedMeasurement")),
        isElectric = isElectric
      }

      if vehicleType == "land" then
        local dotProduct = getVehicleDirectionDot(veh)
        local isBraking = isElectric and dotProduct > 0 and IsControlPressed(0, 72) or false

        telemetryData.rpm = getRpmData(veh, engineOn)
        telemetryData.gear = getLandVehicleGear(veh, speed, isElectric)
        telemetryData.isBraking = isBraking

        if isElectric then
          addElectricTelemetry(telemetryData, veh, engineOn, speed, isBraking)
        end

        applyLegacyDmcTelemetry(telemetryData)
      elseif vehicleType == "bicycle" then
        local _, _, z = table.unpack(GetEntityCoords(veh))
        telemetryData.rpm = {
          currentRpm = math.floor(math.min(1.0, GetVehicleCurrentRpm(veh)) * 10000),
          redline = 0,
          maxRpm = 0
        }
        telemetryData.altitude = Framework.Client.ConvertDistance(z, UserSettings.Client.Get("distanceMeasurement"))
      elseif vehicleType == "sea" then
        local dotProduct = getVehicleDirectionDot(veh)
        local isReversing = dotProduct < -0.1 and speed > 0.5
        telemetryData.gear = isReversing and "R" or (speed < 0.3 and "N" or "D")
      elseif vehicleType == "air" then
        local _, _, z = table.unpack(GetEntityCoords(veh))
        telemetryData.altitude = Framework.Client.ConvertDistance(z, UserSettings.Client.Get("distanceMeasurement"))
        telemetryData.rotation = GetEntityRotation(veh, 0)
        telemetryData.heading = GetEntityHeading(veh)
      end

      SendNUIMessage({
        type = "vehicleTelemetryData",
        data = telemetryData
      })

      Wait(updateInterval)
    end

    isTelemetryThreadRunning = false
  end)
end

local function getStatusUpdateInterval()
  local performanceMode = UserSettings.Client.Get("performanceMode")

  if performanceMode == "ultra" then
    return 100
  elseif performanceMode == "performance" then
    return 200
  elseif performanceMode == "lowResmon" then
    return 700
  end

  -- Default to lowResmon behaviour when no mode is set
  return 700
end

local function sendVehicleStatusUpdate(data)
  SendNUIMessage({
    type = "vehicleStatusUpdate",
    data = data
  })
end

local function createVehicleStatusThread(vehicle)
  local vehicleType = Utils.Client.GetVehicleType(vehicle)
  local isElectric = vehicleType == "land" and Utils.Client.IsVehicleElectric(vehicle)
  local updateInterval = getStatusUpdateInterval()

  CreateThread(function()
    if isStatusThreadRunning then
      return
    end

    isStatusThreadRunning = true

    while cache.vehicle and Utils.Client.IsRunning() do
      local veh = cache.vehicle
      local engineOn = GetIsVehicleEngineRunning(veh)
      local _, headlights, highBeams = GetVehicleLightsState(veh)
      local fuel = Framework.Client.VehicleGetFuel(veh)
      local engineHealth = engineOn and ((GetVehicleEngineHealth(veh) / 1000) * 100) or 0

      if isElectric and engineOn then
        engineHealth = fuel
      end

      local mileageKm = Framework.Client.GetVehicleMileageInKm(veh)
      local mileage = false
      if mileageKm then
        mileage = math.floor(UserSettings.Client.Get("speedMeasurement") == "mph" and Framework.Client.ConvertKmToMiles(mileageKm) or mileageKm)
      end

      local doorsOpen = false
      if vehicleType == "train" then
        for i = 0, GetTrainDoorCount(veh) - 1 do
          if GetTrainDoorOpenRatio(veh, i) > 0.1 then
            doorsOpen = true
            break
          end
        end
      end

      sendVehicleStatusUpdate({
        engineOn = engineOn,
        headlights = headlights,
        highBeams = highBeams,
        anchored = IsBoatAnchored(veh),
        engineHealth = engineHealth,
        fuel = fuel,
        isElectric = isElectric,
        batteryLevel = isElectric and fuel or nil,
        indicators = Indicators.Client.GetState(veh),
        gear = vehicleType == "air",
        isMetroTrain = vehicleType ~= "train" or GetEntityModel(veh) == 868868440,
        doorsOpen = doorsOpen,
        cruiseControl = CruiseControl.Client.IsEnabled(),
        seatbelt = Seatbelt.Client.IsOn(),
        mileage = mileage or false
      })

      Wait(updateInterval)
    end

    isStatusThreadRunning = false
  end)
end

local function onVehicleChanged(vehicle)
  if not vehicle or vehicle == 0 then
    onExitedVehicle()
    return
  end

  createVehicleStatusThread(vehicle)
  Wait(100)
  onEnteredVehicle(vehicle)
  createVehicleTelemetryThread(vehicle)
end

lib.onCache("vehicle", onVehicleChanged)

function Vehicle.Client.CheckOnLoad()
  if cache.vehicle then
    onVehicleChanged(cache.vehicle)
  end
end

AddEventHandler("onClientResourceStart", function(resourceName)
  if resourceName == "legacydmc_dynamic" then
    legacyDmcStarted = true
  end
end)

AddEventHandler("onClientResourceStop", function(resourceName)
  if resourceName == "legacydmc_dynamic" then
    legacyDmcStarted = false
  end
end)
