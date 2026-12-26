import { reactive } from "vue"
import { useBridge } from "@/bridge"
import { runRaw, serialize } from "@/bridge/libs/Lua.js"
import { garageDryGain, garageImpulse, garageWetGain } from "./garageReverb.js"

const event = "AfterNineMusicState"
const speakerEvent = "AfterNineSpeakerPosition"
const chunkSize = 96 * 1024
export const player = reactive({
  title: "", paused: false, canSkip: false, position: 0, duration: 0, web: false,
  repeatTrack: false, queue: [], needsGesture: false,
})

let audio, blobUrl, state, timer
let trackReady = false
let claimingAudio
let eventCount = 0
let roomContext, roomImpulse, roomNodes, roomGains
let speakerPosition
let listenForBeats = false
let beatTimer, analyser
const spectrum = new Uint8Array(512)
let bassMean = 0, previousBass = 0, lastBeat = -1

function stopAnalysis() {
  if (beatTimer !== undefined) clearInterval(beatTimer)
  beatTimer = undefined
  bassMean = previousBass = 0
  lastBeat = -1
}

function analyseBeat() {
  if (!listenForBeats || !analyser || !audio || audio.paused || !player.web || !state?.volume) return
  analyser.getByteFrequencyData(spectrum)
  const high = Math.min(20, Math.ceil(210 * analyser.fftSize / roomContext.sampleRate))
  let bass = 0
  for (let i=1; i<=high; i++) bass += spectrum[i] * spectrum[i]
  bass /= high
  const now = roomContext.currentTime
  if (bassMean && bass > Math.max(900, bassMean*1.22) && bass > previousBass*1.1 && now-lastBeat>.32) {
    lastBeat=now
    void runRaw("extensions.afterNineStartup and extensions.afterNineStartup.menuBeat()")
  }
  bassMean = bassMean ? .94*bassMean + .06*bass : bass
  previousBass=bass
}

function connectAnalysis() {
  if (!roomNodes || !listenForBeats || beatTimer || !roomContext.createAnalyser) return
  if (!analyser) {
    analyser=roomContext.createAnalyser()
    analyser.fftSize=1024
    analyser.smoothingTimeConstant=.26
    roomNodes[0].connect(analyser)
    roomNodes.push(analyser)
  }
  beatTimer=setInterval(analyseBeat, 25)
}

export function setBeatAnalysis(enabled) {
  listenForBeats=!!enabled
  if (!enabled) return stopAnalysis()
  if (roomNodes) connectAnalysis()
  else if (audio && player.web && !state?.paused) void applyRoomAudio(audio)
}

function command(call) {
  return runRaw("extensions.afterNineMusic and extensions.afterNineMusic." + call)
}

function releaseAudio() {
  stopAnalysis()
  analyser = undefined
  clearTimeout(timer)
  const old = audio
  audio = undefined
  if (roomNodes) {
    for (const node of roomNodes) node.disconnect()
    roomNodes = roomGains = undefined
  }
  if (old) {
    old.pause()
    old.removeAttribute("src")
    old.load()
  }
  if (blobUrl) URL.revokeObjectURL(blobUrl)
  blobUrl = undefined
  trackReady = false
  claimingAudio = undefined
  player.needsGesture = false
  player.web = false
  player.duration = 0
  player.position = 0
}

function updateGarageMix() {
  const amount = state.reverb || 0
  const now = roomContext.currentTime
  roomGains.dry.gain.setTargetAtTime(1 - amount * (1 - garageDryGain), now, 0.025)
  roomGains.wet.gain.setTargetAtTime(amount * garageWetGain, now, 0.025)
  roomGains.flat.gain.setTargetAtTime(state.spatial ? 0 : 1, now, 0.04)
  roomGains.spatial.gain.setTargetAtTime(state.spatial ? 1 : 0, now, 0.04)
}

function onSpeakerPosition(position) {
  if (!state?.spatial || ![position?.x, position?.y, position?.z].every(Number.isFinite)) return
  speakerPosition = position
  if (!roomGains) return
  const { panner } = roomGains
  const now = roomContext.currentTime
  panner.positionX.setTargetAtTime(position.x, now, 0.08)
  panner.positionY.setTargetAtTime(position.y, now, 0.08)
  panner.positionZ.setTargetAtTime(position.z, now, 0.08)
}

async function applyRoomAudio(current) {
  if (audio !== current || !(state?.reverb || state?.spatial || listenForBeats) || typeof AudioContext !== "function") return
  try {
    if (roomGains) return updateGarageMix()
    roomContext ??= new AudioContext()
    if (roomContext.state !== "running") await roomContext.resume()
    if (audio !== current || roomNodes || !(state.reverb || state.spatial || listenForBeats) || roomContext.state !== "running") return

    roomImpulse ??= garageImpulse(roomContext)
    const dry = roomContext.createGain()
    const wet = roomContext.createGain()
    const flat = roomContext.createGain()
    const spatial = roomContext.createGain()
    const panner = roomContext.createPanner()
    const convolver = roomContext.createConvolver()
    const limiter = roomContext.createDynamicsCompressor()
    const amount = state.reverb || 0
    dry.gain.value = 1 - amount * (1 - garageDryGain)
    wet.gain.value = amount * garageWetGain
    flat.gain.value = state.spatial ? 0 : 1
    spatial.gain.value = state.spatial ? 1 : 0
    panner.panningModel = "HRTF"
    panner.distanceModel = "inverse"
    panner.refDistance = 4
    panner.rolloffFactor = 0.45
    panner.maxDistance = 25
    panner.positionZ.value = -4
    convolver.normalize = false
    convolver.buffer = roomImpulse
    limiter.threshold.value = -3
    limiter.knee.value = 6
    limiter.ratio.value = 12
    limiter.attack.value = 0.003
    dry.connect(flat).connect(limiter)
    dry.connect(panner).connect(spatial).connect(limiter)
    convolver.connect(wet).connect(limiter)
    limiter.connect(roomContext.destination)
    const source = roomContext.createMediaElementSource(current)
    source.connect(dry)
    source.connect(convolver)
    roomNodes = [source, dry, wet, convolver, limiter, flat, spatial, panner]
    roomGains = { dry, wet, flat, spatial, panner }
    connectAnalysis()
    if (speakerPosition) onSpeakerPosition(speakerPosition)
  } catch {
    // CEF builds without Web Audio can still play the existing media.
  }
}

function syncPlayback() {
  if (!audio || !player.web) return
  const current = audio
  const revision = state.revision
  current.volume = state.volume
  if (state.paused) {
    current.pause()
  } else {
    current.play().then(() => applyRoomAudio(current)).catch(error => {
      if (audio !== current || state.paused || error.name === "AbortError") return
      if (error.name === "NotAllowedError") {
        player.needsGesture = true
        player.web = false
      } else {
        releaseAudio()
      }
      void command("webFailed(" + revision + ", " + serialize(error.name) + ")")
    })
  }
}

async function blobFromGame(current, revision, path) {
  const parts = []
  for (let offset = 0; audio === current; offset += chunkSize) {
    const chunk = await command("readTrackChunk(" + revision + ", " + offset + ")")
    if (audio !== current || typeof chunk?.hex !== "string") return
    const bytes = new Uint8Array(chunk.hex.length / 2)
    for (let i = 0; i < bytes.length; i++) {
      bytes[i] = Number.parseInt(chunk.hex.slice(i * 2, i * 2 + 2), 16)
    }
    parts.push(bytes)
    if (chunk.done) {
      if (offset === 0 && !bytes.length) return
      const ext = path.split(".").pop().toLowerCase()
      const type = { wav: "audio/wav", ogg: "audio/ogg", mp3: "audio/mpeg" }[ext]
      return new Blob(parts, { type })
    }
  }
}

function resumeContextOnGesture() {
  if (!(state?.reverb || state?.spatial || listenForBeats) || typeof AudioContext !== "function") return
  try {
    roomContext ??= new AudioContext()
    if (roomContext.state === "suspended") void roomContext.resume().catch(() => {})
  } catch {
    // Media playback remains available if the audio graph is unsupported.
  }
}

async function claimBrowserAudio(allowPaused = false) {
  const current = audio
  if (!current || !trackReady || player.web || claimingAudio === current || (state.paused && !allowPaused)) return
  claimingAudio = current
  const revision = state.revision
  current.muted = allowPaused && state.paused
  try {
    // Test playback before handing off so autoplay restrictions never stop
    // the already playing native source.
    await current.play()
    if (audio !== current) return
    if (!await command("webReady(" + revision + ")") || audio !== current) return
    player.duration = current.duration
    player.position = current.currentTime
    player.web = true
    player.needsGesture = false
  } catch (error) {
    if (audio !== current) return
    player.needsGesture = error.name === "NotAllowedError"
    void command("webFailed(" + revision + ", " + serialize(error.name || "playback failed") + ")")
  } finally {
    current.muted = false
    if (audio === current) {
      claimingAudio = undefined
      if (player.web) syncPlayback()
      else current.pause()
    }
  }
}

function onAudioGesture(event) {
  if (!event.isTrusted || !audio) return
  resumeContextOnGesture()
  if (player.needsGesture && !state.paused && !event.target?.closest?.(".after-nine-play-toggle, .after-nine-audio-unlock")) {
    void claimBrowserAudio()
  }
}

function openTrack(path, revision) {
  const current = new Audio()
  audio = current
  current.preload = "auto"
  current.volume = state.volume
  let tryingDirect = false

  const fail = () => {
    if (audio !== current) return
    releaseAudio()
    void command('webFailed(' + revision + ', "could not decode the track")')
  }

  const tryDirect = () => {
    if (audio !== current || trackReady) return
    clearTimeout(timer)
    if (tryingDirect) {
      fail()
      return
    }
    tryingDirect = true
    current.src = path.split("/").map(encodeURIComponent).join("/")
    timer = setTimeout(fail, 7000)
  }

  const tryBlob = async () => {
    timer = setTimeout(tryDirect, 10000)
    try {
      const blob = await blobFromGame(current, revision, path)
      if (audio !== current || tryingDirect || trackReady) return
      clearTimeout(timer)
      if (!blob) {
        tryDirect()
        return
      }
      blobUrl = URL.createObjectURL(blob)
      current.src = blobUrl
      timer = setTimeout(tryDirect, 7000)
    } catch {
      if (!tryingDirect) tryDirect()
    }
  }

  current.addEventListener("canplay", () => {
    if (audio !== current || trackReady || !Number.isFinite(current.duration) || current.duration <= 0) return
    trackReady = true
    clearTimeout(timer)
    void claimBrowserAudio()
  })
  current.addEventListener("error", () => {
    if (audio !== current) return
    if (trackReady || tryingDirect) fail()
    else tryDirect()
  })
  current.addEventListener("timeupdate", () => {
    if (audio === current && player.web) player.position = current.currentTime
  })
  current.addEventListener("ended", () => {
    if (audio === current && player.web) void command("webEnded(" + revision + ")")
  })
  void tryBlob()
}

function onState(next) {
  eventCount++
  if (!next || typeof next.revision !== "number") return
  const changed = !state || state.revision !== next.revision || state.path !== next.path
  const playbackChanged = !state || state.paused !== next.paused || state.volume !== next.volume
  const effectsChanged = !state || state.reverb !== next.reverb || state.spatial !== next.spatial
  state = next
  player.title = next.title
  player.paused = next.paused
  player.canSkip = next.canSkip
  player.repeatTrack = next.repeatTrack === true
  player.queue = next.queue && typeof next.queue === "object"
    ? Object.values(next.queue).filter(track => typeof track === "string")
    : []
  if (changed) {
    releaseAudio()
    if (next.path) openTrack(next.path, next.revision)
  } else {
    if (playbackChanged) {
      if (player.web) syncPlayback()
      else if (!state.paused && !player.needsGesture) void claimBrowserAudio()
    }
    if (effectsChanged && audio && player.web) {
      if (roomGains) updateGarageMix()
      else if (!state.paused) void applyRoomAudio(audio)
    }
  }
}

export function startMusicPlayer() {
  useBridge().events.on(event, onState)
  useBridge().events.on(speakerEvent, onSpeakerPosition)
  window.addEventListener("pointerdown", onAudioGesture, true)
  window.addEventListener("keydown", onAudioGesture, true)
  const observed = eventCount
  void command("getPlayerState()").then(next => {
    if (observed === eventCount) onState(next)
  })
}

export function stopMusicPlayer() {
  listenForBeats = false
  useBridge().events.off(event, onState)
  useBridge().events.off(speakerEvent, onSpeakerPosition)
  window.removeEventListener("pointerdown", onAudioGesture, true)
  window.removeEventListener("keydown", onAudioGesture, true)
  eventCount++
  if (state?.path) void command("webFailed(" + state.revision + ")")
  state = undefined
  player.title = ""
  player.queue = []
  speakerPosition = undefined
  releaseAudio()
  if (roomContext) void roomContext.close()
  roomContext = roomImpulse = undefined
}

export function seekMusic(value) {
  if (!audio || !player.web || !Number.isFinite(value)) return
  audio.currentTime = Math.min(player.duration, Math.max(0, value))
  player.position = audio.currentTime
}

export async function toggleMusic() {
  resumeContextOnGesture()
  if (!player.web && audio && state.paused) await claimBrowserAudio(true)
  return command("toggle()")
}

export function unlockMusicControls() {
  resumeContextOnGesture()
  return claimBrowserAudio(true)
}

export function skipMusic(direction) {
  return command(direction < 0 ? "skip(-1)" : "skip(1)")
}

export function toggleRepeatMusic() {
  return command("toggleRepeat()")
}

export function toggleQueuedMusic(track) {
  return command("toggleQueuedTrack(" + serialize(track) + ")")
}
