VehicleControls = VehicleControls or {}
VehicleControls.Client = VehicleControls.Client or {}

local isVehicleControlMenuOpen = false

local function toggleBoatAnchor(vehicle)
  if not vehicle or vehicle == 0 or cache.seat ~= -1 then
    return
  end

  if Utils.Client.GetVehicleType(vehicle) ~= "sea" then
    return
  end

  if GetEntitySpeed(vehicle) * 2.2 > 5 then
    return
  end

  _ENV.SetBoatRemainsAnchoredWhilePlayerIsDriver(vehicle, true)
  SetBoatAnchor(vehicle, not IsBoatAnchored(vehicle))
end

local function toggleVehicleEngine(vehicle)
  if not vehicle or vehicle == 0 or cache.seat ~= -1 then
    return
  end

  Framework.Client.ToggleEngine(vehicle, not GetIsVehicleEngineRunning(vehicle))
end

local function isPlayerCuffed()
  return cache.ped and IsPedCuffed(cache.ped) or false
end

local function closeVehicleControlMenu()
  VehicleControls.Client.Toggle(false)
  SendNUIMessage({ type = "closeVehicleControls" })
end

local function canExecuteControlAction(data)
  if not data or not data.action then
    return false
  end

  if not cache.vehicle or cache.vehicle == 0 then
    return false
  end

  if isPlayerCuffed() then
    closeVehicleControlMenu()
    return false
  end

  return true
end

local function executeVehicleControlAction(action, value)
  if not cache.vehicle or cache.vehicle == 0 or isPlayerCuffed() then
    return
  end

  local _, headlights, highBeams = GetVehicleLightsState(cache.vehicle)
  local isPassenger = cache.seat ~= -1

  if action == "TOGGLE_ENGINE" and not isPassenger then
    toggleVehicleEngine(cache.vehicle)
  elseif action == "INDICATE" and not isPassenger then
    Indicators.Client.Indicate(value)
  elseif action == "TOGGLE_SEATBELT" then
    Seatbelt.Client.Toggle(cache.vehicle, not Seatbelt.Client.IsOn())
  elseif action == "TOGGLE_CRUISE_CONTROL" and not isPassenger then
    CruiseControl.Client.Toggle(cache.vehicle, cache.seat)
  elseif action == "TOGGLE_HEADLIGHTS" and not isPassenger then
    if not GetIsVehicleEngineRunning(cache.vehicle) then
      return
    end

    SetVehicleLights(cache.vehicle, (not headlights and not highBeams) and 3 or 4)
  elseif action == "TOGGLE_INTERIOR_LIGHT" and not isPassenger then
    SetVehicleInteriorlight(cache.vehicle, not IsVehicleInteriorLightOn(cache.vehicle))
  elseif action == "TOGGLE_VEHICLE_DOOR" then
    if not isPassenger or cache.seat ~= (value - 1) then
      local isDoorOpen = GetVehicleDoorAngleRatio(cache.vehicle, value) > 0.01

      if isDoorOpen then
        SetVehicleDoorShut(cache.vehicle, value, false)
      else
        SetVehicleDoorOpen(cache.vehicle, value, false, false)
      end
    end
  elseif action == "TOGGLE_VEHICLE_WINDOW" then
    if not isPassenger or cache.seat ~= (value - 1) then
      if IsVehicleWindowIntact(cache.vehicle, value) then
        RollDownWindow(cache.vehicle, value)
      else
        RollUpWindow(cache.vehicle, value)
      end
    end
  elseif action == "SET_VEHICLE_SEAT" then
    TaskWarpPedIntoVehicle(cache.ped, cache.vehicle, value)
  elseif action == "TOGGLE_ANCHOR" and not isPassenger then
    toggleBoatAnchor(cache.vehicle)
  elseif action == "TOGGLE_GEAR" and not isPassenger then
    ControlLandingGear(cache.vehicle, GetLandingGearState(cache.vehicle) == 0 and 1 or 2)
  elseif action == "TOGGLE_CONVERTIBLE_ROOF" and not isPassenger then
    if GetConvertibleRoofState(cache.vehicle) == 0 then
      LowerConvertibleRoof(cache.vehicle, false)
    else
      RaiseConvertibleRoof(cache.vehicle, false)
    end
  end
end

local function getVehicleControlState()
  if not cache.vehicle or cache.vehicle == 0 or isPlayerCuffed() then
    return false
  end

  local _, headlights, highBeams = GetVehicleLightsState(cache.vehicle)
  local doorCount = GetNumberOfVehicleDoors(cache.vehicle)
  local seatCount = GetVehicleModelNumberOfSeats(GetEntityModel(cache.vehicle))
  local isPassenger = cache.seat ~= -1

  local doors = {}
  local availableDoors = {}
  for i = 0, 6 do
    doors[i] = GetVehicleDoorAngleRatio(cache.vehicle, i) > 0.01

    local isDoorAvailable = DoesVehicleHaveDoor(cache.vehicle, i)
    if isPassenger and cache.seat == (i - 1) then
      isDoorAvailable = false
    end

    availableDoors[i] = isDoorAvailable
  end

  local seats = {}
  for i = -1, seatCount do
    local pedInSeat = GetPedInVehicleSeat(cache.vehicle, i)

    if pedInSeat == cache.ped then
      seats[i] = "IN_SEAT"
    elseif not IsVehicleSeatFree(cache.vehicle, i) then
      seats[i] = "OCCUPIED"
    else
      seats[i] = false
    end
  end

  local windows = {}
  local availableWindows = {}
  for i = 0, seatCount - 1 do
    windows[i] = not IsVehicleWindowIntact(cache.vehicle, i)
    availableWindows[i] = not isPassenger
  end

  return {
    engineStatus = GetIsVehicleEngineRunning(cache.vehicle),
    headlights = headlights,
    highBeams = highBeams,
    interiorLight = IsVehicleInteriorLightOn(cache.vehicle),
    indicatingLeft = Indicators.Client.IsIndicating(cache.vehicle, "left"),
    indicatingRight = Indicators.Client.IsIndicating(cache.vehicle, "right"),
    hazards = Indicators.Client.IsIndicating(cache.vehicle, "hazards"),
    isPassenger = isPassenger,
    seatbelt = Seatbelt.Client.IsOn(),
    cruiseControl = CruiseControl.Client.IsEnabled(),
    doors = doors,
    availableDoors = availableDoors,
    bonnetOpen = doorCount == 6,
    bootOpen = doorCount == 6,
    isConvertible = IsVehicleAConvertible(cache.vehicle, false),
    convertibleRoofRaised = GetConvertibleRoofState(cache.vehicle) == 0,
    windows = windows,
    availableWindows = availableWindows,
    seats = seats,
    seatsCount = seatCount,
    anchored = IsBoatAnchored(cache.vehicle),
    gear = GetLandingGearState(cache.vehicle) == 0
  }
end

local function getControlMenuUpdateInterval()
  local performanceMode = UserSettings.Client.Get("performanceMode")

  if performanceMode == "ultra" then
    return 50
  elseif performanceMode == "performance" then
    return 100
  elseif performanceMode == "lowResmon" then
    return 500
  end

  -- Default to lowResmon behaviour when no mode is set
  return 500
end

local function startVehicleControlThreads()
  if isVehicleControlMenuOpen or not cache.vehicle then
    return
  end

  isVehicleControlMenuOpen = true
  local updateInterval = getControlMenuUpdateInterval()

  CreateThread(function()
    while isVehicleControlMenuOpen do
      DisableControlAction(0, 1, true)
      DisableControlAction(0, 2, true)
      DisableControlAction(1, 199, true)
      DisableControlAction(1, 200, true)
      Wait(0)
    end
  end)

  CreateThread(function()
    Wait(1)

    while isVehicleControlMenuOpen do
      local controlState = getVehicleControlState()

      if not controlState then
        closeVehicleControlMenu()
        break
      end

      SendNUIMessage({
        type = "vehicleControlsStateData",
        data = controlState
      })

      Wait(updateInterval)
    end
  end)
end

function VehicleControls.Client.Toggle(show)
  if not show then
    SetNuiFocus(false, false)
    SetNuiFocusKeepInput(false)
    isVehicleControlMenuOpen = false
    return
  end

  if isVehicleControlMenuOpen or IsPauseMenuActive() or not cache.vehicle or isPlayerCuffed() then
    return
  end

  if cache.seat ~= -1 and not Config.AllowPassengersToUseVehicleControl then
    return
  end

  SetNuiFocus(true, true)
  SetNuiFocusKeepInput(true)

  SendNUIMessage({ type = "showVehicleControls" })
  startVehicleControlThreads()
end

RegisterNUICallback("vehicleControlAction", function(data, cb)
  if not canExecuteControlAction(data) then
    return cb({ error = true })
  end

  executeVehicleControlAction(data.action, data.value)
  cb(true)
end)

RegisterNUICallback("closeVehicleControls", function(_, cb)
  VehicleControls.Client.Toggle(false)
  cb(true)
end)

if Config.VehicleControlKeybind then
  RegisterCommand("open_vehicle_controls", function()
    VehicleControls.Client.Toggle(true)
  end)

  RegisterKeyMapping("open_vehicle_controls", "Open vehicle control menu", "keyboard", Config.VehicleControlKeybind or "F6")
end

if Config.BoatAnchorKeybind then
  RegisterCommand("anchor_boat", function()
    toggleBoatAnchor(cache.vehicle)
  end)

  RegisterKeyMapping("anchor_boat", "Anchor boat", "keyboard", Config.BoatAnchorKeybind or "J")
end

if Config.EngineToggleKeybind then
  RegisterCommand("toggle_engine", function()
    toggleVehicleEngine(cache.vehicle)
  end)

  RegisterKeyMapping("toggle_engine", "Toggle vehicle engine", "keyboard", Config.EngineToggleKeybind or "G")
end

exports("toggleVehicleControl", function(show)
  VehicleControls.Client.Toggle(show)
end)

RegisterNetEvent("jg-hud:client:toggle-vehicle-control", function(show)
  VehicleControls.Client.Toggle(show)
end)
