Radar = Radar or {}
Radar.Client = Radar.Client or {}

local MINIMAP_STYLES = {
  square = {
    minimap = {-0.0045, 0.002, 0.15, 0.188888},
    minimap_mask = {0.0, -0.01, 0.12, 0.2},
    minimap_blur = {-0.0305, 0.04, 0.267, 0.272}
  },
  rounded = {
    minimap = {-0.0045, 0.002, 0.15, 0.188888},
    minimap_mask = {0.0, -0.01, 0.12, 0.2},
    minimap_blur = {-0.0305, 0.04, 0.267, 0.272}
  },
  circular = {
    minimap = {-0.008, 0.005, 0.12, 0.202},
    minimap_mask = {0.0, 0.0, 0.111, 0.2},
    minimap_blur = {-0.021, 0.04, 0.192, 0.272}
  }
}

function Radar.Client.DisplayConditionally()
  local inVehicle = cache.vehicle ~= nil and cache.vehicle ~= 0
  local shouldShow = Utils.Client.IsVisible()
    and not UserSettings.Client.IsOpen()
    and (not Config.ShowMinimapOnFoot or UserSettings.Client.Get("showMinimapOnFoot") or inVehicle)

  DisplayRadar(shouldShow)
  SetBigmapActive(false, false)

  if Config.UpdateRadarZoom then
    SetRadarZoom(1100)
  end

  return shouldShow
end

local function isWindowedMode()
  local nuiWidth, nuiHeight = Utils.Client.GetScreenResolution()
  local gameWidth, gameHeight = GetActiveScreenResolution()
  return nuiWidth ~= gameWidth or nuiHeight ~= gameHeight
end

local function getResolutionOffsets(ignoreAspectRatioLimit)
  local _, screenHeight = Utils.Client.GetScreenResolution()
  local xOffset = 0.0
  local yOffset = -0.05

  if ignoreAspectRatioLimit then
    local aspectRatio = Utils.Client.GetAspectRatio()
    local standardAspectRatio = 1.7777777777777777

    if aspectRatio > standardAspectRatio then
      xOffset = (standardAspectRatio - aspectRatio) / 3.6
    end
  end

  if screenHeight < 1400 then yOffset = -0.06 end
  if screenHeight < 1240 then yOffset = -0.07 end
  if screenHeight < 1050 then yOffset = -0.09 end
  if screenHeight < 950 then yOffset = -0.09 end
  if screenHeight < 850 then yOffset = -0.1 end
  if screenHeight < 750 then yOffset = -0.11 end
  if screenHeight < 650 then yOffset = -0.14 end

  return xOffset, yOffset
end

local function calculateAdjustedPosition(baseWidth, baseHeight, offsetX, offsetY, customWidth, customHeight, ignoreAspectRatioLimit)
  local scale = 1.0
  local xOffset, yOffset = getResolutionOffsets(ignoreAspectRatioLimit)
  local screenWidth, screenHeight = Utils.Client.GetScreenResolution()
  local aspectRatio = Utils.Client.GetAspectRatio()
  local standardAspectRatio = 1.7777777777777777

  if customWidth and customWidth > 0 then
    scale = customWidth / baseWidth
  elseif customHeight and customHeight > 0 then
    scale = customHeight / baseHeight
  end

  if offsetX then
    xOffset = xOffset + ((offsetX / screenWidth) * (aspectRatio / standardAspectRatio))
  end

  if offsetY then
    local targetHeight = customHeight or (baseHeight * scale)
    yOffset = yOffset + ((offsetY + (targetHeight - baseHeight)) / screenHeight)
  end

  return xOffset, yOffset, scale
end

local function getDefaultMinimapBounds(ignoreAspectRatioLimit)
  local xOffset, yOffset = getResolutionOffsets(ignoreAspectRatioLimit)
  local safeZone = GetSafeZoneSize()

  SetScriptGfxAlign(string.byte("L"), string.byte("B"))

  local aspectRatio = Utils.Client.GetAspectRatio()
  local standardAspectRatio = 1.7777777777777777
  local baseX = GetScriptGfxPosition(0.0, -0.186888)
  local adjustedX, adjustedY = GetScriptGfxPosition(
    xOffset / (aspectRatio / standardAspectRatio),
    -0.186888 + yOffset
  )

  ResetScriptGfxAlign()

  local gameWidth, gameHeight = GetActiveScreenResolution()
  local nuiWidth, nuiHeight = Utils.Client.GetScreenResolution()

  if aspectRatio > 2 then
    aspectRatio = standardAspectRatio
  end

  local left = nuiWidth * adjustedX
  local top = nuiHeight * adjustedY

  if isWindowedMode() then
    local windowedOffset = ((1920 * gameHeight / 1080) - gameWidth) / 2
    left = left + windowedOffset
    nuiWidth = gameWidth * (nuiHeight / gameHeight)
  end

  local width = (1.0 / nuiWidth) * (nuiWidth / (4 * aspectRatio))
  local scaleFactor = 1

  if aspectRatio > 2 then
    scaleFactor = 0.76
  elseif aspectRatio > 1.8 then
    scaleFactor = 0.995
  end

  width = width * scaleFactor
  width = width * ((nuiWidth * (1 / safeZone)) - (nuiWidth * baseX * 2))

  return left, top, width, nuiHeight / 5.5
end

function Radar.Client.SetMaskAndPosition(style, offsetX, offsetY, customWidth, customHeight, ignoreAspectRatioLimit, showNorthBlip)
  style = style or "rounded"

  local left, top, width, height = getDefaultMinimapBounds(ignoreAspectRatioLimit)

  lib.requestStreamedTextureDict("jgradar")

  local maskTexture = "radarmasksm-rounded"
  if style == "circular" then
    maskTexture = "radarmasksm-circular"
  elseif style == "square" then
    maskTexture = "radarmasksm-square"
  end

  AddReplaceTexture("platform:/textures/graphics", "radarmasksm", "jgradar", maskTexture)
  AddReplaceTexture("platform:/textures/graphics", "radarmask1g", "jgradar", maskTexture)
  SetStreamedTextureDictAsNoLongerNeeded("jgradar")

  if isWindowedMode() then
    left = (1920 * (1 - GetSafeZoneSize())) / 2
  end

  local adjustedX, adjustedY, scale = calculateAdjustedPosition(
    width,
    height,
    offsetX,
    offsetY,
    customWidth,
    customHeight,
    ignoreAspectRatioLimit
  )

  for componentName, dimensions in pairs(MINIMAP_STYLES[style] or MINIMAP_STYLES.rounded) do
    SetMinimapComponentPosition(
      componentName,
      "L", "B",
      (dimensions[1] * scale) + adjustedX,
      (dimensions[2] * scale) + adjustedY,
      dimensions[3] * scale,
      dimensions[4] * scale
    )
  end

  SetBlipAlpha(GetNorthRadarBlip(), showNorthBlip and 255 or 0)
  SetMinimapClipType(style == "circular" and 1 or 0)

  SetBigmapActive(true, false)
  Wait(1)
  SetBigmapActive(false, false)

  return left, top, width, height
end

local radarThreadActive = false

function Radar.Client.CreateRadarThread()
  if radarThreadActive then
    return
  end

  radarThreadActive = true

  -- 2000ms is already cheap; no change needed
  CreateThread(function()
    while Utils.Client.IsRunning() do
      Radar.Client.DisplayConditionally()
      Wait(2000)
    end

    radarThreadActive = false
  end)
end

local hideHudThreadActive = false

function Radar.Client.CreateHideHudComponentsThread()
  if not Config or not Config.HideBaseGameHudComponents then
    return
  end

  -- Don't spawn a thread at all when there's nothing to hide
  local componentList = Config.HideBaseGameHudComponents
  if not componentList or #componentList == 0 then
    return
  end

  if hideHudThreadActive then
    return
  end

  hideHudThreadActive = true

  -- Cache the list length to avoid __len metamethod overhead per frame
  local componentCount = #componentList

  CreateThread(function()
    while Utils.Client.IsRunning() do
      -- HideHudComponentThisFrame must be called every frame; Wait(0) is correct here
      for i = 1, componentCount do
        HideHudComponentThisFrame(componentList[i])
      end

      Wait(0)
    end

    hideHudThreadActive = false
  end)
end
