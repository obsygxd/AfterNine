local M = {}
M.dependencies = {"core_paths", "afterNineMusic", "afterNineGaragePack", "afterNineCameras"}
local tag = "afterNineStartup"
local menuInputGroup = tag .. "Menu"
local selectionFile = "settings/afterNineShowroom.json"
local function displayPlate(settings)
  return settings and settings.plate and settings.plate ~= "" and settings.plate or "AFTERNINE+"
end
local plateDesign = "/art/afterNineStartup/licensePlate.sktemplate.json"
local defaultFraming = {0, 0}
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
local phase, scene = "idle", nil
local speakerPosition
local sceneLoaded, exitRequested, restoreMenu, controlsLocked = false, false, false, false
local menuToggleBlocked = false
local studioPanelOpen = false
local studioTyping = false
local selectedCar
local startupMaskSent = false
local optionsPausePending = false
local weatherShell
local garageSettings
local activeLocation
local showroomLightState
local zoneBSpawnWait
local pitLaneSettle
local zoneBSpawnX = -300
local carSwap
local plateRetry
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

local function vehicleSpawnOptions(preferences, car, config)
  local options = {config=car[4], additionalVehicleData={spawnWithEngineRunning=false}}
  if preferences.customPlate ~= false then
    options.licenseText = displayPlate(preferences)
  else
    -- Do not carry the AfterNine text into the replacement car. A saved
    -- config's own license name takes priority over a game-generated one.
    local pc = config
    if type(pc)=="table" and type(pc.vehicles)=="table" and type(pc.vehicles[1])=="table" then pc=pc.vehicles[1] end
    local license = type(pc)=="table" and pc.licenseName
    if type(license)=="string" and license~="" then
      options.licenseText=license
    elseif type(core_vehicles.makeVehicleLicenseText)=="function" then
      local ok, text=pcall(core_vehicles.makeVehicleLicenseText)
      if ok and type(text)=="string" and text~="" then options.licenseText=text end
    end
  end
  extensions.afterNineGaragePack.applySpawnPaints(car,config,options)
  return options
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
      return car, vehicleSpawnOptions(preferences,car,config)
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

-- BeamNG's embedded Chromium must explicitly own keyboard input when
-- editing a field. Release it whenever the Studio is no longer active.
local function setStudioTyping(active)
  active = active == true
  if not active and not studioTyping then return true end
  if type(setCEFTyping) ~= "function" then return false end
  local ok, err = pcall(setCEFTyping, active)
  if ok then studioTyping = active else log("W", tag, "Studio keyboard focus: " .. tostring(err)) end
  return ok
end

function M.setStudioTyping(active)
  if active and (not studioPanelOpen or phase ~= "ready" or exitRequested) then return false end
  return setStudioTyping(active)
end

local function updateMenuToggle(routeName)
  if routeName ~= "menu" or phase ~= "ready" then
    studioPanelOpen = false
    setStudioTyping(false)
  end
  blockMenuToggle(routeName == "menu" and not studioPanelOpen and not exitRequested and (phase == "loading" or phase == "ready"))
end

local paintSaveDelay
local function flushPaint()
  if not paintSaveDelay then return end
  paintSaveDelay = nil
  local pack = extensions.afterNineGaragePack
  if not pack or not garageSettings then return end
  local ok, saved = pcall(pack.save, garageSettings, cars)
  if not ok or not saved then
    log("W", tag, "Unable to save the current paint")
    guihooks.trigger("AfterNinePaintSaveFailed")
  end
end

function M.setStudioPanelOpen(open)
  if not open then setStudioTyping(false); flushPaint() end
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

local savedFocus
local function resetFocus()
  if not savedFocus then return end
  local original = savedFocus
  savedFocus = nil
  pcall(function()
    local fx = scenetree.findObject("DOFPostEffect")
    if not fx or fx:getId() ~= original.id then return end
    for k,v in pairs(original.fields) do fx[k]=v end
    if original.enabled then fx:enable() else fx:disable() end
  end)
end

local function focusCamera(sharpEnd, strength, lens)
  local fx = scenetree.findObject("DOFPostEffect")
  if not fx then return end
  if not savedFocus then
    local old = {fields={},enabled=fx:isEnabled(),id=fx:getId()}
    for _,k in ipairs({"focalDist","autoFocusEnabled","debugModeEnabled","nearBlurMax","farBlurMax","nearSlope","farSlope","minRange","maxRange"}) do
      old.fields[k] = fx[k]
    end
    savedFocus=old
    fx.autoFocusEnabled=false
    fx.debugModeEnabled=false
    fx:enable()
  end
  if not savedFocus.far then
    local info = scenetree.findObject("theLevelInfo")
    local far = info and tonumber(info.visibleDistance)
    if not far and VariableRegistry and VariableRegistry.get then
      local ok,value = pcall(VariableRegistry.get, "$Param::FarDist")
      if ok then far = tonumber(value) end
    end
    savedFocus.far = far and far>0 and far or 1000
  end
  -- In BeamNG's DOF_Final the far equation must clear the near intercept.
  -- With zero range the first blurred depth is focalDist * (1 + |near|/farSlope).
  -- Solve for that plane, so moving the slider never pulls blur onto the car.
  local amount = math.max(0,math.min(1,strength*.01))
  local lensFactor = math.max(.82,math.min(1.16,32/math.max(1,lens)))
  local rate = (.045 + .075*amount) * lensFactor
  local ratio = savedFocus.far * rate / 2000
  fx.nearBlurMax = 0
  -- Keep the blend below the coarse large-blur pass even at full strength.
  fx.farBlurMax = .46 * amount * (1.25 - .25*amount)
  fx.minRange,fx.maxRange = 0,0
  fx.nearSlope = -8
  fx.farSlope = 8*ratio
  fx.focalDist = sharpEnd * ratio / (1 + ratio)
end

-- Parked vehicle only. The floor is flat at Z=0, with no collision on the penumbra meshes.
local contactWait, contactWarned = 0, false
local lastContact = {}
local function placeContact(name, p, q, sx, sy, height)
  local prev = lastContact[name]
  if not p and not prev then return end
  if p and prev and math.abs(p.x-prev.x)+math.abs(p.y-prev.y)+math.abs(prev.sx-sx)
     + math.abs(prev.sy-sy)+math.abs(prev.qz-q.z)+math.abs(prev.qw-q.w)<.001 then return end
  local mesh = scenetree.findObject(name)
  if not mesh then lastContact[name] = nil return end
  if not p then
    mesh:setHidden(true)
    lastContact[name] = nil
    return
  end
  mesh:setScale(vec3(sx, sy, 1))
  mesh:setPosRot(p.x, p.y, height, q.x, q.y, q.z, q.w)
  lastContact[name] = {x=p.x,y=p.y,sx=sx,sy=sy,qz=q.z,qw=q.w}
  if not prev then mesh:setHidden(false) end
end

local function syncFloor(car)
  local count, body = 0, false
  if car then
    local id = car:getID()
    local center = vec3(be:getObjectOOBBCenterXYZ(id))
    local ext = vec3(be:getObjectOOBBHalfExtentsXYZ(id))
    local fwd = vec3(car:getDirectionVector())
    fwd.z = 0
    if fwd:squaredLength() > .01 and math.abs(center.x) < 5 and math.abs(center.y) < 6
        and center.z > 0 and center.z < 2.6 and math.min(ext.x,ext.y) > .05 then
      fwd:normalize()
      local len,w = math.max(ext.x,ext.y),math.min(ext.x,ext.y)
      local rot = quatFromDir(fwd,vec3(0,0,1))
      -- The footprint sits above the 1.3 mm finish. Scale the soft edge
      -- with body size, with a cap on the penumbra on long vehicles.
      local shadowWidth = 2*w + math.min(1.09,.98*w)
      local shadowLength = 2*len + math.min(1.54,.64*len)
      placeContact("of_footprint0",center,rot,shadowWidth,shadowLength,.0034)
      body = true
      local base = car:getPosition()
      for i=0,math.min(7,car:getWheelCount()-1) do
        local nodes = car:getWheelAxisNodes(i)
        if nodes and nodes[1] then
          local a = car:getNodePosition(nodes[1])
          local b = nodes[2] and car:getNodePosition(nodes[2]) or a
          if a and b then
            local hub = base + (a+b)*.5
            if hub.z > .07 and hub.z < .96 then
              local size = math.max(.54,math.min(1.12,2.32*hub.z))
              placeContact("of_touch"..count,hub,rot,size,size*1.12,.0051)
              count = count+1
            end
          end
        end
      end
    end
  end
  if not body then placeContact("of_footprint0") end
  for i=count,7 do placeContact("of_touch"..i) end
end

local function updateFloor(car)
  if not activeLocation or (activeLocation.id ~= "officina" and activeLocation.id ~= "tiber") then return end
  local ok, err = pcall(syncFloor, car)
  if not ok then
    pcall(syncFloor, nil)
    if not contactWarned then log("W",tag,"Contact shading: "..tostring(err)) end
    contactWarned = true
  end
end

local function releaseCamera()
  setStudioTyping(false)
  updateFloor(nil)
  lastContact, contactWait, contactWarned = {}, 0, false
  resetFocus()
  flushPaint()
  if scene or controlsLocked then gameplayCameraHandoff = "waiting" end
  scene = nil
  speakerPosition = nil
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
    if not activeLocation.outdoor and not activeLocation.hasLighting then
      pack.suppressStudioTools(activeLocation)
    end
    extensions.afterNineMusic.configure(preferences, activeLocation.id)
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

local function startShowroomPath(path)
  scene.cameraPath, scene.elapsed = path, 0
  scene.beatAt,scene.beatCut=nil,nil
  scene.focusFailed=nil
  scene.pendingPath, scene.switchIn, scene.lastDip = nil, nil, nil
  local cameras = extensions.afterNineCameras
  local globals = core_camera.getGlobalCameras and core_camera.getGlobalCameras()
  local drive = globals and globals.scriptedFree
  if drive and drive.setPose and drive.setFOV then
    local pos, yaw, pitch, roll, lens = cameras.sample(path, 0, scene.framing[1], scene.framing[2])
    core_camera.setGlobalCameraByName("scriptedFree", false, {
      pos = pos, fov = lens, locked = true, driveRot = true, allowLookWhenLocked = false,
      smoothPos = 0, smoothRot = 0, yawDeg = yaw, pitchDeg = pitch, rollDeg = roll,
    })
    drive:setPose(pos, yaw, pitch, roll)
    scene.driver = "scriptedFree"
  else
    core_paths.playPath(cameras.nativePath(path), 0, {useDtReal = true})
    scene.driver = "path"
  end
  if core_camera.getActiveGlobalCameraName() == scene.driver then ownedShowroomCamera = scene.driver end
end

local function setShowroomCamera(car, mode, changingPreset)
  local studio = activeLocation and activeLocation.id ~= "garage"
  local path = extensions.afterNineCameras.buildPath(car, mode, studio, garageSettings, activeLocation and activeLocation.id)
  if changingPreset and scene and scene.carId == car:getID() and core_camera.getActiveGlobalCameraName() == scene.driver then
    -- Change presets under a short dip. Never interpolate a straight line
    -- through the car, even when switching from front to rear while moving.
    scene.mode, scene.pendingPath = mode, path
    if not scene.switchIn then
      scene.switchIn = .24
      guihooks.trigger("AfterNineCameraDip", scene.switchIn)
    end
    return
  end
  if not speakerPosition then speakerPosition = car:getPosition() + vec3(5, -3, 2.5) end
  scene = {carId = car:getID(), mode = mode, view = "menu", framing = {0, 0}, targetFraming = defaultFraming}
  startShowroomPath(path)
end

local function updateShowroomCamera(dtReal)
  if core_camera.getActiveGlobalCameraName() ~= scene.driver then resetFocus() return end
  local dt = math.max(0, math.min(dtReal, .08))
  if scene.photo then dt=0 end
  if scene.pendingPath then
    scene.switchIn = scene.switchIn - dt
    if scene.switchIn <= 0 then
      startShowroomPath(scene.pendingPath)
      return
    end
  end

  local path = scene.cameraPath
  local depth = garageSettings and garageSettings.depth or 0
  if depth<=0 or scene.view~="menu" then resetFocus() end
  if path.duration <= 0 and depth<=0 then return end
  -- Apply the route's small framing offset to the aim only. Keep the rig,
  -- lens and car clearances independent of which menu is open.
  local gain = 1 - math.exp(-1.65 * dt)
  for i = 1, 2 do
    local current = scene.framing[i]
    scene.framing[i] = current + (scene.targetFraming[i] - current) * gain
  end
  scene.elapsed = scene.elapsed + dt
  if scene.beatCut then
    scene.beatCut=scene.beatCut-dt
    if scene.beatCut<=0 then
      scene.elapsed=scene.beatAt
      scene.beatCut,scene.beatAt,scene.lastDip=nil,nil,nil
    end
  end
  if path.duration>0 and scene.elapsed >= path.duration then
    scene.elapsed = scene.elapsed % path.duration
    scene.lastDip = nil
  end
  local pos, yaw, pitch, roll, lens, shot, remaining, direction =
    extensions.afterNineCameras.sample(path, scene.elapsed, scene.framing[1], scene.framing[2])
  if depth>0 and direction and scene.view=="menu" and not scene.focusFailed then
    local sharpEnd = extensions.afterNineCameras.focusLimit(path,pos,direction)
    if not pcall(focusCamera,sharpEnd,depth,lens) then
      resetFocus()
      scene.focusFailed=true
      log("W",tag,"Depth of field unavailable")
    end
  end
  if not scene.photo and not scene.beatCut and shot.dip and remaining <= shot.dip and scene.lastDip ~= shot and not scene.pendingPath then
    scene.lastDip = shot
    if scene.view == "menu" then guihooks.trigger("AfterNineCameraDip", remaining) end
  end
  if scene.driver == "scriptedFree" then
    local camera = core_camera.getGlobalCameras().scriptedFree
    if camera then
      camera:setPose(pos, yaw, pitch, roll)
      camera:setFOV(lens)
    end
  end
end

function M.menuBeat()
  if phase~="ready" or not scene or scene.view~="menu" or scene.photo or scene.driver~="scriptedFree"
    or scene.pendingPath or scene.preview or scene.beatCut or carSwap
    or not (garageSettings and garageSettings.beatSync) then return end
  local shots=scene.cameraPath.shots
  if #shots<2 or not shots[1].dip then return end
  local i=#shots
  while i>1 and shots[i].start>scene.elapsed do i=i-1 end
  if scene.lastDip==shots[i] then return end
  local t=scene.elapsed-shots[i].start
  if t<math.min(2.6,shots[i].duration*.55) or shots[i].duration-t<.75 then return end
  scene.beatCut,scene.beatAt=.09,shots[i%#shots+1].start
  guihooks.trigger("AfterNineCameraDip",.09)
end

-- Only sample input during Idle. The game can stop sending CEF pointer
-- events when the entire menu is transparent or the cursor is hidden.
local function cursorXY()
  local canvas = scenetree.findObject("Canvas")
  if not canvas then return end
  local x,y
  if canvas.getCursorPosXY then
    x,y = canvas:getCursorPosXY()
  elseif canvas.getCursorPos then
    local pos=canvas:getCursorPos()
    if pos then x,y=pos.x,pos.y end
  end
  if x and y and not (x == -1 and y == -1) then return x,y end
end

local function mouseDelta()
  if not ui_imgui or not ui_imgui.GetIO then return false end
  local delta = ui_imgui.GetIO().MouseDelta
  return delta and (math.abs(delta.x)>=1 or math.abs(delta.y)>=1)
end

local function showMenuCursor()
  if type(lockMouse)=="function" then pcall(lockMouse,false) end
  local canvas=scenetree.findObject("Canvas")
  if canvas and canvas.setCursorVisible then canvas:setCursorVisible(true) end
end

local function updateMenuPointer(dt)
  if scene.view~="menu" or studioPanelOpen or exitRequested then
    scene.cursorRetry=nil
    return
  end
  if scene.cursorRetry then
    scene.cursorRetry=scene.cursorRetry-dt
    if scene.cursorRetry<=0 then
      scene.cursorRetry=nil
      pcall(showMenuCursor)
    end
  end
  if not scene.idle or scene.photo or carSwap then return end
  if scene.wakeDelay then
    scene.wakeDelay=scene.wakeDelay-dt
    if scene.wakeDelay>0 then return end
  else
    local ok,x,y=pcall(cursorXY)
    local moved=false
    if ok and x and y then
      moved=scene.idleX~=nil and (x~=scene.idleX or y~=scene.idleY)
      scene.idleX,scene.idleY=x,y
    end
    if not moved then
      local got,delta=pcall(mouseDelta)
      if not got or not delta then return end
    end
  end
  -- The UI acknowledges by switching to menu. Retry if CEF was asleep.
  scene.wakeDelay=.35
  pcall(showMenuCursor)
  guihooks.trigger("AfterNineWakeMenu",true)
end

function M.setPresentation(mode)
  if phase~="ready" or not scene or carSwap or not ownsLevel() then return false end
  local car = be:getObjectByID(scene.carId)
  if not car then return false end
  if mode=="menu" and (scene.idle or scene.photo) and scene.view=="menu" and not exitRequested then
    pcall(showMenuCursor)
    -- Reassert after CEF has removed its hidden overlay.
    scene.cursorRetry=.12
  elseif mode~="menu" then
    scene.cursorRetry=nil
  end
  scene.idleX,scene.idleY,scene.wakeDelay=nil,nil,nil
  scene.photo = mode=="photo"
  if scene.photo then scene.beatCut,scene.beatAt=nil,nil end
  -- Idle only hides the UI. Keep the path, shot clock and current beat policy.
  scene.idle = mode=="idle"
  if scene.idle then
    local ok,x,y=pcall(cursorXY)
    if ok then scene.idleX,scene.idleY=x,y end
  elseif scene.preview then
    scene.preview=nil
    setShowroomCamera(car,garageSettings.camera,true)
  end
  return true
end

-- The engine Menu action map receives H even when the horn owns the
-- physical key. Do not touch the user's horn or vehicle input bindings.
function M.photoShortcut()
  if phase ~= "ready" or not scene or studioPanelOpen or carSwap or not ownsLevel() or exitRequested then return end
  local route = extensions.ui_router.getCurrent()
  if not route or not route.resolved or route.resolved.name ~= "menu" then return end
  guihooks.trigger("AfterNinePhotoShortcut", "h")
end

function M.previewDirector(points,lens)
  if phase~="ready" or not scene or not studioPanelOpen or carSwap or not ownsLevel() then return false end
  local car=be:getObjectByID(scene.carId)
  local list=extensions.afterNineGaragePack.directorPoints(points)
  if not car or #list==0 then return false end
  local path=extensions.afterNineCameras.buildPath(car,"director",activeLocation.id~="garage",
    {director=list,directorLens=math.max(18,math.min(60,tonumber(lens) or 34))}, activeLocation.id)
  if not path.shots[1].director then return false end
  scene.preview=true
  startShowroomPath(path)
  return true
end

function M.getPresentation()
  if phase~="ready" or not scene then return end
  local s=getGarageSettings()
  local data={idle=s.idle,idleDelay=s.idleDelay,accent=s.accent,logoMode=s.logoMode,showStats=s.showStats,beatSync=s.beatSync, specs={}}
  if selectedCar then
    data.configId=selectedCar[2]
    data.label=selectedCar[3]
    if s.showStats then
      local ok,specs=pcall(extensions.afterNineGaragePack.getSpecs,selectedCar[2],scene.carId)
      if ok and type(specs)=="table" then data.specs=specs
      elseif not ok then log("W", tag, "Car stats: "..tostring(specs)) end
    end
  end
  return data
end

function M.setShowStats(enabled)
  if type(enabled)~="boolean" or phase~="ready" or not scene or carSwap or not ownsLevel() then return false end
  local nextSettings=deepcopy(getGarageSettings())
  nextSettings.showStats=enabled
  local saved=extensions.afterNineGaragePack.save(nextSettings,cars)
  if not saved then return false end
  garageSettings=saved
  local data=M.getPresentation()
  if data then guihooks.trigger("AfterNinePresentationChanged",data) end
  return data
end

function M.saveAccentColor(hex)
  if type(hex)~="string" or not hex:match("^#%x%x%x%x%x%x$") or phase~="ready" or not scene or carSwap or not ownsLevel() then return false end
  local nextSettings=deepcopy(getGarageSettings())
  nextSettings.accent=hex:upper()
  local saved=extensions.afterNineGaragePack.save(nextSettings,cars)
  if not saved then return false end
  garageSettings=saved
  local data=M.getPresentation()
  if data then guihooks.trigger("AfterNinePresentationChanged",data) end
  return data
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
  -- Factory mode never renders the AfterNine template, even on a delayed retry.
  if getGarageSettings().customPlate == false then return true end
  local plateText = displayPlate(getGarageSettings())
  local id = car:getID()
  -- Use the vehicle API first for the persistent license text.
  local ok, result = pcall(core_vehicles.setPlateText, plateText, id, plateDesign)
  local applied = ok and result ~= false
  if not applied then log("W", tag, "Plate update: " .. tostring(result)) end
  -- Apply the custom template to this car even in thumbnail/showroom
  -- levels which suppress normal plate generation.
  local design = jsonReadFile(plateDesign)
  local renderer = extensions.core_skiaTemplate
  if type(design) == "table" and renderer and type(renderer.renderToVehicle) == "function" then
    for _, format in ipairs({"30-15", "52-11"}) do
      local rendered, value = pcall(renderer.renderToVehicle, car, design, format, plateText)
      if rendered and value ~= false then applied = true end
    end
  end
  if not applied then log("W", tag, "Unable to update showroom plate for " .. tostring(id)) end
  return applied
end

local function refreshShowroomPlate(car)
  if getGarageSettings().customPlate == false then plateRetry=nil; return true end
  local ok, applied = pcall(applyShowroomPlate, car)
  if not ok then log("W", tag, tostring(applied)) end
  -- Reapply once after the vehicle's normal plate/material initialization.
  plateRetry = {id=car:getID(), remaining=.45}
  return ok and applied
end

-- Updating a plate is independent of camera or pending showroom changes.
function M.savePlate(text)
  if type(text)~="string" or phase~="ready" or not scene or carSwap or not ownsLevel() then return false end
  local car=be:getObjectByID(scene.carId)
  if not car then return false end
  local nextSettings=deepcopy(getGarageSettings())
  nextSettings.plate=text
  local saved=extensions.afterNineGaragePack.save(nextSettings,cars)
  if not saved then return false end
  garageSettings=saved
  return {saved=true,plate=saved.plate,customPlate=saved.customPlate,live=refreshShowroomPlate(car)}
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
  refreshShowroomPlate(car)
  if activeLocation.hasLighting then
    local lit, lightingError = pcall(pack.applyLighting, preferences.lighting, activeLocation.id)
    if not lit then log("W", tag, tostring(lightingError)) end
  else
    if activeLocation.id == "legacyZoneB" and not isCarInZoneB(car) then
      error("The showroom vehicle is outside Zone B")
    end
    if not activeLocation.outdoor and pack.prepareStudio(activeLocation.id, preferences.zoneBBackground) == false then
      error("Zone B floor objects are unavailable")
    end
  end
  beginCamera(car)
  updateFloor(car)
  contactWait = .2
end

function M.getGarageOptions()
  local pack = extensions.afterNineGaragePack
  local currentId = selectedCar and selectedCar[2]
  local reverbKey = activeLocation and pack.reverbKeys[activeLocation.id]
  local settings = deepcopy(getGarageSettings())
  settings.paints = pack.getPaints(settings, currentId)
  settings.paintByVehicle = nil
  settings.paintVehicleId = currentId
  return {
    catalogue = pack.getVehicleCatalogue(),
    recent = pack.getRecentVehicleCards(),
    factoryPalette = pack.getFactoryPalette(selectedCar),
    defaultColors = pack.defaultColors(selectedCar),
    currentModel = selectedCar and selectedCar[1],
    presentation = M.getPresentation(),
    settings = settings,
    reverbKey = reverbKey,
    tracks = pack.musicFiles(reverbKey and settings[reverbKey] > 0),
    locations = pack.locations,
    cameraGroups = extensions.afterNineCameras.getGroups(),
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

local function replaceDisplayCar(preferences, forceSame)
  local current = getPlayerVehicle(0)
  if not current or current:getID() ~= scene.carId then error("Showroom vehicle unavailable") end
  local choice, options
  if forceSame then
    if not selectedCar then error("Showroom configuration unavailable") end
    local config
    choice, config=extensions.afterNineGaragePack.resolveVehicle(selectedCar[2])
    if not choice then error("Showroom configuration unavailable") end
    choice[3]=selectedCar[3]
    options=vehicleSpawnOptions(preferences,choice,config)
  else
    choice, options=displayOptions(preferences,selectedCar and selectedCar[2])
    if selectedCar and choice[2]==selectedCar[2] then return false end
  end
  options.keepOtherVehRotation = true
  options.safeSpawn = true
  carSwap = {id = current:getID(), choice = choice, remaining = 10, spawning = true, seen = {}}
  local ok, vehicle = pcall(core_vehicles.replaceVehicle, choice[1], options, current)
  if not ok or not vehicle then
    carSwap = nil
    error(ok and "Could not replace the showroom vehicle" or tostring(vehicle))
  end
  carSwap.id = vehicle:getID()
  carSwap.spawning = false
  if carSwap.seen[carSwap.id] then carSwap.spawned, carSwap.settleTime = true, .18 end
  carSwap.seen = nil
  return true
end

-- Switching to the factory design reloads exactly the same configuration
-- so the game recreates its own plate/material instead of retaining the
-- previous Skia texture. The custom text stays saved for switching back.
function M.setCustomPlate(enabled)
  if type(enabled)~="boolean" or phase~="ready" or not scene or carSwap or not ownsLevel() then return false end
  local car=be:getObjectByID(scene.carId)
  if not car then return false end
  local previous=getGarageSettings()
  if (previous.customPlate~=false)==enabled then
    return {saved=true,customPlate=enabled,plate=previous.plate,live=true}
  end
  local nextSettings=deepcopy(previous)
  nextSettings.customPlate=enabled
  local pack=extensions.afterNineGaragePack
  local saved=pack.save(nextSettings,cars)
  if not saved then return false end
  garageSettings=saved
  plateRetry=nil
  if enabled then
    return {saved=true,customPlate=true,plate=saved.plate,live=refreshShowroomPlate(car)}
  end
  local ok, switching=pcall(replaceDisplayCar,saved,true)
  if not ok or not switching then
    log("W",tag,"Factory plate reload: "..tostring(switching))
    -- Factory mode remains saved, so a normal restart will use it.
    return {saved=true,customPlate=false,plate=saved.plate,live=false}
  end
  return {saved=true,customPlate=false,plate=saved.plate,live=true,switching=true}
end

-- Only touch the active car. Leave pending camera, location and lineup
-- changes in the Studio draft. Coalesce disk writes during slider drags.
function M.updatePaint(configId, paints)
  if phase ~= "ready" or carSwap or not scene or not ownsLevel() or not selectedCar
    or configId ~= selectedCar[2] or type(paints) ~= "table" then return false end
  local car = be:getObjectByID(scene.carId)
  if not car then return false end
  local pack = extensions.afterNineGaragePack
  local settings = getGarageSettings()
  local slots = pack.normalizePaints(paints)
  local ok, err = pcall(pack.applyPaints, car, slots, pack.getPaints(settings, configId), selectedCar)
  if not ok then log("W", tag, tostring(err)) return false end
  settings.paintByVehicle[configId] = slots
  paintSaveDelay = .32
  return true
end

function M.saveMusicOptions(value, selectTrack)
  if phase ~= "ready" or not activeLocation or not ownsLevel() or type(value) ~= "table" then return false end
  local settings = deepcopy(getGarageSettings())
  settings.track, settings.volume = value.track, value.volume
  settings.spatialMusic, settings.ambience = value.spatialMusic, value.ambience
  local key = extensions.afterNineGaragePack.reverbKeys[activeLocation.id]
  if key and value.reverbLevel ~= nil then settings[key] = value.reverbLevel end
  local saved = extensions.afterNineGaragePack.save(settings, cars)
  if not saved then return false end
  garageSettings = saved
  local ok, err = pcall(function()
    extensions.afterNineMusic.configure(saved, activeLocation.id, selectTrack == true)
    extensions.afterNineMusic.setGarageAmbience(saved.ambience)
  end)
  if not ok then log("W", tag, tostring(err)) end
  return ok
end

local profileFile = "/settings/afterNineStudioPresets.json"
local function profiles()
  if not FS:fileExists(profileFile) then return {} end
  local ok, data = pcall(jsonReadFile, profileFile)
  if ok and type(data) == "table" then return data end
  log("W", tag, "Unable to read Studio presets; existing file preserved")
  return nil
end

function M.listProfiles()
  local names = {}
  local collection = profiles()
  if not collection then return nil end
  for k, v in pairs(collection) do
    if type(k) == "string" and type(v) == "table" then names[#names+1] = k end
  end
  table.sort(names)
  return names
end

function M.storeProfile(name, action)
  if type(name) ~= "string" or #name > 96 or name:find("%c") or not name:find("%S") or not selectedCar
    or phase ~= "ready" or carSwap or not scene or not ownsLevel() then return false end
  name = name:match("^%s*(.-)%s*$")
  if action ~= "save" and action ~= "replace" and action ~= "delete" then return false end
  local collection = profiles()
  if not collection then return false end
  if action == "delete" then
    if not collection[name] then return false end
    collection[name] = nil
  else
    if collection[name] and action ~= "replace" then return false end
    flushPaint()
    local s = deepcopy(getGarageSettings())
    local id = selectedCar[2]
    s.carMode, s.fixedCar, s.pool = "fixed", id, {}
    s.paintByVehicle = {[id]=extensions.afterNineGaragePack.getPaints(s,id)}
    -- The current track is preferred; old music extensions still work.
    local music = extensions.afterNineMusic
    if music and type(music.currentTrack) == "function" then
      local ok, track = pcall(music.currentTrack)
      if ok and type(track) == "string" then s.track = track end
    end
    collection[name] = s
  end
  local ok, result = pcall(jsonWriteFile, profileFile, collection, true)
  if not ok or result == false then return false end
  -- Some engine builds return no value from jsonWriteFile. Verify the
  -- write rather than mistaking nil for failure.
  local saved = profiles()
  if not saved then return false end
  if action == "delete" then return saved[name] == nil end
  return type(saved[name]) == "table" and saved[name].fixedCar == collection[name].fixedCar
end

function M.loadProfile(name)
  if type(name) ~= "string" or phase ~= "ready" or carSwap or not scene or not ownsLevel() then return false end
  local collection = profiles()
  local s = collection and collection[name]
  local pack = extensions.afterNineGaragePack
  if type(s) ~= "table" or not s.fixedCar or not pack.resolveVehicle(s.fixedCar) then return false end
  flushPaint()
  s = deepcopy(s)
  s.carMode = "fixed"
  s.pool = {}
  s.paintVehicleId = s.fixedCar
  s.paints = pack.getPaints(s,s.fixedCar)
  return M.saveGarageOptions(s,false,false,true)
end

function M.saveGarageOptions(value, carOnly, redraw, fromProfile)
  if phase ~= "ready" or not scene or carSwap or not ownsLevel() or type(value) ~= "table" then return false end
  local previous = getGarageSettings()
  if carOnly then
    value = {
      director=previous.director, directorLens=previous.directorLens, depth=previous.depth,
      beatSync=previous.beatSync, idle=previous.idle, idleDelay=previous.idleDelay,
      plate=previous.plate, customPlate=previous.customPlate, showStats=previous.showStats, accent=previous.accent,
      carMode = value.carMode, fixedCar = value.fixedCar, pool = value.pool,
      location = previous.location,
      lighting = previous.lighting, camera = previous.camera, volume = previous.volume, track = previous.track,
      logoMode = previous.logoMode, editSpeed = previous.editSpeed,
      reverbLevel = previous.reverbLevel, officinaReverbLevel = previous.officinaReverbLevel,
      spatialMusic = previous.spatialMusic,
      ambience = previous.ambience,
      playlist = previous.playlist, usePlaylist = previous.usePlaylist,
      zoneBBackground = previous.zoneBBackground,
    }
  end
  if value.customPlate==nil and not fromProfile then value.customPlate=previous.customPlate end
  local pack = extensions.afterNineGaragePack
  local paintId = selectedCar and selectedCar[2]
  value.paintByVehicle = deepcopy(previous.paintByVehicle)
  if fromProfile and value.fixedCar then
    value.paintByVehicle[value.fixedCar]=value.paints
  elseif not carOnly and paintId and value.paintVehicleId == paintId and type(value.paints) == "table" then
    value.paintByVehicle[paintId] = value.paints
  end
  if not carOnly and value.camera=="director" and (not fromProfile or (value.fixedCar==paintId and value.location==activeLocation.id)) then
    local points=pack.directorPoints(value.director)
    local car=be:getObjectByID(scene.carId)
    if #points<2 or not car then return {saved=false,unsafe=true} end
    local test=extensions.afterNineCameras.buildPath(car,"director",activeLocation.id~="garage",
      {director=points,directorLens=math.max(18,math.min(60,tonumber(value.directorLens) or 34))}, activeLocation.id)
    if not test.shots[1].director then return {saved=false,unsafe=true} end
  end
  local nextSettings = pack.save(value, cars)
  if not nextSettings then return false end
  garageSettings = nextSettings
  local ok, err = pcall(function()
    extensions.afterNineMusic.configure(nextSettings, activeLocation.id, fromProfile == true)
    extensions.afterNineMusic.setGarageAmbience(nextSettings.ambience)
    if activeLocation.hasLighting and previous.lighting ~= nextSettings.lighting then
      extensions.afterNineGaragePack.applyLighting(nextSettings.lighting, activeLocation.id)
    end
    if activeLocation.id=="legacyZoneB" and previous.zoneBBackground~=nextSettings.zoneBBackground then
      pack.applyZoneBBackground(nextSettings.zoneBBackground)
    end
    if redraw or lineupChanged(previous, nextSettings) or (fromProfile and nextSettings.fixedCar~=paintId) then replaceDisplayCar(nextSettings) end
    if not carSwap and previous.customPlate~=false and nextSettings.customPlate==false then
      plateRetry=nil
      replaceDisplayCar(nextSettings,true)
    end
    if not carSwap and (not carOnly or scene.mode ~= nextSettings.camera) then
      local car = be:getObjectByID(scene.carId)
      if car then
        if not carOnly then
          pack.applyPaints(car, pack.getPaints(nextSettings, paintId), pack.getPaints(previous, paintId), selectedCar)
        end
        if previous.plate~=nextSettings.plate or previous.customPlate~=nextSettings.customPlate or fromProfile then
          if not refreshShowroomPlate(car) then error("License plate update failed") end
        end
        if scene.preview or nextSettings.camera=="director" or scene.mode ~= nextSettings.camera or previous.editSpeed ~= nextSettings.editSpeed then
          scene.preview=nil
          setShowroomCamera(car, nextSettings.camera, true)
        end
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
  -- The player may have selected a different default spawn in Freeroam.
  -- Move just this parked car, leaving that personal preference untouched.
  if activeLocation.id == "pitLane" then
    local marker = scenetree.findObject("spawn_pitlane")
    if not marker then return fail("Hirochi pit lane spawn unavailable") end
    local pos = marker:getPosition()
    if not pitLaneSettle and (car:getPosition() - pos):length() > 10 then
      local ok, err = pcall(spawn.safeTeleport, car, pos, quat(marker:getRotation()))
      if not ok then return fail(tostring(err)) end
      parkDisplayCar(car)
      pitLaneSettle = .55
    end
    if pitLaneSettle then
      pitLaneSettle = pitLaneSettle - math.min(.08, dtReal)
      if pitLaneSettle > 0 then sceneLoaded = true return end
      pitLaneSettle = nil
      if (car:getPosition() - pos):length() > 10 then return fail("Could not reach the pit lane") end
    end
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
  if not carSwap then return end
  if carSwap.spawning then
    carSwap.seen[vehicleId] = true
  elseif vehicleId == carSwap.id then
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
        selectedCar[2], pack.getPaints(getGarageSettings(), selectedCar[2]), pack.defaultColors(selectedCar))
      return
    end
    selectedCar = previous
    log("W", tag, tostring(err))
  end
  guihooks.trigger("AfterNineGarageCarChanged", false)
end

local menuReframes = {
  {"menu", defaultFraming},
  {"options", {.026, .022}},
  {"menu.freeroamLevels", {.014, .012}},
  {"career.profiles", {-.018, -.01}},
  {"menu.mods", {.021, -.008}},
  {"menu.others", {.010, .015}}
}

local function reframeForMenu(name)
  if scene and name~="menu" then
    if scene.idle or scene.preview or scene.photo then M.setPresentation("menu") end
    resetFocus()
  end
  if not scene or not name or core_camera.getActiveGlobalCameraName() ~= scene.driver then return end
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
  if plateRetry then
    plateRetry.remaining = plateRetry.remaining - dtReal
    if plateRetry.remaining <= 0 then
      local retry = plateRetry
      plateRetry = nil
      if phase == "ready" and scene and not carSwap and scene.carId == retry.id and ownsLevel() then
        local car = be:getObjectByID(retry.id)
        if car then
          local ok, err = pcall(applyShowroomPlate, car)
          if not ok then log("W", tag, tostring(err)) end
        end
      end
    end
  end
  if paintSaveDelay then
    paintSaveDelay = paintSaveDelay - dtReal
    if paintSaveDelay <= 0 then flushPaint() end
  end
  if not scene and ownedShowroomCamera then detachShowroomCamera() end
  restoreEnabledGameplayCamera()
  if phase == "ready" then updateCarSwap(dtReal) end
  if phase == "ready" and scene then
    if scene.idle or scene.cursorRetry then updateMenuPointer(dtReal) end
    if activeLocation and (activeLocation.id == "officina" or activeLocation.id == "tiber") and not contactWarned then
      contactWait = contactWait - dtReal
      if contactWait <= 0 then
        updateFloor(be:getObjectByID(scene.carId))
        contactWait = .4
      end
    end
    updateShowroomCamera(dtReal)
    if speakerPosition then extensions.afterNineMusic.updateSpeaker(speakerPosition, dtReal) end
  end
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
    refreshShowroomPlate(car)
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
  plateRetry = nil
  pitLaneSettle = nil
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
  setStudioTyping(false)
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
