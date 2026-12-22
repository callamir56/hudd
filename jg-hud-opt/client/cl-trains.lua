Trains = Trains or {}
Trains.Client = Trains.Client or {}

local STATION_PROXIMITY_THRESHOLD = 50.0
local lastKnownStation = nil
local lastKnownDirection = nil
local trainThreadActive = false

local function calculateDistance(coord1, coord2)
  local vec1 = vector3(coord1.x, coord1.y, coord1.z)
  local vec2 = vector3(coord2.x, coord2.y, coord2.z)
  return math.round(#(vec1 - vec2))
end

local function calculateHeading(from, to)
  local angle = math.deg(math.atan(to.y - from.y, to.x - from.x))
  return (angle + 360) % 360
end

local function findNearestStation(coords)
  local nearestStation
  local shortestDistance = math.huge

  for stationKey, stationData in pairs(Config.TrainMetroStations) do
    local distance = calculateDistance(coords, stationData.coords)

    if distance < shortestDistance then
      nearestStation = stationKey
      shortestDistance = distance
    end
  end

  return nearestStation, shortestDistance
end

local function isHeadingTowardsStation(trainHeading, stationHeading)
  local angleDiff = math.abs(((trainHeading - stationHeading + 180) % 360) - 180)
  return angleDiff <= 90
end

local function getTrainStationData(vehicle)
  local vehicleCoords = GetEntityCoords(vehicle)
  local vehicleHeading = GetEntityHeading(vehicle)
  local nearestStation, distanceToStation = findNearestStation(vehicleCoords)

  if distanceToStation <= STATION_PROXIMITY_THRESHOLD then
    local stationData = Config.TrainMetroStations[nearestStation]
    local northboundData = stationData.nextStation.Northbound
    local southboundData = stationData.nextStation.Southbound

    if northboundData.s and isHeadingTowardsStation(vehicleHeading, northboundData.h) then
      lastKnownStation = nearestStation
      lastKnownDirection = "Northbound"
    elseif southboundData.s and isHeadingTowardsStation(vehicleHeading, southboundData.h) then
      lastKnownStation = nearestStation
      lastKnownDirection = "Southbound"
    end

    return {
      atStation = true,
      currentStation = stationData.name,
      nextStation = "",
      stationDistance = 0,
      stationHeading = 0
    }
  end

  if not lastKnownStation or not lastKnownDirection then
    return false
  end

  local lastStation = Config.TrainMetroStations[lastKnownStation]
  local nextStationKey = lastStation.nextStation[lastKnownDirection].s
  if not nextStationKey then
    return false
  end

  local nextStation = Config.TrainMetroStations[nextStationKey]
  local distanceToNext = calculateDistance(vehicleCoords, nextStation.coords)
  local headingToNext = calculateHeading(vehicleCoords, nextStation.coords)

  return {
    atStation = false,
    nextStation = nextStation.name,
    stationDistance = Framework.Client.ConvertDistance(distanceToNext, UserSettings.Client.Get("distanceMeasurement")),
    stationHeading = headingToNext
  }
end

local function createTrainTrackingThread(vehicle)
  if trainThreadActive then
    return
  end

  trainThreadActive = true

  CreateThread(function()
    while cache.vehicle and Utils.Client.IsRunning() do
      SendNUIMessage({
        type = "trainMetroData",
        trainMetroData = getTrainStationData(vehicle)
      })

      Wait(1000)
    end

    trainThreadActive = false
  end)
end

local function checkAndTrackMetroTrain(vehicle)
  if not vehicle then
    return
  end

  if Utils.Client.GetVehicleType(vehicle) ~= "train" then
    return
  end

  if GetEntityModel(vehicle) ~= 868868440 then
    return
  end

  createTrainTrackingThread(vehicle)
end

lib.onCache("vehicle", checkAndTrackMetroTrain)

function Trains.Client.CheckOnLoad()
  if cache.vehicle then
    checkAndTrackMetroTrain(cache.vehicle)
  end
end
