local M = {}
local trackPath = "/art/sound/afterNineStartup/forget_me_not_room.wav"
local trackTitle = "Kistol – Forget Me Not"
local trackVolume = 0.62
local sourceId
local nextLoopCheck = 0

local function getSource()
  return sourceId and scenetree.findObjectById(sourceId)
end

function M.getNowPlaying()
  return getSource() and trackTitle or ""
end

function M.stop()
  local source = getSource()
  sourceId = nil
  if source then source:delete() end
  guihooks.trigger("AfterNineNowPlaying", "")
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
  if getSource() then return end
  local ok, err = pcall(startSource)
  if not ok then
    M.stop()
    log("W", "afterNineMusic", tostring(err))
  else
    guihooks.trigger("AfterNineNowPlaying", trackTitle)
  end
end

function M.onUpdate(dtReal)
  if not sourceId then return end
  nextLoopCheck = nextLoopCheck - dtReal
  if nextLoopCheck > 0 then return end
  nextLoopCheck = 0.08
  local source = getSource()
  if not source then
    sourceId = nil
    guihooks.trigger("AfterNineNowPlaying", "")
  elseif not source:isPlaying() then
    source:play(0)
    nextLoopCheck = 1.3
  end
end

M.onExtensionUnloaded = M.stop

return M
