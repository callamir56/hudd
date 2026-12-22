Weapons = Weapons or {}
Weapons.Client = Weapons.Client or {}

local weaponHashes = {}
local isMonitoringWeapon = false

for weaponName in pairs(Config.WeaponNames or {}) do
  weaponHashes[joaat(weaponName)] = weaponName
end

function Weapons.Client.GetData(weaponHash)
  if not Config.ShowComponents or not Config.ShowComponents.weapon then
    return false
  end

  weaponHash = weaponHash == nil and cache.weapon or weaponHash
  if not weaponHash then
    return false
  end

  local originalWeaponName = weaponHashes[weaponHash]
  local weaponName = Config.WeaponNames and Config.WeaponNames[originalWeaponName]
  local isVehicleWeapon, vehicleWeaponIndex = GetCurrentPedVehicleWeapon(cache.ped)

  if isVehicleWeapon then
    weaponName = "Vehicle Weapon"
  end

  local totalAmmo
  if isVehicleWeapon then
    totalAmmo = GetVehicleWeaponRestrictedAmmo(cache.vehicle, vehicleWeaponIndex) or GetAmmoInPedWeapon(cache.ped, weaponHash)
  else
    totalAmmo = GetAmmoInPedWeapon(cache.ped, weaponHash)
  end

  local _, clipAmmo = GetAmmoInClip(cache.ped, weaponHash)

  return {
    weaponHash = originalWeaponName,
    weaponName = weaponName,
    reserveAmmo = totalAmmo - clipAmmo,
    clipAmmo = clipAmmo
  }
end

local function sendWeaponDataToNui(weaponHash)
  SendNUIMessage({
    type = "weaponData",
    weaponData = Weapons.Client.GetData(weaponHash)
  })
end

local function startWeaponMonitoring()
  CreateThread(function()
    Wait(10)

    if not Config.ShowComponents or not Config.ShowComponents.weapon then
      return
    end

    if not cache.ped or not cache.weapon or isMonitoringWeapon then
      return
    end

    isMonitoringWeapon = true

    while cache.ped and cache.weapon and Utils.Client.IsRunning() do
      Wait(1000)
      sendWeaponDataToNui(cache.weapon)
    end

    isMonitoringWeapon = false
  end)
end

function Weapons.Client.CheckOnLoad()
  if Config.ShowComponents and Config.ShowComponents.weapon and cache.weapon then
    sendWeaponDataToNui(cache.weapon)
    startWeaponMonitoring()
  end
end

if Config.ShowComponents and Config.ShowComponents.weapon then
  lib.onCache("weapon", function(newWeapon)
    sendWeaponDataToNui(newWeapon)
    startWeaponMonitoring()
  end)

  AddEventHandler("CEventGunShot", function(_, shooter)
    if shooter ~= cache.ped then
      return
    end

    sendWeaponDataToNui(cache.weapon)
    startWeaponMonitoring()
  end)
end
