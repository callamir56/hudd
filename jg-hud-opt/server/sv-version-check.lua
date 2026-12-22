local RESOURCE_NAME = "jg-hud"
local VERSION_URL = ("https://raw.githubusercontent.com/jgscripts/versions/main/%s.txt"):format(RESOURCE_NAME)

local function isVersionOutdated(currentVersion, latestVersion)
  local currentParts = {}
  for part in string.gmatch(currentVersion, "[^.]+") do
    currentParts[#currentParts + 1] = tonumber(part) or 0
  end

  local latestParts = {}
  for part in string.gmatch(latestVersion, "[^.]+") do
    latestParts[#latestParts + 1] = tonumber(part) or 0
  end

  for i = 1, math.max(#currentParts, #latestParts) do
    local currentPart = currentParts[i] or 0
    local latestPart = latestParts[i] or 0

    if currentPart < latestPart then
      return true
    elseif currentPart > latestPart then
      return false
    end
  end

  return false
end

PerformHttpRequest(VERSION_URL, function(statusCode, responseBody)
  if statusCode ~= 200 then
    print("^1Unable to perform update check")
    return
  end

  local currentVersion = GetResourceMetadata(GetCurrentResourceName(), "version", 0)
  if not currentVersion then
    return
  end

  if currentVersion == "dev" then
    print("^3Using dev version")
    return
  end

  local latestVersion = responseBody and responseBody:match("^[^\n]+")
  if not latestVersion then
    return
  end

  if isVersionOutdated(currentVersion:sub(2), latestVersion:sub(2)) then
    print(("^3Update available for %s! (current: ^1%s^3, latest: ^2%s^3)"):format(RESOURCE_NAME, currentVersion, latestVersion))
    print("^3Release notes: discord.gg/jgscripts")
  end
end, "GET")

local function checkArtifactVersion()
  local serverVersion = GetConvar("version", "unknown")
  local artifactNumber = string.match(serverVersion, "v%d+%.%d+%.%d+%.(%d+)")

  if not artifactNumber then
    return
  end

  PerformHttpRequest("https://artifacts.jgscripts.com/check?artifact=" .. artifactNumber, function(statusCode, responseBody, _, errorData)
    if statusCode ~= 200 or errorData then
      print("^1Could not check artifact version^0")
      return
    end

    if not responseBody then
      return
    end

    local data = json.decode(responseBody)
    if data and data.status == "BROKEN" then
      print("^1WARNING: The current FXServer version you are using (artifacts version) has known issues. Please update to the latest stable artifacts: https://artifacts.jgscripts.com^0")
      print("^0Artifact version:^3", artifactNumber, "\n^0Known issues:^3", data.reason, "^0")
    end
  end)
end

CreateThread(function()
  checkArtifactVersion()
end)
