local M = {}
M.dependencies = {"core_paths", "afterNineMusic", "afterNineGaragePack"}
local tag = "afterNineStartup"
local menuInputGroup = tag .. "Menu"
local selectionFile = "settings/afterNineShowroom.json"
local plateText = "AFTERNINE+"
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
local detailMarkers = {
  {28, 4.65, 0.30, 43, 0.34, 0.08, 0.02},
  {62, 3.70, 0.10, 39, 0.52, 0.22, -0.21},
  {97, 3.35, -0.04, 38, 0.53, 0.30, -0.25},
  {137, 3.75, 0.13, 40, -0.24, 0.28, -0.17},
  {173, 4.20, 0.31, 42, -0.55, 0.04, -0.05},
  {211, 3.80, 0.19, 40, -0.51, 0.20, -0.16},
  {252, 3.45, 0.02, 39, -0.42, 0.32, -0.23},
  {295, 4.05, 0.28, 41, 0.23, 0.26, -0.06},
  {334, 4.55, 0.40, 43, 0.38, 0.13, 0.04},
}
local revealMarkers = {
  {35, 6.7, -0.22, 46, 0.19, 0, -0.09},
  {63, 6.1, 0.05, 44, 0.14, 0.06, -0.03},
  {104, 7.0, 0.90, 47, 0.04, 0, 0.04},
  {149, 8.2, 2.35, 49, -0.08, 0, 0.08},
  {190, 7.1, 2.05, 46, -0.17, 0, 0.04},
  {230, 6.4, 0.68, 45, -0.10, 0.07, 0},
  {275, 6.1, -0.12, 44, 0.05, 0.03, -0.07},
  {320, 6.8, 0.12, 47, 0.17, 0, -0.07},
  {357, 7.1, 0.18, 46, 0.18, 0, -0.05},
}
local phase, scene = "idle", nil
local sceneLoaded, exitRequested, restoreMenu, controlsLocked = false, false, false, false
local menuToggleBlocked = false
local studioPanelOpen = false
local selectedCar
local startupMaskSent = false
local optionsPausePending = false
local weatherShell
local garageSettings
local activeLocation
local showroomLightState
local zoneBSpawnWait
local zoneBSpawnX = -300
local carSwap
local ownedShowroomCamera
local showroomOccupantVehicle
local gameplayCameraHandoff

local function getGarageSettings()
  if not garageSettings then garageSettings = extensions.afterNineGaragePack.load(cars) end
  return garageSettings
end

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

local function displayOptions(preferences, lastConfig)
  local pack = extensions.afterNineGaragePack
  local defaults, labels = {}, {}
  for _, car in ipairs(cars) do
    local id = car[1] .. "/" .. car[2] .. ".pc"
    defaults[#defaults + 1], labels[id] = id, car[3]
    if lastConfig == car[2] then lastConfig = id end
  end
  local fixed = preferences.carMode == "fixed" and preferences.fixedCar or nil
  local source = #preferences.pool > 0 and preferences.pool or defaults
  local candidates, previous = {}, nil
  for _, id in ipairs(source) do
    if id == lastConfig then previous = id else candidates[#candidates + 1] = id end
  end
  for i = #candidates, 2, -1 do
    local j = math.random(i)
    candidates[i], candidates[j] = candidates[j], candidates[i]
  end
  if previous then candidates[#candidates + 1] = previous end
  if fixed then table.insert(candidates, 1, fixed) end
  for _, id in ipairs(defaults) do candidates[#candidates + 1] = id end
  for _, id in ipairs(candidates) do
    local car, config = pack.resolveVehicle(id)
    if car then
      car[3] = labels[id] or car[3]
      local options = {
        config = car[4], licenseText = plateText,
        additionalVehicleData = {spawnWithEngineRunning = false}
      }
      pack.applySpawnPaints(car, config, options)
      return car, options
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
  if routeName ~= "menu" or phase ~= "ready" then studioPanelOpen = false end
  blockMenuToggle(routeName == "menu" and not studioPanelOpen and not exitRequested and (phase == "loading" or phase == "ready"))
end

function M.setStudioPanelOpen(open)
  local route = extensions.ui_router.getCurrent()
  studioPanelOpen = open == true
  updateMenuToggle(route and route.resolved and route.resolved.name)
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
  local currentLevel = core_levels.getLevelName(getMissionFilename() or "")
  return activeLocation ~= nil and currentLevel ~= nil and currentLevel:lower() == activeLocation.level:lower()
end

local function installShowroomLightState()
  local environment = core_environment
  local original = environment.getLightState
  local function withShowroomDaylight(...)
    local state = original(...)
    if state or not ownsLevel() or not extensions.isExtensionLoaded("zeitADASV2_getVehData") then return state end
    -- Indoor showrooms have no solar clock. The CCF ADAS reads isNight unconditionally.
    return {time = 0, phase = "day", isNight = false, nightLightsActive = false, nightStart = 0.25, nightEnd = 0.75}
  end
  showroomLightState = {environment = environment, original = original, wrapper = withShowroomDaylight}
  environment.getLightState = withShowroomDaylight
end

local function restoreShowroomLightState()
  local saved = showroomLightState
  showroomLightState = nil
  if saved and saved.environment.getLightState == saved.wrapper then
    saved.environment.getLightState = saved.original
  end
end

local function detachShowroomCamera()
  if not ownedShowroomCamera then return end
  if core_camera.getActiveGlobalCameraName() == ownedShowroomCamera then
    -- BeamNG ignores this camera switch until a player vehicle is available.
    if not getPlayerVehicle(0) then return end
    core_camera.setGlobalCameraByName(nil, false)
    if core_camera.getActiveGlobalCameraName() == ownedShowroomCamera then return end
  end
  ownedShowroomCamera = nil
end

local function releaseCamera()
  if scene or controlsLocked then gameplayCameraHandoff = "waiting" end
  scene = nil
  if controlsLocked then
    controlsLocked = false
    core_input_actionFilter.clearActionMapPlayerMasks(tag)
    core_input_actionFilter.addAction(0, tag, false)
  end
  local occupants = extensions.gameplay_seatOccupants
  if showroomOccupantVehicle and occupants then
    occupants.setVehicleOccupantsEnabledOverride(showroomOccupantVehicle, nil)
  end
  showroomOccupantVehicle = nil
  detachShowroomCamera()
  local pack = extensions.afterNineGaragePack
  if pack then
    pack.restoreLighting()
    pack.restoreStudioTools()
  end
end

local function unloadScene(nextPhase, classic)
  releaseCamera()
  local function finish()
    extensions.afterNineMusic.setGarageAmbience(true)
    restoreShowroomLightState()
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
  status("loading")
  local ok, result = pcall(function()
    local preferences = getGarageSettings()
    local pack = extensions.afterNineGaragePack
    activeLocation = pack.getLocation(preferences.location)
    local levelPath = path.getPathLevelMain(activeLocation.level)
    if not levelPath or levelPath == "" then
      log("W", tag, "Showroom location unavailable: " .. activeLocation.level)
      activeLocation = pack.getLocation("garage")
      levelPath = path.getPathLevelMain(activeLocation.level)
    end
    if not levelPath or levelPath == "" then return false end
    if activeLocation.id ~= "garage" then pack.suppressStudioTools(activeLocation) end
    extensions.afterNineMusic.configure(preferences.track, preferences.volume)
    local saved = FS:fileExists(selectionFile) and jsonReadFile(selectionFile) or nil
    local car, options = displayOptions(preferences, type(saved) == "table" and saved.lastConfig)
    selectedCar = car
    suspendWeatherShell()
    installShowroomLightState()
    return core_levels.startLevel(levelPath, false, nil, {car[1], options})
  end)
  if not ok or result == false then
    extensions.afterNineGaragePack.restoreStudioTools()
    activeLocation = nil
    restoreShowroomLightState()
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

local function buildCameraPath(car, mode)
  local id = car:getID()
  local center = vec3(be:getObjectOOBBCenterXYZ(id))
  local extents = vec3(be:getObjectOOBBHalfExtentsXYZ(id))
  local forward, up = car:getDirectionVector(), car:getDirectionVectorUp()
  local side = forward:cross(up)
  local halfLength = math.max(extents.x, extents.y)
  local halfWidth = math.min(extents.x, extents.y)
  local scale = clamp(halfLength / 2.2, 0.88, 1.12)
  local oversized = halfLength > 3.5 or halfWidth > 1.5 or extents.z > 1.65
  local overviewRadius = math.max(halfLength * 2.4, halfWidth * 3.4, extents.z * 3.1)
  local overviewShot, bestClearance = nil, -math.huge
  local orbitObstructed = false
  local markers, baseShots = {}, {}
  local source = mode == "reveal" and revealMarkers or (mode == "details" and detailMarkers or cameraMarkers)
  local speed = mode == "reveal" and 3 or (mode == "details" and 3.4 or orbitDegreesPerSecond)
  local studio = activeLocation and activeLocation.id ~= "garage"
  for index, marker in ipairs(source) do
    local azimuth, distance, height, fov, along, across, focusHeight = unpack(marker)
    if studio then
      distance = distance + 0.65
      height = height + 0.30
    end
    local angle = math.rad(azimuth)
    local radial = forward * math.cos(angle) + side * math.sin(angle)
    if oversized then
      distance = math.max(distance, overviewRadius / scale)
      height = math.max(height, extents.z * 0.45)
      fov = math.max(fov, 56)
      along, across, focusHeight = 0, 0, -extents.z * 0.06
    end
    local offset = radial * (distance * scale) + up * height
    local length = offset:length()
    local ray = offset / length
    local clear = castRayStatic(center, ray, length)
    local shotDistance = clear < length and math.max(0.7, clear - 0.5) or length
    local position = center + ray * shotDistance
    if oversized then
      -- Measure how far the cast leaves the camera outside the vehicle's bounds.
      local bodyExit = math.min(
        halfLength / math.max(math.abs(ray:dot(forward)), 0.001),
        halfWidth / math.max(math.abs(ray:dot(side)), 0.001),
        extents.z / math.max(math.abs(ray:dot(up)), 0.001)
      )
      local clearance = shotDistance - bodyExit
      if clearance > bestClearance then
        overviewShot, bestClearance = index, clearance
      end
      if clearance < math.max(1.5, overviewRadius * 0.36) then orbitObstructed = true end
      fov = clamp(math.deg(2 * math.atan(math.tan(math.rad(fov * 0.5)) * length / shotDistance)), fov, 85)
    end
    local focus = center + forward * (halfLength * along) + side * (halfWidth * across) + up * focusHeight
    local aim = (focus - position):normalized()
    local framing = aim:cross(up):normalized() * 0.15
    markers[index] = {
      time = ((azimuth - source[1][1]) % 360) / speed,
      pos = position, rot = quatFromDir((aim - framing):normalized(), up),
      fov = fov, positionSmooth = 0.5
    }
    baseShots[index] = {pos = position, radial = radial, focus = focus, fov = fov}
  end
  local loopTime = 360 / speed - markers[#markers].time
  local fixedShot = mode == "fixed" and (overviewShot or 1) or (orbitObstructed and overviewShot)
  return {name = tag, markers = markers, looped = true, loopTime = loopTime, manualFov = false}, baseShots, up, fixedShot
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
    local drivetrain = controller.mainController
    if drivetrain and drivetrain.setGearboxMode and drivetrain.gearboxBehavior ~= "realistic" then
      drivetrain.setGearboxMode("realistic")
    end
    if drivetrain and drivetrain.shiftToGearIndex then
      drivetrain.shiftToGearIndex(0)
    end
    if electrics.values.ignitionLevel ~= 0 then electrics.setIgnitionLevel(0) end
    electrics.setLightsState(0)
    electrics.set_fog_lights(false)
    electrics.set_warn_signal(false)
    electrics.set_lightbar_signal(0)
    input.event("throttle", 0, 1)
    input.event("brake", 0, 1)
    input.event("parkingbrake", 1, 1)
  ]])
end

local function removeDisplayOccupants(car)
  local occupants = extensions.gameplay_seatOccupants
  if not occupants or not ownsLevel() then return end
  local id = car:getID()
  if showroomOccupantVehicle and showroomOccupantVehicle ~= id then
    occupants.setVehicleOccupantsEnabledOverride(showroomOccupantVehicle, nil)
  end
  if occupants.setVehicleOccupantsEnabledOverride(id, false) then showroomOccupantVehicle = id end
  occupants.refreshOccupantMeshes(id)
end

local function setShowroomCamera(car, mode)
  local cameraPath, baseShots, up, fixedShot = buildCameraPath(car, mode)
  scene = {
    carId = car:getID(), cameraPath = cameraPath, baseShots = baseShots, up = up,
    framing = {0, 0, 0}, targetFraming = defaultFraming, view = "menu", mode = mode
  }
  if fixedShot then
    local shot = cameraPath.markers[fixedShot]
    local direction = shot.rot * vec3(0, 1, 0)
    core_camera.setGlobalCameraByName("scriptedFree", false, {
      pos = shot.pos, fov = shot.fov, locked = true,
      yawDeg = math.deg(math.atan2(direction.x, direction.y)),
      pitchDeg = math.deg(math.asin(clamp(-direction.z, -1, 1))),
    })
  else
    core_paths.playPath(cameraPath, 0, {useDtReal = true})
  end
  local expectedCamera = fixedShot and "scriptedFree" or "path"
  if core_camera.getActiveGlobalCameraName() == expectedCamera then ownedShowroomCamera = expectedCamera end
end

local function beginCamera(car)
  gameplayCameraHandoff = nil
  local inputFilter = core_input_actionFilter
  controlsLocked = true
  inputFilter.setActionMapPlayerMask(tag, "VehicleCommon", 0)
  inputFilter.setActionMapPlayerMask(tag, "VehicleSpecific", 0)
  inputFilter.setGroup(tag, inputFilter.createActionTemplate({
    "vehicleTeleporting", "vehicleMenues", "physicsControls", "vehicleSwitching",
    "aiControls", "freeCam", "funStuff", "walkingMode", "resetPhysics"
  }, nil, {
    "steering", "accelerate", "brake", "clutch", "parkingbrake", "throttle",
    "activateStarterMotor", "setIgnitionLevel1Momentary", "setIgnitionLevel2Momentary",
    "setIgnitionLevel3Momentary", "setIgnitionLevel1", "setIgnitionLevel2",
    "setIgnitionLevel3", "toggle_headlights", "toggle_hazard_signal", "horn",
    "switch_camera_next", "switch_camera_prev",
    "camera_1", "camera_2", "camera_3", "camera_4", "camera_5",
    "camera_6", "camera_7", "camera_8", "camera_9", "camera_10"
  }))
  inputFilter.addAction(0, tag, true)
  parkDisplayCar(car)
  setShowroomCamera(car, getGarageSettings().camera)
end

local function applyShowroomPlate(car)
  core_vehicles.setPlateText(plateText, car:getID(), plateDesign)
  if not (settings.getValue("SkipGenerateLicencePlate") or car:getDynDataFieldbyName("licenseNoGen", 0)) then return end
  local design = jsonReadFile(plateDesign)
  if not design then return end
  -- The thumbnail environment may skip generated plates; render only this parked display car.
  for _, format in ipairs({"30-15", "52-11"}) do
    extensions.core_skiaTemplate.renderToVehicle(car, design, format, plateText)
  end
end

local function isCarInZoneB(car)
  if not car then return false end
  local center = vec3(be:getObjectOOBBCenterXYZ(car:getID()))
  return math.abs(center.x - zoneBSpawnX) < 15 and math.abs(center.y) < 15 and math.abs(center.z) < 10
end

local function prepareGarage(car)
  -- The vehicle picker asks about walking whenever a player vehicle is present.
  if not extensions.gameplay_walk then extensions.load("gameplay_walk") end
  if not extensions.gameplay_seatOccupants then extensions.load("gameplay_seatOccupants") end
  removeDisplayOccupants(car)
  local preferences = getGarageSettings()
  extensions.afterNineMusic.setGarageAmbience(preferences.ambience)
  local pack = extensions.afterNineGaragePack
  pack.applyPaints(car, pack.getPaints(preferences, selectedCar[2]), nil, selectedCar)
  local ok, err = pcall(applyShowroomPlate, car)
  if not ok then log("W", tag, tostring(err)) end
  if activeLocation.id == "garage" then
    local lit, lightingError = pcall(pack.applyLighting, preferences.lighting)
    if not lit then log("W", tag, tostring(lightingError)) end
  else
    if activeLocation.id == "legacyZoneB" and not isCarInZoneB(car) then
      error("The showroom vehicle is outside Zone B")
    end
    if pack.prepareStudio(activeLocation.id, preferences.zoneBBackground) == false then
      error("Zone B floor objects are unavailable")
    end
  end
  beginCamera(car)
end

function M.getGarageOptions()
  local pack = extensions.afterNineGaragePack
  local currentId = selectedCar and selectedCar[2]
  local settings = deepcopy(getGarageSettings())
  settings.paints = pack.getPaints(settings, currentId)
  settings.paintByVehicle = nil
  settings.paintVehicleId = currentId
  return {
    catalogue = pack.getVehicleCatalogue(),
    recent = pack.getRecentVehicleCards(),
    factoryPalette = pack.getFactoryPalette(selectedCar),
    currentModel = selectedCar and selectedCar[1],
    settings = settings,
    tracks = extensions.afterNineGaragePack.musicFiles(),
    locations = extensions.afterNineGaragePack.locations,
    activeLocation = activeLocation and activeLocation.id,
    zoneBBackgrounds = pack.getZoneBBackgroundLabels(),
    switching = carSwap ~= nil,
  }
end

function M.switchZoneBBackground(index)
  if phase ~= "ready" or carSwap or not ownsLevel() or activeLocation.id ~= "legacyZoneB" then return false end
  if not isCarInZoneB(getPlayerVehicle(0)) then return false end
  local pack = extensions.afterNineGaragePack
  local previous = getGarageSettings()
  local nextSettings = deepcopy(previous)
  nextSettings.zoneBBackground = index
  if not pack.applyZoneBBackground(nextSettings.zoneBBackground) then return false end
  local saved = pack.save(nextSettings, cars)
  if not saved then
    pack.applyZoneBBackground(previous.zoneBBackground)
    return false
  end
  garageSettings = saved
  return saved.zoneBBackground
end

function M.getGarageVehicleConfigs(model, sub, brand)
  return extensions.afterNineGaragePack.getVehicleConfigs(model, sub, brand)
end

local function lineupChanged(previous, nextSettings)
  if previous.carMode ~= nextSettings.carMode then return true end
  if nextSettings.carMode == "fixed" then return previous.fixedCar ~= nextSettings.fixedCar end
  return table.concat(previous.pool, "|") ~= table.concat(nextSettings.pool, "|")
end

local function replaceDisplayCar(preferences)
  local current = getPlayerVehicle(0)
  if not current or current:getID() ~= scene.carId then error("Showroom vehicle unavailable") end
  local choice, options = displayOptions(preferences, selectedCar and selectedCar[2])
  if selectedCar and choice[2] == selectedCar[2] then return false end
  options.keepOtherVehRotation = true
  options.safeSpawn = true
  carSwap = {id = current:getID(), choice = choice, remaining = 10}
  local ok, vehicle = pcall(core_vehicles.replaceVehicle, choice[1], options, current)
  if not ok or not vehicle then
    carSwap = nil
    error(ok and "Could not replace the showroom vehicle" or tostring(vehicle))
  end
  carSwap.id = vehicle:getID()
  return true
end

function M.saveGarageOptions(value, carOnly, redraw)
  if phase ~= "ready" or not scene or carSwap or not ownsLevel() or type(value) ~= "table" then return false end
  local previous = getGarageSettings()
  if carOnly then
    value = {
      carMode = value.carMode, fixedCar = value.fixedCar, pool = value.pool,
      location = previous.location,
      lighting = previous.lighting, camera = previous.camera, volume = previous.volume, track = previous.track,
      ambience = previous.ambience,
      zoneBBackground = previous.zoneBBackground,
    }
  end
  local pack = extensions.afterNineGaragePack
  local paintId = selectedCar and selectedCar[2]
  value.paintByVehicle = deepcopy(previous.paintByVehicle)
  if not carOnly and paintId and value.paintVehicleId == paintId and type(value.paints) == "table" then
    value.paintByVehicle[paintId] = value.paints
  end
  local nextSettings = pack.save(value, cars)
  if not nextSettings then return false end
  garageSettings = nextSettings
  local ok, err = pcall(function()
    extensions.afterNineMusic.configure(nextSettings.track, nextSettings.volume)
    extensions.afterNineMusic.setGarageAmbience(nextSettings.ambience)
    if activeLocation.id == "garage" and previous.lighting ~= nextSettings.lighting then
      extensions.afterNineGaragePack.applyLighting(nextSettings.lighting)
    end
    if redraw or lineupChanged(previous, nextSettings) then replaceDisplayCar(nextSettings) end
    if not carSwap and (not carOnly or scene.mode ~= nextSettings.camera) then
      local car = be:getObjectByID(scene.carId)
      if car then
        if not carOnly then
          pack.applyPaints(car, pack.getPaints(nextSettings, paintId), pack.getPaints(previous, paintId), selectedCar)
        end
        if scene.mode ~= nextSettings.camera then setShowroomCamera(car, nextSettings.camera) end
      end
    end
  end)
  if not ok then
    log("W", tag, tostring(err))
    return {saved = true, live = false, locationPending = nextSettings.location ~= activeLocation.id}
  end
  return {
    saved = true, live = true, switching = carSwap ~= nil,
    locationPending = nextSettings.location ~= activeLocation.id,
  }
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

local function finishGarage(dtReal)
  local car = getPlayerVehicle(0)
  if not car then
    fail("The showroom vehicle did not spawn")
    return
  end
  if activeLocation.id == "legacyZoneB" and not isCarInZoneB(car) then
    if not zoneBSpawnWait then
      local pack = extensions.afterNineGaragePack
      local ok, err = pcall(function()
        if not pack.prepareStudio("legacyZoneB", getGarageSettings().zoneBBackground) then
          error("Zone B floor objects are unavailable")
        end
        -- Level startup overrides the vehicle spawn pose with the default spawn point.
        spawn.safeTeleport(car, vec3(zoneBSpawnX, 0, 1), quat(0, 0, -1, 0))
      end)
      if not ok then
        fail(tostring(err))
        return
      end
      zoneBSpawnWait = 2
    else
      zoneBSpawnWait = zoneBSpawnWait - dtReal
      if zoneBSpawnWait <= 0 then
        zoneBSpawnWait = nil
        fail("The showroom vehicle could not reach Zone B")
        return
      end
    end
    sceneLoaded = true
    return
  end
  zoneBSpawnWait = nil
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

function M.onVehicleSpawned(vehicleId)
  if carSwap and vehicleId == carSwap.id then
    carSwap.spawned = true
    carSwap.settleTime = 0.18
  end
end

local function updateCarSwap(dtReal)
  local swap = carSwap
  if not swap then return end
  swap.remaining = swap.remaining - dtReal
  if not swap.spawned and swap.remaining > 0 then return end
  if swap.spawned and swap.settleTime > 0 then
    swap.settleTime = swap.settleTime - dtReal
    return
  end
  carSwap = nil
  local car = be:getObjectByID(swap.id)
  if swap.spawned and car and ownsLevel() then
    local previous = selectedCar
    selectedCar = swap.choice
    local ok, err = pcall(prepareGarage, car)
    if ok then
      jsonWriteFile(selectionFile, {lastConfig = selectedCar[2]}, true)
      local pack = extensions.afterNineGaragePack
      guihooks.trigger("AfterNineGarageCarChanged", selectedCar[3], selectedCar[1], pack.getFactoryPalette(selectedCar),
        selectedCar[2], pack.getPaints(getGarageSettings(), selectedCar[2]))
      return
    end
    selectedCar = previous
    log("W", tag, tostring(err))
  end
  guihooks.trigger("AfterNineGarageCarChanged", false)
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

function M.onPlayerCameraReady()
  if gameplayCameraHandoff == "waiting" and not scene and phase == "idle" then
    gameplayCameraHandoff = "ready"
  end
end

local function restoreEnabledGameplayCamera()
  if gameplayCameraHandoff ~= "ready" then return end
  local car = getPlayerVehicle(0)
  local available = car and core_camera.getCameraDataById(car:getID())
  if not available then return end
  gameplayCameraHandoff = nil
  if core_camera.getActiveGlobalCameraName() then return end
  local selected = core_camera.getActiveCamName(0)
  local configuration = core_camera.getConfigurationReadOnly()
  for _, camera in ipairs(configuration) do
    if camera.name == selected and camera.enabled == false then
      for _, candidate in ipairs(configuration) do
        local mode = available[candidate.name]
        if candidate.enabled and mode and not mode.hidden then
          core_camera.setByName(0, candidate.name, false)
          return
        end
      end
    end
  end
end

function M.onUpdate(dtReal)
  if not scene and ownedShowroomCamera then detachShowroomCamera() end
  restoreEnabledGameplayCamera()
  if phase == "ready" then updateCarSwap(dtReal) end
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
    finishGarage(dtReal)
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
  if phase ~= "ready" or not ownsLevel() or not scene or vehicleId ~= scene.carId then return end
  local car = be:getObjectByID(vehicleId)
  if car then
    removeDisplayOccupants(car)
    local pack = extensions.afterNineGaragePack
    pack.applyPaints(car, pack.getPaints(getGarageSettings(), selectedCar[2]), nil, selectedCar)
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
  carSwap = nil
  zoneBSpawnWait = nil
  releaseCamera()
  activeLocation = nil
  restoreShowroomLightState()
  restoreWeatherShell()
  extensions.afterNineMusic.setGarageAmbience(true)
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
  if extensions.afterNineMusic then
    extensions.afterNineMusic.setGarageAmbience(true)
    extensions.afterNineMusic.stop()
  end
  if phase == "ready" and not core_gamestate.loading() then
    unloadScene("idle", true)
  else
    releaseCamera()
    restoreShowroomLightState()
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
