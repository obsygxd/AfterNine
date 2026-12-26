local M = {}
local bundledTrack = "/art/sound/afterNineStartup/forget_me_not_room.wav"
local bundledDryTrack = "/art/sound/afterNineStartup/forget_me_not_dry.ogg"
local trackPath, trackTitle = bundledDryTrack, "Kistol - Forget Me Not"
local wetPath, bakedOnly
local reverbKey, reverbLevel = nil, 0
local volume, audioMix = 0.62, 0
local active, paused, web = false, false, false
local sourceId, sourceWait, mixWait = nil, 0, 0
local wetSourceId
local revision, index = 0, 1
local tracks, repeatTrack = {""}, false
local configuredTrack = ""
local queue, queueInitialized = {}, false
local spatialEnabled, spatialWait = false, 0
local trackStream, streamOffset, streamSize
local ambienceChannel = "AudioChannelEnvironment"
local ambienceMuted, ambienceCheckDelay = false, 0

function M.setGarageAmbience(enabled)
  local mute = enabled == false
  if mute == ambienceMuted then return end
  ambienceMuted = mute
  ambienceCheckDelay = 0
  local value = mute and 0 or Engine.Audio.getChannelVolume(ambienceChannel, false)
  Engine.Audio.setChannelVolume(ambienceChannel, value, true)
end

local function getSource()
  return sourceId and scenetree.findObjectById(sourceId)
end

local function getWetSource()
  return wetSourceId and scenetree.findObjectById(wetSourceId)
end

local function deleteSource()
  local source, wet = getSource(), getWetSource()
  sourceId, wetSourceId = nil, nil
  if source then source:delete() end
  if wet then wet:delete() end
end

local function updateNativeMix()
  local source, wet = getSource(), getWetSource()
  if source then source:setVolume(volume * (wet and (1 - reverbLevel) or 1)) end
  if wet then wet:setVolume(volume * reverbLevel) end
end

local function getMix()
  local master = tonumber(settings.getValue("AudioMasterVol")) or 1
  local music = tonumber(settings.getValue("AudioMusicVol")) or 0.8
  return math.max(0, math.min(1, volume * master * music))
end

function M.currentTrack() return tracks[index] or "@off" end

function M.getNowPlaying()
  return active and trackPath and trackTitle or ""
end

function M.getPlayerState()
  return {
    revision = revision, path = active and trackPath or false,
    title = M.getNowPlaying(), paused = paused, volume = audioMix,
    canSkip = #tracks > 1 or #queue > 0, repeatTrack = repeatTrack,
    queue = queue, spatial = spatialEnabled,
    reverb = active and trackPath and not bakedOnly and reverbLevel or 0,
  }
end

local function publish()
  guihooks.trigger("AfterNineMusicState", M.getPlayerState())
end

local function closeTrackStream()
  if trackStream then trackStream:close() end
  trackStream, streamOffset, streamSize = nil, nil, nil
end

local function loadTrack()
  revision = revision + 1
  web = false
  closeTrackStream()
  deleteSource()
  local track = tracks[index]
  local pack = extensions.afterNineGaragePack
  wetPath, bakedOnly = nil, false
  if track == "@off" then
    trackPath, trackTitle = nil, ""
  else
    trackPath = pack.musicPath(track)
    if reverbKey then wetPath = pack.musicPath(track, true) end
    if trackPath then
      trackTitle = track:gsub("%.[^%.]+$", "")
    elseif wetPath and reverbLevel > 0 then
      trackPath, wetPath, bakedOnly = wetPath, nil, true
      trackTitle = track:gsub("%.[^%.]+$", "")
    else
      trackPath, trackTitle = bundledDryTrack, "Kistol - Forget Me Not"
      wetPath = reverbKey and bundledTrack or nil
    end
  end
  sourceWait = 2
  publish()
end

function M.start()
  if active then return end
  active, paused = true, false
  audioMix = getMix()
  loadTrack()
end

function M.stop()
  if not active then return end
  active, paused = false, false
  revision = revision + 1
  web = false
  closeTrackStream()
  deleteSource()
  publish()
end

function M.configure(preferences, activeLocation, selectTrack)
  local pack = extensions.afterNineGaragePack
  local previousKey = reverbKey
  reverbKey = pack.reverbKeys[activeLocation]
  reverbLevel = reverbKey and (preferences[reverbKey] or 0) / 100 or 0
  local allowBakedOnly = reverbLevel > 0
  spatialEnabled = preferences.spatialMusic == true
  local selected = preferences.track
  local library, first = {selected}, 1
  local current = tracks[index]
  local reset = previousKey ~= reverbKey or configuredTrack ~= selected or (selectTrack and current ~= selected)
  if selected ~= "@off" then
    library = {""}
    for _, track in ipairs(pack.musicFiles(allowBakedOnly)) do
      library[#library + 1] = track
      if track == selected then first = #library end
    end
  end
  if not queueInitialized then
    queueInitialized = true
    if preferences.usePlaylist then
      for _, track in ipairs(preferences.playlist or {}) do queue[#queue + 1] = track end
    end
  end
  if selected ~= "@off" then
    local available = {}
    for _, track in ipairs(library) do available[track] = true end
    for i = #queue, 1, -1 do
      if not available[queue[i]] then table.remove(queue, i) end
    end
  end
  local nextIndex = first
  if not reset then
    for i, track in ipairs(library) do
      if track == current then nextIndex = i break end
    end
  end
  configuredTrack = selected
  tracks, index, volume = library, nextIndex, preferences.volume / 100
  audioMix = getMix()
  updateNativeMix()
  if reset or tracks[index] ~= current then
    paused = false
    loadTrack()
  else
    publish()
  end
end

function M.toggleQueuedTrack(track)
  if type(track) ~= "string" or not active or not trackPath then return end
  for i, queued in ipairs(queue) do
    if queued == track then
      table.remove(queue, i)
      publish()
      return
    end
  end
  for _, available in ipairs(tracks) do
    if available == track then
      queue[#queue + 1] = track
      publish()
      return
    end
  end
end

function M.skip(direction)
  if not active or not trackPath or (direction ~= 1 and direction ~= -1) then return end
  if direction == 1 and #queue > 0 then
    local nextTrack = table.remove(queue, 1)
    for i, track in ipairs(tracks) do
      if track == nextTrack then
        index, paused = i, false
        loadTrack()
        return
      end
    end
  end
  if #tracks < 2 then return end
  index = (index - 1 + direction) % #tracks + 1
  paused = false
  loadTrack()
end

local function trackEnded()
  if not repeatTrack and (#queue > 0 or #tracks > 1) then
    M.skip(1)
  else
    loadTrack()
  end
end

function M.updateSpeaker(speaker, dtReal)
  if not spatialEnabled or not active or not web or not trackPath or paused then return end
  spatialWait = spatialWait - dtReal
  if spatialWait > 0 then return end
  spatialWait = 0.05
  local position, rotation = core_camera.getPosition(), core_camera.getQuat()
  if not position or not rotation then return end
  local offset = speaker - position
  local right = rotation * vec3(1, 0, 0)
  local up = rotation * vec3(0, 0, 1)
  local forward = rotation * vec3(0, 1, 0)
  guihooks.trigger("AfterNineSpeakerPosition", {x = offset:dot(right), y = offset:dot(up), z = -offset:dot(forward)})
end

function M.toggleRepeat()
  if not active or not trackPath then return end
  repeatTrack = not repeatTrack
  publish()
end

function M.webReady(id)
  if id ~= revision or not active or not trackPath then return false end
  web = true
  closeTrackStream()
  deleteSource()
  return true
end

function M.webEnded(id)
  if id == revision and web and not paused then trackEnded() end
end

function M.webFailed(id, reason)
  if id ~= revision then return end
  web = false
  closeTrackStream()
  if not getSource() then sourceWait = 0 end
  if type(reason) == "string" then
    log("W", "afterNineMusic", "Using game audio: " .. reason:sub(1, 120))
  end
end

-- Some CEF builds cannot open a mounted audio path directly. Only expose the
-- selected and validated music file to the UI, one bounded chunk at a time.
function M.readTrackChunk(id, offset)
  local chunkSize = 96 * 1024
  local maxSize = 128 * 1024 * 1024
  if id ~= revision or not active or not trackPath or type(offset) ~= "number"
    or offset < 0 or offset % chunkSize ~= 0 then return end
  if offset == 0 then
    closeTrackStream()
    -- BeamNG's readFile helper opens in text mode, which corrupts binary
    -- music on Windows. The VFS path is resolved from the active track.
    trackStream = io.open(trackPath, "rb")
    if not trackStream then return end
    local info = FS:stat(trackPath)
    streamSize = type(info) == "table" and tonumber(info.filesize or info.size) or nil
    streamOffset = 0
  end
  if not trackStream or streamOffset ~= offset then return end
  if offset >= maxSize or (streamSize and streamSize > maxSize) then
    closeTrackStream()
    return
  end
  local bytes = trackStream:read(chunkSize) or ""
  streamOffset = offset + #bytes
  if streamOffset > maxSize then closeTrackStream(); return end
  local chunk = {
    hex = (bytes:gsub(".", function(byte) return string.format("%02x", byte:byte()) end)),
    done = #bytes < chunkSize,
  }
  if chunk.done then closeTrackStream() end
  return chunk
end

function M.toggle()
  if not active or not trackPath then return end
  paused = not paused
  if not web then
    if paused then deleteSource() else sourceWait = 0 end
  end
  publish()
end

local function startNative()
  local ok, err = pcall(function()
    sourceId = Engine.Audio.createSource("AudioMusic", trackPath)
    local source = getSource()
    if not source then error("Audio source unavailable") end
    if wetPath then
      local wetOk, wetId = pcall(Engine.Audio.createSource, "AudioMusic", wetPath)
      if wetOk then wetSourceId = wetId end
    end
    updateNativeMix()
    source:play(0.35)
    local wet = getWetSource()
    if wet then wet:play(0.35) end
  end)
  if not ok then
    deleteSource()
    log("W", "afterNineMusic", tostring(err))
  end
  sourceWait = ok and 1.3 or math.huge
end

function M.onUpdate(dtReal)
  if ambienceMuted then
    ambienceCheckDelay = ambienceCheckDelay - dtReal
    if ambienceCheckDelay <= 0 then
      ambienceCheckDelay = 0.25
      if Engine.Audio.getChannelVolume(ambienceChannel, true) ~= 0 then
        Engine.Audio.setChannelVolume(ambienceChannel, 0, true)
      end
    end
  end
  if not active or not trackPath then return end
  mixWait = mixWait - dtReal
  if mixWait <= 0 then
    mixWait = 0.25
    local nextMix = getMix()
    if nextMix ~= audioMix then
      audioMix = nextMix
      publish()
    end
  end
  if web or paused then return end
  sourceWait = sourceWait - dtReal
  if sourceWait > 0 then return end
  sourceWait = 0.08
  local source = getSource()
  if not source then
    startNative()
  elseif not source:isPlaying() then
    trackEnded()
  end
end

function M.onExtensionUnloaded()
  M.setGarageAmbience(true)
  M.stop()
end

return M
