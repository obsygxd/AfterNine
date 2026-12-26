local M = {}
M.dependencies = {"core_vehicle_colors", "afterNineCameras"}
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

-- Accept raw PC paints, names and legacy RGB arrays; never mutate metadata.
local function lookupPaint(value, namedPaints)
  local paint = type(value) == "string" and namedPaints[value] or value
  local color = type(paint) == "table" and paint.baseColor
  if type(color) == "table" then
    local r, g, b = tonumber(color[1]), tonumber(color[2]), tonumber(color[3])
    if r and g and b then
      local result = deepcopy(paint)
      result.baseColor = {r, g, b, tonumber(color[4]) or 1}
      return result
    end
  end
end

local function readTable(path)
  if not path or not FS:fileExists(path) then return {} end
  local ok, value = pcall(jsonReadFile, path)
  return ok and type(value) == "table" and value or {}
end

local function readPaintMetadata(modelKey, filename)
  if not filename then return {}, {} end
  local directory, basename = filename:match("^(.*[/])([^/]+)%.[Pp][Cc]$")
  if not basename then return {}, {} end
  local raw = readTable(directory .. "info_" .. basename .. ".json")
  local _, _, configKey = splitVehicleId(filename:sub(#vehiclesRoot + 1))
  local ok, info = false, nil
  if configKey then ok, info = pcall(core_vehicles.getConfig, modelKey, configKey) end
  return ok and type(info) == "table" and info or {}, raw
end

local function multiSetup(value, ...)
  if type(value) == "table" then return value end
  if type(value) ~= "string" then return nil end
  for i = 1, select("#", ...) do
    local source = select(i, ...)
    if type(source) == "table" then
      if type(source[value]) == "table" then return source[value] end
      for _, setup in pairs(source) do
        if type(setup) == "table" and setup.name == value then return setup end
      end
    end
  end
end

local function resolveConfigPaints(modelKey, filename, config)
  local info, sidecar = readPaintMetadata(modelKey, filename)
  local model = core_vehicles.getModel(modelKey).model or {}
  local rawModel = readTable(vehiclesRoot .. modelKey .. "/info.json")
  config = type(config) == "table" and config or {}
  local linked, linkedInfo, linkedSidecar = {}, {}, {}
  if type(config.vehicles) == "table" and type(config.vehicles[1]) == "table" then
    config = config.vehicles[1]
    local link = config.linkedPCFile
    if type(link) == "string" then
      local relative = link:match("^/?vehicles/(.+)$")
      if not relative then relative = modelKey .. "/" .. link end
      local linkedModel, linkedPath = splitVehicleId(relative)
      if linkedModel and linkedPath and FS:fileExists(linkedPath) then
        linked = readTable(linkedPath)
        if type(linked.vehicles) == "table" and type(linked.vehicles[1]) == "table" then linked = linked.vehicles[1] end
        linkedInfo, linkedSidecar = readPaintMetadata(linkedModel, linkedPath)
      end
    end
  end
  local namedPaints = {}
  for _, source in ipairs({rawModel.paints or {}, model.paints or {}, linkedSidecar.paints or {}, sidecar.paints or {}}) do
    if type(source) == "table" then
      for name, paint in pairs(source) do namedPaints[name] = paint end
    end
  end
  local function setupFor(source)
    return multiSetup(source.defaultMultiPaintSetup, source.multiPaintSetups, sidecar.multiPaintSetups,
      info.multiPaintSetups, linkedSidecar.multiPaintSetups, linkedInfo.multiPaintSetups,
      rawModel.multiPaintSetups, model.multiPaintSetups)
  end
  local function fromConfig(source, i)
    local slots = source.paints
    local paint = lookupPaint(type(slots) == "table" and (slots[i] or slots["paint"..i]), namedPaints)
    if paint then return paint end
    local rgba = type(source.colors) == "table" and source.colors[i]
    if type(rgba) == "table" and tonumber(rgba[1]) and tonumber(rgba[2]) and tonumber(rgba[3]) then
      return createVehiclePaint({x=tonumber(rgba[1]), y=tonumber(rgba[2]), z=tonumber(rgba[3]), w=tonumber(rgba[4]) or 1})
    end
  end
  local function fromMetadata(source, i)
    local setup = setupFor(source)
    return lookupPaint(setup and (setup["paint"..i] or setup[i]), namedPaints)
      or lookupPaint(source["defaultPaintName"..i], namedPaints)
  end
  local paints = {}
  for i = 1, 3 do
    paints[i] = fromConfig(config, i) or fromConfig(linked, i)
      or fromMetadata(config, i) or fromMetadata(sidecar, i) or fromMetadata(info, i)
      or fromMetadata(linkedSidecar, i) or fromMetadata(linkedInfo, i)
      or fromMetadata(rawModel, i) or fromMetadata(model, i)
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
  for key, paint in pairs(readTable(vehiclesRoot .. selection[1] .. "/info.json").paints or {}) do paints[key] = paint end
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
-- Each room remembers its own music send, including when a new location is pending.
M.reverbKeys = {garage = "reverbLevel", officina = "officinaReverbLevel"}

M.locations = {
  {id = "garage", level = "garage_v2", label = "AfterNine Garage", hasLighting = true},
  {id = "photoStudio", level = "showroom_v2_lighting_simple", label = "Photo Studio"},
  {id = "photoStudioWhite", level = "showroom_v2_lighting_simple", label = "Photo Studio White"},
  {id = "legacyZoneB", level = "showroom_v2", label = "Legacy Showroom"},
  {id = "pitLane", level = "hirochi_raceway", label = "Hirochi Pit Lane", outdoor = true},
  {id = "officina", level = "an_officina", label = "Officina 09", hasLighting = true},
  {id = "tiber", level = "an_tiber", label = "Tiber", outdoor = true},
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
local backdropMaterialName = "showroom_v2_lighting_backdrop"
local savedBackdrop

local function setWhiteBackdrop(enabled)
  if not enabled and not savedBackdrop then return end
  local mat = scenetree.findObject(backdropMaterialName)
  if not mat then
    if enabled then log("W", "AfterNine", "Photo Studio backdrop material unavailable") end
    return
  end
  local id = mat:getId()
  if savedBackdrop and savedBackdrop.id ~= id then savedBackdrop = nil end
  if not enabled and not savedBackdrop then return end
  local color = mat:getField("baseColorFactor", 0)
  if not color or color == "" then return end
  if enabled then
    if savedBackdrop then return end
    savedBackdrop = {id = id, color = color}
    mat:setField("baseColorFactor", 0, "1 1 1 1")
  else
    mat:setField("baseColorFactor", 0, savedBackdrop.color)
    savedBackdrop = nil
  end
  mat:reload()
end

function M.restoreStudioTools()
  setWhiteBackdrop(false)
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
  setWhiteBackdrop(location == "photoStudioWhite")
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
local customLights = {
  officina = {"of_skyR", "of_fill", "of_workR", "of_canopy", "of_tail", "of_south",
    "of_skyL", "of_fill2", "of_workL", "of_loft", "of_wallR", "of_wallL",
    "of_doorR", "of_doorL", "of_return", "of_loftReturn", "of_officeA", "of_officeB"},
}
for i = 1, 11 do lightingNames[i] = "SpotLight_" .. i end
for i = 8, 19 do lightingNames[#lightingNames + 1] = "PointLight_" .. i end

local lighting = {
  gallery = {
    SpotLight = {"1 0.94 0.82 1", .88},
    PointLight = {"0.88 0.91 1 1", .80},
  },
  softbox = {
    SpotLight = {"0.94 0.97 1 1", .82},
    PointLight = {"0.85 0.92 1 1", .75},
  },
  blueHour = {
    SpotLight = {"0.51 0.72 1 1", .73},
    PointLight = {"0.17 0.34 0.89 1", .65},
  },
  neon = {
    SpotLight = {"0.88 0.76 1 1", .64},
    east = {"0.14 0.76 1 1", 1.08},
    west = {"1 0.16 0.46 1", .98},
    PointLight = {"0.41 0.17 0.86 1", .87},
  },
  tungsten = {
    SpotLight = {"1 0.79 0.55 1", .87},
    east = {"1 0.48 0.20 1", .83},
    west = {"1 0.88 0.71 1", .54},
    PointLight = {"0.43 0.31 0.25 1", .50},
  },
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

function M.musicFiles(includeReverb)
  local reverbFolder = musicFolder .. "reverb/"
  if not FS:directoryExists(reverbFolder) then FS:directoryCreate(reverbFolder, true) end
  local names, seen = {}, {}
  for _, folder in ipairs(includeReverb and {musicFolder, reverbFolder} or {musicFolder}) do
    for _, path in ipairs(FS:findFiles(folder, "*", 0, true, false) or {}) do
      local name = path:match("([^/\\]+)$")
      if name and not seen[name] and (M.musicPath(name) or M.musicPath(name, true)) then
        seen[name] = true
        names[#names + 1] = name
      end
    end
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
M.normalizePaints = normalizePaints

function M.defaultColors(selection)
  local result = {}
  for i = 1, 3 do
    local original = selection and selection.spawnPaints and selection.spawnPaints[i]
    local rgb = original and original.baseColor or {}
    local function byte(n) return math.floor(clamp(tonumber(rgb[n]) or 1, 0, 1)*255 + .5) end
    result[i] = string.format("#%02X%02X%02X",byte(1),byte(2),byte(3))
  end
  return result
end

function M.getPaints(settings, id)
  local byVehicle = type(settings) == "table" and settings.paintByVehicle
  return normalizePaints(type(byVehicle) == "table" and byVehicle[id] or nil)
end

local function hasCustomPaint(slot)
  return slot and (slot.hex ~= "" or slot.factory ~= "" or slot.customMaterial)
end

function M.applyPaints(car, slots, previous, selection)
  local id = car:getID()
  local data = core_vehicle_manager.getVehicleData(id)
  local originals = data and data.config and data.config.paints
  originals = type(originals) == "table" and originals or {}
  -- Live material updates can mutate config.paints. Snapshot missing stock
  -- colors once, so Default always restores the actual car after a drag.
  if selection then
    selection.spawnPaints = selection.spawnPaints or {}
    for i = 1, 3 do
      if not selection.spawnPaints[i] and originals[i] then selection.spawnPaints[i] = deepcopy(originals[i]) end
    end
  end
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
      local paint = lookupPaint(factory or original, {})
      if not paint then goto nextPaint end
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
    ::nextPaint::
  end
end

function M.directorPoints(points)
  local result = {}
  for _, p in ipairs(type(points) == "table" and points or {}) do
    if type(p) == "table" then
      result[#result+1] = {
        angle = clamp(tonumber(p.angle) or 35, -180, 180),
        distance = clamp(tonumber(p.distance) or 140, 50, 260),
        height = clamp(tonumber(p.height) or 110, 20, 500),
        aim = clamp(tonumber(p.aim) or 48, 10, 95),
        seconds = clamp(tonumber(p.seconds) or 6, 2, 20)
      }
    end
    if #result >= 16 then break end
  end
  return result
end

-- Display only figures belonging to this configuration; aggregated vehicle
-- ranges and unrelated stock trims are not valid measurements for custom PCs.
function M.getSpecs(id, vehicleId)
  local model, filename, key = splitVehicleId(id)
  if not model then return {} end
  local info, raw = readPaintMetadata(model, filename)
  -- Selector metadata keys can vary between stock and custom configurations.
  if key and not next(info) then
    local ok, entry=pcall(core_vehicles.getModel,model)
    if ok and type(entry)=="table" then
      for k,config in pairs(entry.configs or {}) do
        if type(config)=="table" and (k==key or config.key==key or configPath(model,config)==filename) then
          info=config; break
        end
      end
    end
  end
  local pc = readTable(filename)
  if type(pc.vehicles) == "table" and type(pc.vehicles[1]) == "table" then pc = pc.vehicles[1] end
  local liveConfig={}
  if vehicleId and core_vehicle_manager and type(core_vehicle_manager.getVehicleData)=="function" then
    local ok,d=pcall(core_vehicle_manager.getVehicleData,vehicleId)
    if ok and type(d)=="table" and type(d.config)=="table" then liveConfig=d.config end
  end
  local aliases = {Power={"Power","power"}, Torque={"Torque","torque"}, Weight={"Weight","weight","Mass","mass"},
    Drivetrain={"Drivetrain","drivetrain","DriveTrain","drivenWheels"}, Transmission={"Transmission","transmission"}}
  local function scalar(v)
    -- Some selector versions aggregate config metadata as a singleton list or set.
    if type(v) ~= "table" then return v end
    local count, one = 0, nil
    for k, item in pairs(v) do
      count = count + 1
      one = item == true and k or item
    end
    if count == 1 and type(one) ~= "table" then return one end
  end
  local specs = {}
  for field, names in pairs(aliases) do
    for _, source in ipairs({raw, info, info.aggregates or {}, pc.info or {}, pc, liveConfig.info or {}, liveConfig}) do
      if type(source) == "table" then
        for _, name in ipairs(names) do
          local v = scalar(source[name])
          if field == "Drivetrain" or field == "Transmission" then
            if type(v) == "string" and v:find("%S") then specs[field] = v:sub(1,32) end
          else
            local num = tonumber(v)
            if not num and type(v) == "string" then num = tonumber(v:match("^%s*([%d%.]+)%s*[a-zA-Z]*%s*$")) end
            if num and num > 0 and num < math.huge then specs[field] = math.floor(num + .5) end
          end
          if specs[field] then break end
        end
      end
      if specs[field] then break end
    end
  end
  return specs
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
  local director = M.directorPoints(settings.director)
  local plate = tostring(settings.plate or ""):upper():gsub("[^A-Z0-9 +%-]", ""):match("^%s*(.-)%s*$"):sub(1,10)
  local volume = tonumber(settings.volume) or 62
  local reverb = tonumber(settings.reverbLevel) or 100
  local playlist, seenTracks = {}, {}
  for _, track in ipairs(type(settings.playlist) == "table" and settings.playlist or {}) do
    if (track == "" or M.musicPath(track) or M.musicPath(track, true)) and not seenTracks[track] then
      seenTracks[track] = true
      playlist[#playlist + 1] = track
    end
  end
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
    lighting = lighting[settings.lighting] and settings.lighting or "original",
    logoMode = (settings.logoMode == "beamng" or settings.logoMode == "beamngWhite" or settings.logoMode == "beamngLight" or settings.logoMode == "beamngBlack" or settings.logoMode == "hidden") and settings.logoMode or "afternine",
    editSpeed = math.floor(clamp(tonumber(settings.editSpeed) or 80, 50, 100) + .5),
    camera = settings.camera == "director" and #director >= 2 and "director" or extensions.afterNineCameras.normalize(settings.camera),
    director = director, directorLens = clamp(tonumber(settings.directorLens) or 34, 18, 60),
    depth = clamp(tonumber(settings.depth) or 0, 0, 100),
    beatSync = settings.beatSync == true, idle = settings.idle ~= false,
    idleDelay = clamp(tonumber(settings.idleDelay) or 30, 10, 180),
    showStats = settings.showStats == true, plate = plate, customPlate = settings.customPlate ~= false,
    accent = type(settings.accent) == "string" and settings.accent:match("^#%x%x%x%x%x%x$") or "#ffd270",
    zoneBBackground = zoneBBackgrounds[settings.zoneBBackground] and settings.zoneBBackground or 1,
    volume = math.floor(math.max(0, math.min(100, volume)) + 0.5),
    reverbLevel = math.floor(math.max(0, math.min(100, reverb)) + 0.5),
    officinaReverbLevel = math.floor(clamp(tonumber(settings.officinaReverbLevel) or 60, 0, 100) + .5),
    spatialMusic = settings.spatialMusic == true,
    ambience = settings.ambience ~= false,
    playlist = playlist,
    usePlaylist = settings.usePlaylist == true and #playlist > 0,
    track = (settings.track == "@off" or M.musicPath(settings.track) or M.musicPath(settings.track, true)) and settings.track or "",
  }
end

function M.load(cars)
  return normalize(FS:fileExists(settingsPath) and jsonReadFile(settingsPath) or nil, cars)
end

function M.save(settings, cars)
  local normalized = normalize(settings, cars)
  -- The old saved playlist is loaded once as the starting play-next queue.
  normalized.playlist, normalized.usePlaylist = nil, nil
  local ok, result = pcall(jsonWriteFile, settingsPath, normalized, true)
  if not ok or result == false then return nil end
  if result == nil then
    -- Compatibility with builds where jsonWriteFile has no return value.
    local persisted = readTable(settingsPath)
    local function equal(a, b)
      if type(a) ~= type(b) then return false end
      if type(a) ~= "table" then return a == b end
      for k, v in pairs(a) do if not equal(v, b[k]) then return false end end
      for k in pairs(b) do if a[k] == nil then return false end end
      return true
    end
    if not equal(normalized, persisted) then return nil end
  end
  return normalized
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

function M.applyLighting(preset, location)
  M.restoreLighting()
  local palette = lighting[preset]
  if not palette then return end
  local custom = customLights[location]
  for index, name in ipairs(custom or lightingNames) do
    local light = scenetree.findObject(name)
    local style = light and palette[light:getClassName()]
    local number = custom and index or tonumber(name:match("^SpotLight_(%d+)$"))
    if style and number then
      if number <= 3 then style = palette.east or style end
      if number >= 7 and number <= 9 then style = palette.west or style end
    end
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
