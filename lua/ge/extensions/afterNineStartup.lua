local M = {}
M.dependencies = {"core_paths", "afterNineMusic"}
local tag = "afterNineStartup"
local menuInputGroup = tag .. "Menu"
local level = "garage_v2"
local selectionFile = "settings/afterNineShowroom.json"
local plateText = "AFTERNINE"
local plateDesign = "art/afterNineStartup/licensePlate.sktemplate.json"
local orbitDegreesPerSecond = 4
local defaultFraming = {0, 0, 0}
local cars = {
  {"vivace", "ardente_S_410Q_DCT", "Cherrier Ardente"},
  {"vivace", "tograc_160q_DCT", "Cherrier Tograc"},
  {"sbr", "track", "Hirochi SBR4"},
  {"scintilla", "gts", "Civetta Scintilla"},
  {"bx", "200bx_gtz_M", "Ibishu 200BX GTz"},
  {"covet", "15gtz_turbo_M", "Ibishu Covet GTz Turbo"},
  {"miramar", "sport_coupe", "Ibishu Miramar Sport Coupé"},
  {"sunburst2", "sport_RS2_DCT", "Hirochi Sunburst Sport RS2"},
  {"etkc", "kc8x_ttsport_plus_DCT", "ETK K-Series ttSport+"},
  {"bolide", "390gt", "Civetta Bolide 390 GT"},
  {"bastion", "battlehawk_A", "Bruckell Bastion Battlehawk"},
  {"barstow", "kingsnake", "Gavril Barstow Kingsnake"}
}
-- Azimuth, radius, elevation, FOV, longitudinal/side focus and focus height.
local cameraMarkers = {
  {28, 5.6, 0.51, 43, 0.10, 0, 0.08},
  {62, 5.2, 0.28, 42, 0.27, 0.05, -0.04},
  {97, 4.95, 0.12, 41, 0.23, 0.19, -0.09},
  {137, 5.2, 0.22, 42, -0.06, 0.15, -0.02},
  {173, 5.48, 0.47, 43, -0.23, 0, 0.07},
  {211, 5.78, 0.65, 44, -0.17, 0, 0.12},
  {252, 5.94, 0.76, 45, -0.05, 0, 0.15},
  {295, 5.82, 0.74, 44, 0.03, -0.07, 0.13},
  {334, 5.65, 0.63, 43, 0.10, -0.02, 0.11},
  {6, 5.58, 0.54, 43, 0.14, 0, 0.09}
}
local phase, scene = "idle", nil
local sceneLoaded, exitRequested, restoreMenu, controlsLocked = false, false, false, false
local menuToggleBlocked = false
local selectedCar
local startupMaskSent = false
local optionsPausePending = false
local weatherShell

local function suspendWeatherShell()
  local shell = extensions.sddBodyShell
  if shell and shell.enabled == true then
    weatherShell = shell
    shell.enabled = false
    log("I", tag, "Suspended WeatherFX body-shell baking for the showroom")
  end
end

local function restoreWeatherShell()
  if not weatherShell then return end
  if extensions.sddBodyShell == weatherShell then weatherShell.enabled = true end
  weatherShell = nil
end

local function displayOptions()
  local saved = FS:fileExists(selectionFile) and jsonReadFile(selectionFile) or nil
  local lastConfig = type(saved) == "table" and saved.lastConfig
  local candidates, previous = {}, nil
  for _, car in ipairs(cars) do
    if car[2] == lastConfig then
      previous = car
    else
      candidates[#candidates + 1] = car
    end
  end
  for i = #candidates, 2, -1 do
    local j = math.random(i)
    candidates[i], candidates[j] = candidates[j], candidates[i]
  end
  if previous then candidates[#candidates + 1] = previous end

  for _, car in ipairs(candidates) do
    local config = jsonReadFile(string.format("/vehicles/%s/%s.pc", car[1], car[2]))
    if type(config) == "table" and (type(config.parts) == "table" or type(config.partsTree) == "table") then
      selectedCar = car
      return car[1], {
        config = config, licenseText = plateText,
        additionalVehicleData = {spawnWithEngineRunning = false}
      }
    end
  end
  error("No stock showroom vehicle configuration could be loaded")
end

local function muteStockMusic(active)
  if type(setMainMenuMusicPauseRequest) == "function" then
    setMainMenuMusicPauseRequest(tag, active)
  end
end

local function blockMenuToggle(blocked)
  if menuToggleBlocked == blocked then return end
  core_input_actionFilter.addAction(0, menuInputGroup, blocked)
  menuToggleBlocked = blocked
end

local function updateMenuToggle(routeName)
  blockMenuToggle(routeName == "menu" and not exitRequested and (phase == "loading" or phase == "ready"))
end

local function status(nextPhase)
  phase = nextPhase
  local router = extensions.ui_router
  local current = router and router.getCurrent()
  updateMenuToggle(current and current.resolved and current.resolved.name)
  local music = extensions.afterNineMusic
  if music then
    if nextPhase == "ready" then music.start() else music.stop() end
  end
  guihooks.trigger("AfterNineStartupStatus", phase)
end

local function ownsLevel()
  return core_levels.getLevelName(getMissionFilename() or "") == level
end

local function releaseCamera()
  if scene and core_camera.getActiveGlobalCameraName() == "path" then
    core_camera.setGlobalCameraByName(nil, false)
  end
  if controlsLocked then
    core_input_actionFilter.clearActionMapPlayerMasks(tag)
    core_input_actionFilter.addAction(0, tag, false)
    controlsLocked = false
  end
  scene = nil
end

local function unloadScene(nextPhase, classic)
  releaseCamera()
  local function finish()
    restoreWeatherShell()
    if classic then muteStockMusic(false) end
    status(nextPhase)
    extensions.ui_router.navigate("menu")
  end
  if ownsLevel() then
    status("leaving")
    returnToMainMenu(finish)
  else
    finish()
  end
end

local function fail(message)
  log("W", tag, message)
  unloadScene("unavailable")
end

function M.open()
  if phase ~= "idle" or getMissionFilename() ~= "" or core_gamestate.loading() then
    return phase
  end
  local levelPath = path.getPathLevelMain(level)
  if not levelPath or levelPath == "" then
    status("unavailable")
    return phase
  end
  status("loading")
  local ok, result = pcall(function()
    local model, options = displayOptions()
    suspendWeatherShell()
    return core_levels.startLevel(levelPath, false, nil, {model, options})
  end)
  if not ok or result == false then
    restoreWeatherShell()
    log("W", tag, ok and "Garage level could not start" or tostring(result))
    status("unavailable")
  end
  return phase
end

function M.getStatus()
  return phase
end

function M.getVehicleLabel()
  return selectedCar and selectedCar[3]
end

local function buildCameraPath(car)
  local id = car:getID()
  local center = vec3(be:getObjectOOBBCenterXYZ(id))
  local extents = vec3(be:getObjectOOBBHalfExtentsXYZ(id))
  local forward, up = car:getDirectionVector(), car:getDirectionVectorUp()
  local side = forward:cross(up)
  local halfLength = math.max(extents.x, extents.y)
  local halfWidth = math.min(extents.x, extents.y)
  local scale = clamp(halfLength / 2.2, 0.88, 1.12)
  local markers, baseShots = {}, {}
  for index, marker in ipairs(cameraMarkers) do
    local azimuth, distance, height, fov, along, across, focusHeight = unpack(marker)
    local angle = math.rad(azimuth)
    local radial = forward * math.cos(angle) + side * math.sin(angle)
    local offset = radial * (distance * scale) + up * height
    local length = offset:length()
    local ray = offset / length
    local clear = castRayStatic(center, ray, length)
    local position = center + ray * (clear < length and math.max(0.7, clear - 0.5) or length)
    local focus = center + forward * (halfLength * along) + side * (halfWidth * across) + up * focusHeight
    local aim = (focus - position):normalized()
    local framing = aim:cross(up):normalized() * 0.15
    markers[index] = {
      time = ((azimuth - cameraMarkers[1][1]) % 360) / orbitDegreesPerSecond,
      pos = position, rot = quatFromDir((aim - framing):normalized(), up),
      fov = fov, positionSmooth = 0.5
    }
    baseShots[index] = {pos = position, radial = radial, focus = focus, fov = fov}
  end
  local loopTime = 360 / orbitDegreesPerSecond - markers[#markers].time
  return {name = tag, markers = markers, looped = true, loopTime = loopTime, manualFov = false}, baseShots, up
end

local function updateFraming(dtReal)
  local framing, target = scene.framing, scene.targetFraming
  if framing[1] == target[1] and framing[2] == target[2] and framing[3] == target[3] then return end
  local response = 1 - math.exp(-0.45 * math.min(dtReal, 0.05))
  for i = 1, 3 do
    local delta = target[i] - framing[i]
    framing[i] = math.abs(delta) < 0.002 and target[i] or framing[i] + delta * response
  end
  for i, marker in ipairs(scene.cameraPath.markers) do
    local base = scene.baseShots[i]
    local pos = base.pos + base.radial * framing[1] + scene.up * framing[2]
    local aim = (base.focus - pos):normalized()
    local offset = aim:cross(scene.up):normalized() * 0.15
    marker.pos = pos
    marker.rot = quatFromDir((aim - offset):normalized(), scene.up)
    marker.fov = base.fov + framing[3]
  end
end

local function parkDisplayCar(car)
  car:queueLuaCommand([[
    if electrics.values.ignitionLevel ~= 0 then electrics.setIgnitionLevel(0) end
    electrics.setLightsState(0)
    input.event("throttle", 0, 1)
    input.event("brake", 0, 1)
    input.event("parkingbrake", 1, 1)
  ]])
end

local function removeDisplayOccupants(car)
  local occupants = extensions.gameplay_seatOccupants
  if not occupants then return end
  local id = car:getID()
  occupants.setVehicleOccupantsEnabledOverride(id, false)
  occupants.clearDummyOccupants(id)
  occupants.refreshOccupantMeshes(id)
end

local function beginCamera(car)
  local cameraPath, baseShots, up = buildCameraPath(car)
  local inputFilter = core_input_actionFilter
  controlsLocked = true
  inputFilter.setActionMapPlayerMask(tag, "VehicleCommon", 0)
  inputFilter.setActionMapPlayerMask(tag, "VehicleSpecific", 0)
  inputFilter.setGroup(tag, inputFilter.createActionTemplate({
    "vehicleTeleporting", "vehicleMenues", "physicsControls", "vehicleSwitching",
    "aiControls", "freeCam", "gameCam", "funStuff", "walkingMode", "resetPhysics"
  }, nil, {
    "steering", "accelerate", "brake", "clutch", "parkingbrake", "throttle",
    "activateStarterMotor", "setIgnitionLevel1Momentary", "setIgnitionLevel2Momentary",
    "setIgnitionLevel3Momentary", "setIgnitionLevel1", "setIgnitionLevel2",
    "setIgnitionLevel3", "toggle_headlights", "toggle_hazard_signal", "horn"
  }))
  inputFilter.addAction(0, tag, true)
  parkDisplayCar(car)
  scene = {
    carId = car:getID(), cameraPath = cameraPath, baseShots = baseShots, up = up,
    framing = {0, 0, 0}, targetFraming = defaultFraming, view = "menu"
  }
  core_paths.playPath(cameraPath, 0, {useDtReal = true})
end

local function prepareGarage(car)
  -- The vehicle picker asks about walking whenever a player vehicle is present.
  if not extensions.gameplay_walk then extensions.load("gameplay_walk") end
  if not extensions.gameplay_seatOccupants then extensions.load("gameplay_seatOccupants") end
  removeDisplayOccupants(car)
  local ok, err = pcall(core_vehicles.setPlateText, plateText, car:getID(), plateDesign)
  if not ok then log("W", tag, tostring(err)) end
  beginCamera(car)
end

function M.showClassic()
  if phase == "loading" or phase == "ready" then
    exitRequested = true
  else
    muteStockMusic(false)
  end
  blockMenuToggle(false)
end

function M.onLoadingScreenFadeout()
  -- The engine can still register worldReadyState after this hook returns.
  if phase == "loading" and ownsLevel() then sceneLoaded = true end
end

local function finishGarage()
  local car = getPlayerVehicle(0)
  if not car then
    fail("The showroom vehicle did not spawn")
    return
  end
  local ok, err = pcall(prepareGarage, car)
  if not ok then
    fail(tostring(err))
    return
  end
  if selectedCar and not jsonWriteFile(selectionFile, {lastConfig = selectedCar[2]}, true) then
    log("W", tag, "Could not save the showroom car rotation")
  end
  status("ready")
  extensions.ui_router.navigate("menu")
  log("I", tag, "Startup garage camera ready: " .. (M.getVehicleLabel() or "stock vehicle"))
end

local menuReframes = {
  {"menu", defaultFraming},
  {"options", {-0.20, 0.24, -2.0}},
  {"menu.freeroamLevels", {-0.10, 0.14, 2.0}},
  {"career.profiles", {-0.45, -0.10, -1.5}},
  {"menu.mods", {-0.32, 0.08, -0.8}},
  {"menu.others", {-0.16, 0.19, 0.7}}
}

local function reframeForMenu(name)
  if not scene or not name or core_camera.getActiveGlobalCameraName() ~= "path" then return end
  for _, reframe in ipairs(menuReframes) do
    local route, framing = unpack(reframe)
    if name == route or (route ~= "menu" and name:sub(1, #route + 1) == route .. ".") then
      if scene.view == route then return end
      scene.view = route
      scene.targetFraming = framing
      return
    end
  end
end

function M.onAfterRouteChange(context)
  local name = context.toRoute and context.toRoute.name
  updateMenuToggle(name)
  if phase == "ready" and (name == "play" or name == "pause") then
    restoreMenu = true
  elseif phase == "ready" then
    reframeForMenu(name)
  end
end

function M.onUpdate(dtReal)
  if phase == "ready" and scene then updateFraming(dtReal) end
  if optionsPausePending then
    optionsPausePending = false
    if phase == "ready" and ownsLevel() then
      simTimeAuthority.popPauseRequest("options")
    end
  end
  if not (sceneLoaded or exitRequested or restoreMenu) or core_gamestate.loading() then return end
  if exitRequested and (phase == "ready" or sceneLoaded) then
    sceneLoaded, exitRequested = false, false
    unloadScene("idle", true)
    return
  end
  if sceneLoaded then
    sceneLoaded = false
    finishGarage()
    return
  end
  if not restoreMenu then return end
  restoreMenu = false
  if phase == "ready" and ownsLevel() then
    local route = extensions.ui_router.getCurrent()
    local name = route and route.resolved and route.resolved.name
    if name == "play" or name == "pause" then extensions.ui_router.navigate("menu") end
  end
end

function M.onSimTimePauseCalled(paused)
  -- Options normally pauses a live level. Keep the parked showroom and its ambience running.
  if paused and phase == "ready" then optionsPausePending = true end
end

function M.onVehicleResetted(vehicleId)
  if not scene or vehicleId ~= scene.carId then return end
  local car = be:getObjectByID(vehicleId)
  if car then
    removeDisplayOccupants(car)
    parkDisplayCar(car)
  end
end

function M.onUiReady(uiType)
  if startupMaskSent or uiType ~= "vue" or phase ~= "idle" or getMissionFilename() ~= "" then return end
  local script = readFile("/ui/ui-vue/mods/afterNineStartup/startupMask.js")
  if not script then return end
  startupMaskSent = true
  be:queueJS(script)
end

function M.onClientEndMission()
  releaseCamera()
  restoreWeatherShell()
  blockMenuToggle(false)
  optionsPausePending = false
  sceneLoaded, exitRequested, restoreMenu = false, false, false
  if phase ~= "leaving" then status("idle") end
end

function M.onModDeactivated()
  if FS:fileExists("/scripts/afterNineStartup/modScript.lua") then return end
  M.showClassic()
end

function M.onExtensionUnloaded()
  blockMenuToggle(false)
  if extensions.afterNineMusic then extensions.afterNineMusic.stop() end
  if phase == "ready" and not core_gamestate.loading() then
    unloadScene("idle", true)
  else
    releaseCamera()
    restoreWeatherShell()
    muteStockMusic(false)
  end
end

function M.onExtensionLoaded()
  setExtensionUnloadMode(M, "manual")
  muteStockMusic(true)
  core_input_actionFilter.setGroup(menuInputGroup, {"toggleMenues"})
end

return M
