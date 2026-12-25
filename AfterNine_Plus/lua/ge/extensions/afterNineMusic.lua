local M = {}
local bundledTrack = "/art/sound/afterNineStartup/forget_me_not_room.wav"
local trackPath = bundledTrack
local trackVolume = 0.62
local enabled, playing = true, false
local sourceId
local nextLoopCheck = 0
local nowPlaying = ""
local ambienceChannel = "AudioChannelEnvironment"
local ambienceMuted = false
local ambienceCheckDelay = 0

function M.setGarageAmbience(enabled)
  local mute = enabled == false
  if mute == ambienceMuted then return end
  ambienceMuted = mute
  ambienceCheckDelay = 0
  -- The third argument changes the live mixer value without saving an audio preference.
  local volume = mute and 0 or Engine.Audio.getChannelVolume(ambienceChannel, false)
  Engine.Audio.setChannelVolume(ambienceChannel, volume, true)
end

local function getSource()
  return sourceId and scenetree.findObjectById(sourceId)
end

function M.getNowPlaying()
  return nowPlaying
end

local function updateNowPlaying()
  local title = ""
  if getSource() then
    title = trackPath == bundledTrack and "Kistol – Forget Me Not"
      or (trackPath:match("([^/]+)%.[^%.]+$") or trackPath)
  end
  if nowPlaying == title then return end
  nowPlaying = title
  guihooks.trigger("AfterNineNowPlaying", title)
end

local function deleteSource()
  local source = getSource()
  sourceId = nil
  if source then source:delete() end
end

function M.stop()
  playing = false
  deleteSource()
  updateNowPlaying()
end

local function startSource()
  sourceId = Engine.Audio.createSource("AudioMusic", trackPath)
  local source = getSource()
  if not source then error("BeamNG did not create an audio source for " .. trackPath) end
  source:setVolume(trackVolume)
  source:play(0.35)
  nextLoopCheck = 1.3
end

function M.start()
  playing = true
  if not enabled or trackVolume == 0 or getSource() then return end
  local ok, err = pcall(startSource)
  if not ok then
    deleteSource()
    log("W", "afterNineMusic", tostring(err))
    if trackPath ~= bundledTrack then
      trackPath = bundledTrack
      return M.start()
    end
  end
  updateNowPlaying()
end

function M.configure(track, volume)
  local pack = extensions.afterNineGaragePack
  local path = pack.musicPath(track, true) or pack.musicPath(track) or bundledTrack
  local changed = path ~= trackPath
  enabled, trackPath, trackVolume = track ~= "@off", path, volume / 100
  if changed or not enabled or trackVolume == 0 then deleteSource() end
  local source = getSource()
  if source then
    source:setVolume(trackVolume)
  elseif playing then
    M.start()
  end
  updateNowPlaying()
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
  if not sourceId then return end
  nextLoopCheck = nextLoopCheck - dtReal
  if nextLoopCheck > 0 then return end
  nextLoopCheck = 0.08
  local source = getSource()
  if not source then
    sourceId = nil
    updateNowPlaying()
  elseif not source:isPlaying() then
    source:play(0)
    nextLoopCheck = 1.3
  end
end

function M.onExtensionUnloaded()
  M.setGarageAmbience(true)
  M.stop()
end

return M
