local M = {}
M.dependencies = {"core_vehicle_colors"}
local settingsPath = "/settings/afterNineGaragePack.json"
local musicFolder = "/settings/afterNineGaragePack/music/"
local supportedAudio = {ogg = true, wav = true, mp3 = true}
local materialDefaults = {chrominess = 50, metallic = 20, roughness = 50, clearcoat = 80, clearcoatRoughness = 0}
local excludedVehicleTypes = {
  prop = true, props = true, trailer = true, trailers = true,
  traffic = true, ["traffic vehicle"] = true, debug = true, ["debug vehicle"] = true,
}
local excludedShowroomModels = {
  percheron = true,
  md_series = true,
  us_semi = true,
  dumptruck = true,
  wl40 = true,
  racetruck = true,
  citybus = true,
}

local function vehicleType(entry)
  return entry and type(entry.Type) == "string" and entry.Type:lower():match("^%s*(.-)%s*$") or ""
end

local function isShowroomVehicle(model, config)
  if not model or model.missingJbeamFiles or excludedShowroomModels[model.key] then return false end
  local modelType, configType = vehicleType(model), vehicleType(config)
  return not excludedVehicleTypes[modelType] and not excludedVehicleTypes[configType]
end
local function byLabel(a, b)
  if a.label == b.label then return a.id < b.id end
  return a.label < b.label
end

local vehiclesRoot = "/vehicles/"

local function splitVehicleId(id)
  if type(id) ~= "string" or id:find("[\\%c]") then return end
  local model, relative = id:match("^([%w_%- |]+)/(.+)$")
  if not model or model == "common" or relative:sub(1, 1) == "/" or relative:find("//", 1, true) then return end
  for segment in relative:gmatch("[^/]+") do
    if segment == "." or segment == ".." then return end
  end
  if relative == "@default" then return model end
  if relative:sub(-3):lower() == ".pc" then return model, vehiclesRoot .. id, relative:sub(1, -4) end
end

local function configPath(modelKey, config)
  local prefix = vehiclesRoot .. modelKey .. "/"
  local path = config.pcFilename or (config.key and prefix .. config.key .. ".pc")
  if not path or path:sub(1, #prefix) ~= prefix then return end
  local model, filename = splitVehicleId(path:sub(#vehiclesRoot + 1))
  if model == modelKey then return filename end
end

local function hasModelOnlyDefault(modelKey, entry)
  local model = entry.model
  if not isShowroomVehicle(model) then return false end
  for _, config in pairs(entry.configs or {}) do
    local path = configPath(modelKey, config)
    if path and FS:fileExists(path) then return false end
  end
  return true
end

local function vehicleIdentity(model, config)
  local brand = config and config.Brand or model.Brand or "Other"
  -- The game can keep distinct cars in one model folder. Its sub-cluster
  -- names identify those cars; sub-groups describe trims within a car.
  local sub = config and (config.SubModel or config.vehicleSelectorSubCluster)
    or model.SubModel or model.vehicleSelectorSubCluster or ""
  if type(sub) == "string" and sub:match("^vehiclesData%.") then sub = core_locales.translate(sub, sub) end
  return brand, sub
end

function M.getVehicleCatalogue()
  local catalogue = {}
  for modelKey in pairs(core_vehicles.getModelsData()) do
    local seen = {}
    -- A malformed vehicle's metadata must not prevent the rest of the catalog from loading.
    local ok, entry = pcall(core_vehicles.getModel, modelKey)
    if not ok then
      log("W", "afterNineGaragePack", "Could not read vehicle metadata for " .. modelKey .. ": " .. tostring(entry))
      goto nextModel
    end
    if not entry.model then goto nextModel end
    local model = entry.model
    for _, config in pairs(entry.configs or {}) do
      if not isShowroomVehicle(model, config) then goto skipConfig end
      local brand, sub = vehicleIdentity(model, config)
      local id = modelKey .. "|" .. brand .. "|" .. sub
      if not seen[id] then
        local label = sub ~= "" and sub or model.Name or modelKey
        seen[id] = {id = id, model = modelKey, brand = brand, sub = sub, label = label, preview = config.preview or model.preview}
        catalogue[#catalogue + 1] = seen[id]
      elseif config.is_default_config then
        seen[id].preview = config.preview or model.preview
      end
      ::skipConfig::
    end
    if not next(seen) and hasModelOnlyDefault(modelKey, entry) then
      local brand, sub = vehicleIdentity(model)
      catalogue[#catalogue + 1] = {
        id = modelKey .. "|" .. brand .. "|" .. sub, model = modelKey,
        brand = brand, sub = sub, label = sub ~= "" and sub or model.Name or modelKey, preview = model.preview,
      }
    end
    ::nextModel::
  end
  table.sort(catalogue, byLabel)
  return catalogue
end

function M.getRecentVehicleCards()
  local cards, selector = {}, extensions.ui_vehicleSelector_general
  if not selector then return cards end
  for _, recent in ipairs(selector.getRecentVehicles()) do
    if type(recent.model) ~= "string" or type(recent.config) ~= "string" then goto nextRecent end
    local id = recent.model .. "/" .. recent.config .. ".pc"
    local model, filename = splitVehicleId(id)
    if model and filename and FS:fileExists(filename) and core_vehicles.getModelsData()[model] then
      local ok, entry = pcall(core_vehicles.getModel, model)
      if not ok then goto nextRecent end
      local config = core_vehicles.getConfig(model, recent.config)
      local row = entry.model
      if isShowroomVehicle(row, config) then
        cards[#cards + 1] = {
          id = id, label = config and config.Name or row.Name or model,
          preview = config and config.preview or row.preview, custom = not config or config.Source == "Custom",
        }
      end
      if #cards >= 8 then break end
    end
    ::nextRecent::
  end
  return cards
end

function M.getVehicleConfigs(modelKey, sub, brand)
  if type(modelKey) ~= "string" or not core_vehicles.getModelsData()[modelKey] then return {} end
  local ok, entry = pcall(core_vehicles.getModel, modelKey)
  if not ok or not isShowroomVehicle(entry.model) then return {} end
  local model, byPath, configs = entry.model, {}, {}
  local defaultConfig, firstConfig
  local prefix = vehiclesRoot .. modelKey .. "/"
  for key, config in pairs(entry.configs or {}) do
    local path = configPath(modelKey, config)
    if path then byPath[path] = config end
    if isShowroomVehicle(model, config) then
      if config.is_default_config or config.key == model.default_pc then defaultConfig = config end
      if not firstConfig or tostring(key) < firstConfig.key then firstConfig = {key = tostring(key), config = config} end
    end
  end
  local files = {}
  for _, filename in ipairs(FS:findFiles(prefix, "*.pc", -1, true, false) or {}) do files[filename] = true end
  for filename in pairs(byPath) do
    if FS:fileExists(filename) then files[filename] = true end
  end
  for filename in pairs(files) do
    local config = byPath[filename]
    -- Unindexed user presets have no identity metadata of their own.
    -- List them with the default car so they remain visible once.
    local configBrand, variant = vehicleIdentity(model, config or defaultConfig or firstConfig and firstConfig.config)
    if isShowroomVehicle(model, config) and (not sub or variant == sub) and (not brand or configBrand == brand) then
      local id = filename:sub(#vehiclesRoot + 1)
      local owner, _, relative = splitVehicleId(id)
      if owner == modelKey and relative then
        local preview = config and config.preview
        if not preview then
          for _, extension in ipairs({".png", ".jpg"}) do
            local path = prefix .. relative .. extension
            if FS:fileExists(path) then preview = path; break end
          end
        end
        configs[#configs + 1] = {
          id = id, label = config and config.Configuration or relative,
          preview = preview or model.preview,
          custom = not config or config.Source == "Custom",
        }
      end
    end
  end
  if #configs == 0 and hasModelOnlyDefault(modelKey, entry) then
    configs[1] = {id = modelKey .. "/@default", label = model.Name or modelKey, preview = model.preview}
  end
  table.sort(configs, byLabel)
  return configs
end

local function showroomEntry(id)
  local modelKey, filename, configKey = splitVehicleId(id)
  if not modelKey or not core_vehicles.getModelsData()[modelKey] then return end
  local ok, entry = pcall(core_vehicles.getModel, modelKey)
  if not ok then return end
  local model = entry.model
  if not filename and not hasModelOnlyDefault(modelKey, entry) then return end
  local name = filename and filename:sub(1, -4):match("([^/]+)$")
  local info = configKey and core_vehicles.getConfig(modelKey, configKey)
  if isShowroomVehicle(model, info) then return modelKey, filename, model, info, name end
end

local function normalizeVehicleId(value, cars)
  local model, path = showroomEntry(value)
  if model and (not path or FS:fileExists(path)) then return value end
  for _, car in ipairs(cars) do
    if car[2] == value then return car[1] .. "/" .. car[2] .. ".pc" end
  end
end

function M.resolveVehicle(id)
  local model, filename, data, info, name = showroomEntry(id)
  if not model then return end
  if not filename then return {model, id, data.Name or model} end
  local config = jsonReadFile(filename)
  if type(config) ~= "table" then return end
  return {model, id, info and info.Name or tostring(data.Name or model) .. " · " .. name, filename}, config
end

local function lookupPaint(value, namedPaints)
  local paint = type(value) == "string" and namedPaints[value] or value
  local color = type(paint) == "table" and paint.baseColor
  if type(color) == "table" and type(color[1]) == "number" and type(color[2]) == "number" and type(color[3]) == "number" then
    return paint
  end
end

local function readPaintMetadata(modelKey, filename)
  if not filename then return nil, nil end
  local directory, basename = filename:match("^(.*[/])([^/]+)%.[Pp][Cc]$")
  if not basename then return nil, nil end
  local sidecarPath = directory .. "info_" .. basename .. ".json"
  local raw = FS:fileExists(sidecarPath) and jsonReadFile(sidecarPath) or nil
  local _, _, configKey = splitVehicleId(filename:sub(#vehiclesRoot + 1))
  return configKey and core_vehicles.getConfig(modelKey, configKey), raw
end

local function resolveConfigPaints(modelKey, filename, config)
  local model = core_vehicles.getModel(modelKey).model or {}
  local info, sidecar = readPaintMetadata(modelKey, filename)
  config = config or {}
  local linked
  if config.format == 4 and type(config.vehicles) == "table" then
    config = type(config.vehicles[1]) == "table" and config.vehicles[1] or {}
    local link = config.linkedPCFile
    if type(link) == "string" then
      local relative = link:match("^/?vehicles/(.+)$")
      local linkedModel, linkedPath = splitVehicleId(relative)
      if linkedModel and linkedPath and FS:fileExists(linkedPath) then
        linked = jsonReadFile(linkedPath)
        if type(linked) ~= "table" then linked = nil end
        local linkedInfo, linkedSidecar = readPaintMetadata(linkedModel, linkedPath)
        info, sidecar = info or linkedInfo, sidecar or linkedSidecar
        model = core_vehicles.getModel(linkedModel).model or model
      end
    end
  end
  local namedPaints = model.paints or {}
  local setup = sidecar and sidecar.defaultMultiPaintSetup or info and info.defaultMultiPaintSetup
  local slots = config.paints or linked and linked.paints
  local oldColors = config.colors or linked and linked.colors
  local paints = {}
  for i = 1, 3 do
    local key = "paint" .. i
    local defaultName = "defaultPaintName" .. i
    local paint = lookupPaint(type(slots) == "table" and slots[i], namedPaints)
    if not paint and type(oldColors) == "table" then
      local rgba = oldColors[i]
      if type(rgba) == "table" and rgba[1] and rgba[2] and rgba[3] then
        paint = createVehiclePaint({x = rgba[1], y = rgba[2], z = rgba[3], w = rgba[4] or 1})
      end
    end
    paints[i] = paint
      or lookupPaint(type(setup) == "table" and setup[key], namedPaints)
      or lookupPaint(info and info[defaultName], namedPaints)
      or lookupPaint(sidecar and sidecar[defaultName], namedPaints)
      or lookupPaint(model[defaultName], namedPaints)
  end
  return paints
end

function M.applySpawnPaints(selection, config, options)
  selection.spawnPaints = resolveConfigPaints(selection[1], selection[4], config)
  for i, key in ipairs({"paint", "paint2", "paint3"}) do
    local paint = selection.spawnPaints[i]
    if paint then options[key] = deepcopy(paint) end
  end
end

local function factoryPaints(selection)
  local model = core_vehicles.getModel(selection[1]).model
  local _, _, configKey = splitVehicleId(selection[2])
  local config = configKey and core_vehicles.getConfig(selection[1], configKey)
  local paints = {}
  for key, paint in pairs(model and model.paints or {}) do paints[key] = paint end
  for key, paint in pairs(config and config.paints or {}) do paints[key] = paint end
  return paints
end

function M.getFactoryPalette(selection)
  local palette = {}
  if not selection then return palette end
  for key, paint in pairs(factoryPaints(selection)) do
    local color = type(paint) == "table" and paint.baseColor
    local r, g, b
    if type(color) == "table" then r, g, b = tonumber(color[1]), tonumber(color[2]), tonumber(color[3]) end
    if type(key) == "string" and r and g and b then
      r = math.floor(clamp(r, 0, 1) * 255 + 0.5)
      g = math.floor(clamp(g, 0, 1) * 255 + 0.5)
      b = math.floor(clamp(b, 0, 1) * 255 + 0.5)
      palette[#palette + 1] = {
        id = key, label = key, hex = string.format("#%02X%02X%02X", r, g, b),
        chrominess = math.floor(clamp((tonumber(color[4]) or 1) * 50, 0, 100) + 0.5),
        metallic = math.floor((tonumber(paint.metallic) or 0.2) * 100 + 0.5),
        roughness = math.floor((tonumber(paint.roughness) or 0.5) * 100 + 0.5),
        clearcoat = math.floor((tonumber(paint.clearcoat) or 0.8) * 100 + 0.5),
        clearcoatRoughness = math.floor((tonumber(paint.clearcoatRoughness) or 0) * 100 + 0.5),
      }
    end
  end
  table.sort(palette, byLabel)
  return palette
end
M.locations = {
  {id = "garage", level = "garage_v2", label = "AfterNine Garage"},
  {id = "photoStudio", level = "showroom_v2_lighting_simple", label = "Photo Studio"},
  {id = "legacyZoneB", level = "showroom_v2", label = "Legacy Showroom"},
}

local zoneBBackgrounds = {
  {object = "backdrop_rubber", label = "Rubber tiles"},
  {object = "backdrop_large", label = "Large tiles"},
  {object = "backdrop_wet", label = "Wet floor"},
}

local function setStudioMeshVisible(mesh, visible)
  mesh:setHidden(not visible)
  mesh:setField("isRenderEnabled", 0, visible and "1" or "0")
  if mesh.updateInstanceRenderData then mesh:updateInstanceRenderData() end
end

local function prepareZoneB()
  -- The overhead panel is a separate emissive mesh. Keep its light sources,
  -- but hide the panel and the distant backdrop meshes from the other zones.
  for _, name in ipairs({"simple_lightplane", "backdrop_white", "backdrop_dark",
    "backdrop_plate_1", "backdrop_plate_2", "backdrop_plate_3",
    "backdrop_plate_4", "backdrop_plate_5", "backdrop_plate_6"}) do
    local mesh = scenetree.findObject(name)
    if mesh then setStudioMeshVisible(mesh, false) end
  end
  for i = 1, 6 do
    local light = scenetree.findObject("lightplane_light_" .. i)
    if light then
      light:setField("intensity", 0, "565486.69")
      light:setField("brightness", 0, "9")
    end
  end
  local sun = scenetree.findObject("BasicSun")
  if sun then sun:setField("ambient", 0, "0.23 0.23 0.23 1") end
  -- Fade the floor into the dark surround before its curved outer rim.
  local level = scenetree.findObject("theLevelInfo")
  if level then
    level.fogDensity = 0.055
    level.FogAtmosphereHeight = 1000
    level:setField("fogColor", 0, "0 0 0 1")
    level:postApply()
  end
end

function M.getZoneBBackgroundLabels()
  local labels = {}
  for i, background in ipairs(zoneBBackgrounds) do labels[i] = background.label end
  return labels
end

function M.applyZoneBBackground(index)
  if not zoneBBackgrounds[index] then return false end
  local objects = {}
  for i, background in ipairs(zoneBBackgrounds) do
    local object = scenetree.findObject(background.object)
    if not object then return false end
    objects[i] = object
  end
  for i, object in ipairs(objects) do
    setStudioMeshVisible(object, i == index)
  end
  return true
end

function M.getLocation(id)
  if id == "legacyStudio" then id = "legacyZoneB" end
  for _, location in ipairs(M.locations) do
    if location.id == id then return location end
  end
  return M.locations[1]
end

local studioFlowgraphs

function M.restoreStudioTools()
  local saved = studioFlowgraphs
  if saved and saved.level.flowgraphs == saved.filtered then
    saved.level.flowgraphs = saved.original
  end
  studioFlowgraphs = nil
end

function M.suppressStudioTools(location)
  local filename = location.level == "showroom_v2" and "controls.flow.json" or "thumbnails.flow.json"
  local level = core_levels.getLevelByName(location.level)
  if not level or type(level.flowgraphs) ~= "table" then return end
  local filtered = {}
  for _, graph in ipairs(level.flowgraphs) do
    if graph:lower():match("([^/\\]+)$") ~= filename then
      filtered[#filtered + 1] = graph
    end
  end
  if #filtered == #level.flowgraphs then return end
  studioFlowgraphs = {level = level, original = level.flowgraphs, filtered = filtered}
  level.flowgraphs = filtered
end

function M.prepareStudio(location, zoneBBackground)
  if location == "legacyZoneB" then
    prepareZoneB()
    return M.applyZoneBBackground(zoneBBackground)
  end
  local backdrop = scenetree.findObject("thumbnailBackdrop")
  if backdrop then
    backdrop:setHidden(false)
    backdrop:setField("isRenderEnabled", 0, "1")
  end
  for _, name in ipairs({"camerapl", "fillpl", "backpl", "toppl"}) do
    local card = scenetree.findObject(name)
    if card and card:getClassName() == "TSStatic" then
      card:setHidden(true)
      card:setField("isRenderEnabled", 0, "0")
      card:setField("collisionType", 0, "None")
    end
  end
end

local lightingNames = {}
for i = 1, 11 do lightingNames[i] = "SpotLight_" .. i end
for i = 8, 19 do lightingNames[#lightingNames + 1] = "PointLight_" .. i end

local lighting = {
  workshop = {
    SpotLight = {"1 0.63 0.33 1", 0.70},
    PointLight = {"0.32 0.38 0.60 1", 0.82},
  },
  studio = {
    SpotLight = {"0.91 0.96 1 1", 1.16},
    PointLight = {"0.57 0.73 0.92 1", 1.05},
  },
}
local originalLighting = {}

function M.musicFiles()
  if not FS:directoryExists(musicFolder .. "reverb/") then FS:directoryCreate(musicFolder .. "reverb/", true) end
  local names = {}
  for _, path in ipairs(FS:findFiles(musicFolder, "*", 0, true, false) or {}) do
    local name = path:match("([^/\\]+)$")
    local ext = name and name:match("%.([%w]+)$")
    if ext and supportedAudio[ext:lower()] then names[#names + 1] = name end
  end
  table.sort(names)
  return names
end

function M.musicPath(name, reverb)
  if type(name) ~= "string" or name:find("[/\\%c]") then return nil end
  local ext = name:match("%.([%w]+)$")
  local path = musicFolder .. (reverb and "reverb/" or "") .. name
  if ext and supportedAudio[ext:lower()] and FS:fileExists(path) then return path end
end

local function normalizePaint(value)
  value = type(value) == "table" and value or {}
  local hex = value.hex
  local slot = {
    hex = type(hex) == "string" and hex:match("^#%x%x%x%x%x%x$") and hex:upper() or "",
    customMaterial = value.customMaterial == true,
    factory = type(value.factory) == "string" and value.factory or "",
    factoryModel = type(value.factoryModel) == "string" and value.factoryModel or "",
  }
  for field, default in pairs(materialDefaults) do
    local amount = tonumber(value[field])
    if not amount or amount ~= amount then amount = default end
    slot[field] = math.floor(clamp(amount, 0, 100) + 0.5)
  end
  return slot
end

local function normalizePaints(value)
  value = type(value) == "table" and value or {}
  return {normalizePaint(value[1]), normalizePaint(value[2]), normalizePaint(value[3])}
end

function M.getPaints(settings, id)
  return settings.paintByVehicle[id] or normalizePaints()
end

local function hasCustomPaint(slot)
  return slot and (slot.hex ~= "" or slot.factory ~= "" or slot.customMaterial)
end

function M.applyPaints(car, slots, previous, selection)
  local id = car:getID()
  local data = core_vehicle_manager.getVehicleData(id)
  local originals = data and data.config and data.config.paints
  if not originals then return end
  local palette
  for i, slot in ipairs(slots) do
    local authored = selection and selection.spawnPaints and selection.spawnPaints[i]
    local original = authored or originals[i]
    if original and ((authored and not previous) or hasCustomPaint(slot) or hasCustomPaint(previous and previous[i])) then
      local factory
      if selection and slot.factory ~= "" and slot.factoryModel == selection[1] then
        palette = palette or factoryPaints(selection)
        factory = palette[slot.factory]
      end
      local paint = deepcopy(factory or original)
      local hex = slot.hex
      if hex ~= "" then
        paint.baseColor[1] = tonumber(hex:sub(2, 3), 16) / 255
        paint.baseColor[2] = tonumber(hex:sub(4, 5), 16) / 255
        paint.baseColor[3] = tonumber(hex:sub(6, 7), 16) / 255
      end
      if slot.customMaterial then
        paint.baseColor[4] = slot.chrominess / 50
        paint.metallic = slot.metallic / 100
        paint.roughness = slot.roughness / 100
        paint.clearcoat = slot.clearcoat / 100
        paint.clearcoatRoughness = slot.clearcoatRoughness / 100
      end
      core_vehicle_manager.liveUpdateVehicleColors(id, car, i, paint)
    end
  end
end

local function normalize(settings, cars)
  settings = type(settings) == "table" and settings or {}
  local pool = {}
  local wanted = {}
  for _, value in ipairs(type(settings.pool) == "table" and settings.pool or {}) do
    local id = normalizeVehicleId(value, cars)
    if id and not wanted[id] then
      wanted[id] = true
      pool[#pool + 1] = id
    end
  end
  local volume = tonumber(settings.volume) or 62
  local paintByVehicle = {}
  for id, slots in pairs(type(settings.paintByVehicle) == "table" and settings.paintByVehicle or {}) do
    if splitVehicleId(id) then paintByVehicle[id] = normalizePaints(slots) end
  end
  return {
    carMode = settings.carMode == "fixed" and "fixed" or "random",
    fixedCar = normalizeVehicleId(settings.fixedCar, cars) or normalizeVehicleId(cars[1][2], cars),
    pool = pool,
    location = M.getLocation(settings.location).id,
    paintByVehicle = paintByVehicle,
    lighting = (settings.lighting == "workshop" or settings.lighting == "studio") and settings.lighting or "original",
    camera = (settings.camera == "details" or settings.camera == "fixed" or settings.camera == "reveal") and settings.camera or "orbit",
    zoneBBackground = zoneBBackgrounds[settings.zoneBBackground] and settings.zoneBBackground or 1,
    volume = math.floor(math.max(0, math.min(100, volume)) + 0.5),
    ambience = settings.ambience ~= false,
    track = settings.track == "@off" and "@off" or (M.musicPath(settings.track) and settings.track or ""),
  }
end

function M.load(cars)
  return normalize(FS:fileExists(settingsPath) and jsonReadFile(settingsPath) or nil, cars)
end

function M.save(settings, cars)
  local normalized = normalize(settings, cars)
  if jsonWriteFile(settingsPath, normalized, true) then return normalized end
end

function M.restoreLighting()
  for id, original in pairs(originalLighting) do
    local light = scenetree.findObjectById(id)
    if light then
      light:setField("color", 0, original.color)
      light:setField("brightness", 0, original.brightness)
    end
  end
  originalLighting = {}
end

function M.applyLighting(preset)
  M.restoreLighting()
  local palette = lighting[preset]
  if not palette then return end
  for _, name in ipairs(lightingNames) do
    local light = scenetree.findObject(name)
    local style = light and palette[light:getClassName()]
    if style then
      local brightness = light:getField("brightness", 0)
      originalLighting[light:getId()] = {color = light:getField("color", 0), brightness = brightness}
      light:setField("color", 0, style[1])
      light:setField("brightness", 0, tostring((tonumber(brightness) or 1) * style[2]))
    end
  end
end

function M.onExtensionUnloaded()
  M.restoreLighting()
  M.restoreStudioTools()
end
return M
