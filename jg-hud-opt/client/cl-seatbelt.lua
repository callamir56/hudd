Seatbelt = Seatbelt or {}
Seatbelt.Client = Seatbelt.Client or {}

local isSeatbeltOn = true
local seatbeltThreadCreated = false

---Can vehicle class have a seatbelt? Disabled for bikes, motorcycles boats etc by default
---@param vehicle integer
---@return boolean canHaveSeatbelt
local function canVehicleClassHaveSeatbelt(vehicle)
  if not Config.EnableSeatbelt then return false end

  if not vehicle or not DoesEntityExist(vehicle) then
    return false
  end

  local vehicleClass = GetVehicleClass(vehicle)

  local seatbeltCompatibleClasses = {
    [0] = true,  -- Compacts
    [1] = true,  -- Sedans
    [2] = true,  -- SUVs
    [3] = true,  -- Coupes
    [4] = true,  -- Muscle
    [5] = true,  -- Sports Classics
    [6] = true,  -- Sports
    [7] = true,  -- Super
    [9] = true,  -- Off-road
    [10] = true, -- Industrial
    [11] = true, -- Utility
    [12] = true, -- Vans
    [17] = true, -- Service
    [18] = true, -- Emergency
    [19] = true, -- Military
    [20] = true, -- Commercial
  }

  -- Excluded veh classes
  -- [8] = Motorcycles
  -- [13] = Cycles/Bicycles
  -- [14] = Boats
  -- [15] = Helicopters
  -- [16] = Planes
  -- [21] = Trains

  return seatbeltCompatibleClasses[vehicleClass] or false
end

---Is a seatbelt allowed in this particular vehicle? Checks emergency vehicles, passenger seats etc
---@param vehicle integer
---@return boolean isSeatbeltAllowed
local function isSeatbeltAllowed(vehicle)
  if not Config.EnableSeatbelt then return false end
  if not vehicle then return false end

  if not canVehicleClassHaveSeatbelt(vehicle) then
    return false
  end

  if Config.DisablePassengerSeatbelts and cache.seat ~= -1 then
    return false
  end

  if Config.DisableSeatbeltInEmergencyVehicles then
    local vehicleClass = GetVehicleClass(vehicle)
    if vehicleClass == 18 then -- Emergency vehicles
      return false
    end
  end

  return true
end

---Simple built in seatbelt system using "fly through windscreen" natives
---@param willBeYeeted boolean
local function setWhetherPedWillFlyThroughWindscreen(willBeYeeted)
  local min = willBeYeeted and Config.MinSpeedMphEjectionSeatbeltOff or Config.MinSpeedMphEjectionSeatbeltOn
  local minConverted = min / 2.237

  SetFlyThroughWindscreenParams(minConverted, 0.0, 0.0, 10.0)
  SetPedConfigFlag(cache.ped, 32, willBeYeeted)
end

---@return boolean
function Seatbelt.Client.IsOn()
  return isSeatbeltOn
end

---@param toggle boolean
function Seatbelt.Client.SetOn(toggle)
  isSeatbeltOn = toggle
end

---Toggle seatbelt main function
---@param vehicle integer
---@param toggle boolean
function Seatbelt.Client.Toggle(vehicle, toggle)
  if not vehicle or not isSeatbeltAllowed(vehicle) then
    return
  end

  Seatbelt.Client.SetOn(toggle)
  LocalPlayer.state:set("seatbelt", toggle) -- for integrations with other scripts, like jg-stress-addon

  if Config.UseCustomSeatbeltIntegration then
    Framework.Client.ToggleSeatbelt(vehicle, toggle)
  else
    setWhetherPedWillFlyThroughWindscreen(not toggle)
  end
end

---Thread to disable exiting vehicle when seatbelt is on.
---Uses Wait(0) because DisableControlAction must fire every frame to suppress the input.
---The inner loop only runs while the seatbelt is buckled, so the thread idles at 100ms
---when the belt is off, and goes per-frame only when actually needed.
local function startSeatbeltExitPreventionThread()
  if not Config.PreventExitWhileBuckled then return end
  if seatbeltThreadCreated then return end
  seatbeltThreadCreated = true

  CreateThread(function()
    while cache.vehicle do
      if isSeatbeltOn then
        -- Per-frame inner loop: suppress exit key every frame while buckled
        while cache.vehicle and isSeatbeltOn do
          DisableControlAction(0, 75, true)
          DisableControlAction(27, 75, true)
          Wait(0)
        end
      else
        -- Belt is off; idle cheaply until it gets buckled again or player exits
        Wait(100)
      end
    end

    seatbeltThreadCreated = false
  end)
end

---When entering vehicle
---@param vehicle integer
local function onEnterVehicle(vehicle)
  if not isSeatbeltAllowed(vehicle) then
    setWhetherPedWillFlyThroughWindscreen(false)
    Seatbelt.Client.SetOn(true)
    return
  end

  Seatbelt.Client.Toggle(vehicle, false) -- Seatbelt is off when entering vehicle
  startSeatbeltExitPreventionThread()
end

if Config.EnableSeatbelt then
  lib.onCache("vehicle", onEnterVehicle)

  CreateThread(function()
    if cache.vehicle then
      onEnterVehicle(cache.vehicle)
    end
  end)
end

-- Key mapping
if Config.EnableSeatbelt and Config.SeatbeltKeybind then
  RegisterCommand("toggle_seatbelt", function()
    Seatbelt.Client.Toggle(cache.vehicle, not isSeatbeltOn)
  end, false)

  RegisterKeyMapping("toggle_seatbelt", "Toggle vehicle seatbelt", "keyboard", Config.SeatbeltKeybind or "B")
end