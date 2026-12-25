<template>
  <Teleport to="body">
    <main
      v-if="visible"
      class="after-nine"
      :class="{ 'after-nine-live': phase === 'ready' }"
      aria-label="AfterNine"
    >
      <div v-if="phase !== 'ready'" class="after-nine-scene" aria-hidden="true"></div>
      <header class="after-nine-brand">
        <span>BEAMNG.DRIVE</span>
        <h1>After<span>Nine</span><span class="after-nine-plus">+</span></h1>
      </header>

      <nav class="after-nine-actions" :class="{ 'after-nine-actions-hidden': garageOpen }" aria-label="Main menu" :inert="garageOpen">
        <button
          v-for="(item, index) in items"
          :key="item.title"
          :ref="node => { buttons[index] = node }"
          type="button"
          :class="{ 'after-nine-studio': item.garage }"
          :disabled="pending || (item.garage && phase !== 'ready')"
          @focus="select(index)"
          @click="activate(item)"
        >
          <span v-if="item.garage">After<span class="after-nine-studio-accent">Nine+</span> Studio</span>
          <span v-else>{{ item.title }}</span>
          <span aria-hidden="true">↗</span>
        </button>
      </nav>

      <footer class="after-nine-footer">
        <p v-if="phase === 'ready' && nowPlaying" class="after-nine-music">
          <span class="after-nine-music-icon" aria-hidden="true">♫</span>
          <span class="after-nine-track" :title="nowPlaying">Now playing: <strong>{{ nowPlaying }}</strong></span>
        </p>
        <p v-if="pending || phase === 'loading' || phase === 'leaving'" class="after-nine-status" role="status">Loading…</p>
        <p v-else-if="phase === 'unavailable'" class="after-nine-status" role="status">3D scene unavailable</p>
        <p v-else-if="phase === 'ready' && vehicleLabel" class="after-nine-car">{{ vehicleLabel }}</p>
      </footer>

      <div v-if="garageOpen" class="garage-backdrop">
        <section class="garage-panel" role="dialog" aria-modal="true" aria-labelledby="garage-title">
          <header class="garage-heading">
            <h2 id="garage-title"><span class="garage-wordmark">After<span class="after-nine-studio-accent">Nine<span class="garage-wordmark-plus">+</span></span></span> Studio</h2>
            <button ref="garageBack" type="button" class="garage-button" :disabled="garageSaving" @click="closeGarage">Back</button>
          </header>
          <form id="after-nine-garage-form" class="garage-form" @submit.prevent="saveGarage()">
            <nav class="garage-tabs" aria-label="Garage settings">
              <button
                v-for="tab in garageTabs"
                :key="tab"
                type="button"
                class="garage-button"
                :aria-pressed="garageTab === tab"
                @click="garageTab = tab"
              >{{ tab }}</button>
            </nav>
            <div :key="garageTab" class="garage-content">
              <p v-if="!garageDraft && !garageMessage" class="garage-note" role="status">Loading garage settings…</p>
              <template v-if="garageDraft">
                <fieldset v-if="garageTab === 'Vehicles'" :disabled="garageBusy">
                  <legend>{{ vehicleModel?.label || "All vehicles" }}</legend>
                  <div class="garage-choices" role="group" aria-label="Selection mode" @change="saveGarage(true)">
                    <label><input v-model="garageDraft.carMode" type="radio" name="an-car-mode" value="random" /> Random lineup</label>
                    <label><input v-model="garageDraft.carMode" type="radio" name="an-car-mode" value="fixed" /> Fixed car</label>
                  </div>
                  <div v-if="garageDraft.carMode === 'random'" class="garage-catalogue-tools">
                    <span class="garage-note">{{ garageDraft.pool.length ? garageDraft.pool.length + " in your lineup" : "Default lineup" }}</span>
                    <button v-if="garageDraft.pool.length" type="button" class="garage-button" @click="garageDraft.pool = []">Clear lineup</button>
                    <button type="button" class="garage-button garage-draw" @click="saveGarage(true, true)">Draw a car</button>
                  </div>
                  <div class="garage-catalogue-tools">
                    <button v-if="vehicleModel" type="button" class="garage-button" @click="showModels">All vehicles</button>
                    <input v-model.trim="vehicleSearch" class="garage-search" type="search" :aria-label="vehicleModel ? 'Search configurations' : 'Search vehicles'" :placeholder="vehicleModel ? 'Search configurations' : 'Search vehicles or brands'" />
                  </div>
                  <p v-if="vehicleLoading" class="garage-note" role="status">Loading configurations…</p>
                  <p v-else-if="!vehicleGroups.length" class="garage-note" role="status">No matching vehicles or configurations.</p>
                  <div class="garage-catalogue">
                    <section v-for="group in vehicleGroups" :key="group.label">
                      <h3 v-if="group.label">{{ group.label }}</h3>
                      <div class="garage-vehicle-grid">
                        <button
                          v-for="vehicle in group.entries"
                          :key="vehicle.id"
                          type="button"
                          class="garage-vehicle-card"
                          :aria-pressed="vehicleModel || group.direct ? (garageDraft.carMode === 'fixed' ? garageDraft.fixedCar === vehicle.id : garageDraft.pool.includes(vehicle.id)) : undefined"
                          @click="vehicleModel || group.direct ? pickConfiguration(vehicle) : showConfigurations(vehicle)"
                        >
                          <img v-if="vehicle.preview" :src="vehicle.preview" alt="" loading="lazy" @error="$event.currentTarget.hidden = true" />
                          <span>{{ vehicle.label }} <small v-if="vehicle.custom">Custom</small></span>
                        </button>
                      </div>
                    </section>
                  </div>
                  <p v-if="garageSwitching" class="garage-note" role="status">Switching car…</p>
                </fieldset>

                <fieldset v-if="garageTab === 'Showroom'" class="garage-showroom" aria-label="Showroom" :disabled="garageBusy">
                  <section class="garage-showroom-group" aria-labelledby="garage-location-title">
                    <h3 id="garage-location-title">Location</h3>
                    <div class="garage-choices">
                      <label v-for="location in garageLocations" :key="location.id">
                        <input v-model="garageDraft.location" type="radio" name="an-location" :value="location.id" />
                        {{ location.label }}
                      </label>
                    </div>
                    <p class="garage-note">A new location loads the next time BeamNG starts.</p>
                  </section>
                  <section v-if="garageDraft.location === 'garage'" class="garage-showroom-group" aria-labelledby="garage-lighting-title">
                    <h3 id="garage-lighting-title">Lighting</h3>
                    <div class="garage-choices">
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="original" /> Original</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="workshop" /> Golden Hour</label>
                      <label><input v-model="garageDraft.lighting" type="radio" name="an-lighting" value="studio" /> Studio White</label>
                    </div>
                  </section>
                  <section class="garage-showroom-group" aria-labelledby="garage-camera-title">
                    <h3 id="garage-camera-title">Camera</h3>
                    <div class="garage-choices">
                      <label><input v-model="garageDraft.camera" type="radio" name="an-camera" value="orbit" /> Slow Orbit</label>
                      <label><input v-model="garageDraft.camera" type="radio" name="an-camera" value="details" /> Detail Pass</label>
                      <label><input v-model="garageDraft.camera" type="radio" name="an-camera" value="reveal" /> Cinematic Reveal</label>
                      <label><input v-model="garageDraft.camera" type="radio" name="an-camera" value="fixed" /> Fixed View</label>
                    </div>
                  </section>
                  <section v-if="activeGarageLocation === 'legacyZoneB'" class="garage-showroom-group" aria-labelledby="garage-floor-title">
                    <h3 id="garage-floor-title">Floor</h3>
                    <div class="garage-tabs">
                      <button
                        v-for="(label, index) in zoneBBackgrounds"
                        :key="label"
                        type="button"
                        class="garage-button"
                        :aria-pressed="garageDraft.zoneBBackground === index + 1"
                        @click="switchZoneBBackground(index + 1)"
                      >{{ label }}</button>
                    </div>
                  </section>
                </fieldset>

                <fieldset v-if="garageTab === 'Paint' && currentPaint" class="garage-paint" aria-label="Body paint" :disabled="garageBusy">
                  <section class="garage-paint-section" aria-labelledby="garage-paint-layer">
                    <h3 id="garage-paint-layer">Paint layer</h3>
                    <div class="garage-tabs" role="group" aria-labelledby="garage-paint-layer">
                      <button
                        v-for="index in 3"
                        :key="index"
                        type="button"
                        class="garage-button"
                        :aria-pressed="paintLayer === index - 1"
                        @click="paintLayer = index - 1"
                      >Paint {{ index }}</button>
                    </div>
                  </section>
                  <section class="garage-paint-section" aria-labelledby="garage-paint-factory">
                    <div class="garage-paint-row">
                      <h3 id="garage-paint-factory">Factory colors</h3>
                      <button type="button" class="garage-button garage-paint-default" :aria-pressed="defaultPaintActive" @click="garageDraft.paints[paintLayer] = factoryPaint()">Default paint</button>
                    </div>
                    <div v-if="factoryPalette.length" class="garage-paint-palette" role="group" aria-labelledby="garage-paint-factory">
                      <button
                        v-for="paint in factoryPalette"
                        :key="paint.id"
                        type="button"
                        class="garage-button garage-swatch"
                        :aria-pressed="!currentPaint.hex && currentPaint.factory === paint.id && currentPaint.factoryModel === currentModel"
                        :aria-label="paint.label"
                        :title="paint.label"
                        :style="{ '--paint': paint.hex }"
                        @click="selectFactoryPaint(paint)"
                      ></button>
                    </div>
                  </section>
                  <section class="garage-paint-section" aria-labelledby="garage-paint-custom">
                    <h3 id="garage-paint-custom">Custom color</h3>
                    <label class="garage-paint-hex">
                      HEX
                      <input v-model.trim="currentPaint.hex" type="text" pattern="#[0-9A-Fa-f]{6}" maxlength="7" placeholder="#2F5278" />
                    </label>
                  </section>
                  <section class="garage-paint-section" aria-labelledby="garage-paint-advanced">
                    <div class="garage-paint-row">
                      <h3 id="garage-paint-advanced">Advanced</h3>
                      <label class="garage-switch">
                        <input v-model="currentPaint.customMaterial" type="checkbox" role="switch" aria-labelledby="garage-paint-advanced" />
                        <span class="garage-switch-track" aria-hidden="true"></span>
                      </label>
                    </div>
                    <div v-if="currentPaint.customMaterial" class="garage-material">
                      <label v-for="field in materialFields" :key="field.key">
                        {{ field.label }} {{ currentPaint[field.key] }}%
                        <input v-model.number="currentPaint[field.key]" type="range" min="0" max="100" />
                      </label>
                    </div>
                  </section>
                </fieldset>

                <fieldset v-if="garageTab === 'Music'" :disabled="garageBusy">
                  <legend>Menu music</legend>
                  <label>
                    Volume {{ garageDraft.volume }}%
                    <input v-model.number="garageDraft.volume" type="range" min="0" max="100" />
                  </label>
                  <div class="garage-track-list" role="radiogroup" aria-label="Music track">
                    <label><input v-model="garageDraft.track" type="radio" name="an-track" value="" /> <span>Forget Me Not</span></label>
                    <label><input v-model="garageDraft.track" type="radio" name="an-track" value="@off" /> <span>Off</span></label>
                    <label v-for="track in garageTracks" :key="track">
                      <input v-model="garageDraft.track" type="radio" name="an-track" :value="track" />
                      <span>{{ track }}</span>
                    </label>
                  </div>
                  <p class="garage-note">Add an MP3, OGG or WAV to <code>settings/afterNineGaragePack/music</code> in your BeamNG user folder. Reopen this panel to refresh the list.</p>
                  <label class="garage-ambience">
                    Garage ambience
                    <span class="garage-switch">
                      <input v-model="garageDraft.ambience" type="checkbox" role="switch" />
                      <span class="garage-switch-track" aria-hidden="true"></span>
                    </span>
                  </label>
                </fieldset>

              </template>
            </div>
          </form>
          <footer class="garage-footer">
            <p class="garage-message" role="status">{{ garageMessage }}</p>
            <button type="submit" form="after-nine-garage-form" class="garage-button garage-save" :disabled="!garageDraft || garageBusy">{{ garageSaving ? "Saving…" : "Apply settings" }}</button>
          </footer>
        </section>
      </div>
    </main>
  </Teleport>
</template>

<script>
const modInfo = {
  uiSlots: ["mainmenu.top"],
}

</script>

<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from "vue"
import { useRoute } from "vue-router"
import { lua, useBridge } from "@/bridge"
import { runRaw, serialize } from "@/bridge/libs/Lua.js"
import { SysInfo } from "@/services"

const studioName = "AfterNine+ Studio"
const items = [
  { title: "Freeroam", route: "menu.freeroamLevels" },
  { title: "Career", route: "career.profiles" },
  { title: "Mods", route: "menu.mods.local" },
  { title: "Settings", route: "options" },
  { title: "More", route: "menu.others" },
  { title: studioName, garage: true },
  { title: "Quit" },
]
const materialFields = [
  { key: "chrominess", label: "Chrominess", default: 50 },
  { key: "metallic", label: "Metallic", default: 20 },
  { key: "roughness", label: "Roughness", default: 50 },
  { key: "clearcoat", label: "Clear Coat", default: 80 },
  { key: "clearcoatRoughness", label: "Clear Coat Roughness", default: 0 },
]
const garageTabs = ["Vehicles", "Paint", "Showroom", "Music"]
function factoryPaint() {
  const paint = { hex: "", customMaterial: false, factory: "", factoryModel: "" }
  for (const field of materialFields) paint[field.key] = field.default
  return paint
}
const { events } = useBridge()
const route = useRoute()
const phase = ref("idle")
const selected = ref(-1)
const vehicleLabel = ref("")
const nowPlaying = ref("")
const pending = ref(false)
const garageOpen = ref(false)
const garageBack = ref(null)
const garageDraft = ref(null)
const garageTab = ref("Vehicles")
const paintLayer = ref(0)
const currentPaint = computed(() => garageDraft.value?.paints?.[paintLayer.value])
const defaultPaintActive = computed(() => {
  const paint = currentPaint.value
  return !!paint && !paint.hex && !paint.factory && !paint.customMaterial
})
const garageCatalogue = ref([])
const garageRecent = ref([])
const factoryPalette = ref([])
const currentModel = ref("")
const vehicleModel = ref(null)
const vehicleConfigs = ref([])
const vehicleSearch = ref("")
const vehicleLoading = ref(false)
const garageTracks = ref([])
const garageLocations = ref([])
const activeGarageLocation = ref("")
const zoneBBackgrounds = ref([])
const garageMessage = ref("")
const garageSaving = ref(false)
const garageSwitching = ref(false)
const garageBusy = computed(() => garageSaving.value || garageSwitching.value)
const buttons = []
let openTimer
let garageSwitchTimer
let alive = true
let lastStatusEvent = 0
let lastCarEvent = 0
let lastTrackEvent = 0
let catalogueRequest = 0

const vehicleGroups = computed(() => {
  const search = vehicleSearch.value.toLowerCase()
  const entries = (vehicleModel.value ? vehicleConfigs.value : garageCatalogue.value)
    .filter(item => `${item.label} ${item.brand || ""}`.toLowerCase().includes(search))
  if (vehicleModel.value) return entries.length ? [{ label: "", entries }] : []
  const grouped = new Map()
  for (const entry of entries) {
    if (!grouped.has(entry.brand)) grouped.set(entry.brand, [])
    grouped.get(entry.brand).push(entry)
  }
  const groups = [...grouped].sort(([a], [b]) => a.localeCompare(b)).map(([label, entries]) => ({ label, entries }))
  const recent = garageRecent.value.filter(item => item.label.toLowerCase().includes(search))
  if (recent.length) groups.unshift({ label: "Recent", entries: recent, direct: true })
  return groups
})

function showModels() {
  catalogueRequest += 1
  vehicleModel.value = null
  vehicleSearch.value = ""
  vehicleConfigs.value = []
  vehicleLoading.value = false
}

async function showConfigurations(vehicle) {
  const request = ++catalogueRequest
  vehicleModel.value = vehicle
  vehicleSearch.value = ""
  vehicleConfigs.value = []
  vehicleLoading.value = true
  try {
    const args = [vehicle.model, vehicle.sub, vehicle.brand].map(serialize).join(", ")
    const configurations = await command(`getGarageVehicleConfigs(${args})`)
    if (request === catalogueRequest) vehicleConfigs.value = Array.isArray(configurations) ? configurations : []
  } catch {
    if (request === catalogueRequest) garageMessage.value = "Configurations could not be loaded."
  } finally {
    if (request === catalogueRequest) vehicleLoading.value = false
  }
}

function pickConfiguration(vehicle) {
  if (garageBusy.value) return
  const draft = garageDraft.value
  if (draft.carMode === "fixed") {
    draft.fixedCar = vehicle.id
    saveGarage(true)
  } else {
    draft.pool = draft.pool.includes(vehicle.id) ? draft.pool.filter(id => id !== vehicle.id) : [...draft.pool, vehicle.id]
  }
}

function selectFactoryPaint(paint) {
  garageDraft.value.paints[paintLayer.value] = {
    ...factoryPaint(), factory: paint.id, factoryModel: currentModel.value,
    customMaterial: currentPaint.value.customMaterial,
  }
  for (const field of materialFields) currentPaint.value[field.key] = paint[field.key]
}

function onNowPlaying(title) {
  lastTrackEvent += 1
  nowPlaying.value = typeof title === "string" ? title : ""
}

const visible = computed(() => route.name === "menu" &&
  (!SysInfo.gameState.value || ["loading", "ready", "leaving"].includes(phase.value)))

function command(call) {
  return runRaw(`extensions.afterNineStartup and extensions.afterNineStartup.${call}`)
}

function updatePhase(state) {
  if (!alive || typeof state !== "string") return
  phase.value = state
  if (state === "ready") {
    command("getVehicleLabel()").then(label => {
      if (alive && phase.value === "ready") vehicleLabel.value = typeof label === "string" ? label : ""
    })
  } else {
    vehicleLabel.value = ""
  }
  if (state === "unavailable") pending.value = false
}

function onStatus(state) {
  lastStatusEvent += 1
  updatePhase(state)
}

function loadPaintSlots(paints) {
  return Array.from({ length: 3 }, (_, i) => ({ ...factoryPaint(), ...paints?.[i] }))
}

function setGarageSwitching(switching) {
  clearTimeout(garageSwitchTimer)
  garageSwitching.value = switching
  if (switching) {
    // Allow the engine's ten-second timeout to return first.
    garageSwitchTimer = setTimeout(() => {
      garageSwitching.value = false
      garageMessage.value = "The showroom did not confirm the car switch."
    }, 12000)
  }
}

function onGarageCarChanged(label, model, palette, configId, paints) {
  lastCarEvent += 1
  setGarageSwitching(false)
  if (typeof label === "string") {
    vehicleLabel.value = label
    currentModel.value = model || ""
    factoryPalette.value = Array.isArray(palette) ? palette : []
    if (garageDraft.value) {
      garageDraft.value.paintVehicleId = configId
      garageDraft.value.paints = loadPaintSlots(paints)
    }
    garageMessage.value = "Now showing " + label + "."
  } else {
    garageMessage.value = "Settings saved, but the car could not be switched."
  }
}

function select(index) {
  selected.value = index
}

async function activate(item) {
  if (pending.value) return
  if (item.garage) {
    if (phase.value === "ready") await openGarage()
    return
  }
  clearTimeout(openTimer)
  if (!item.route) {
    lua.quit()
    return
  }
  pending.value = true
  try {
    await lua.extensions.ui_router.navigate(item.route)
  } finally {
    if (alive) pending.value = false
  }
}

async function openGarage() {
  showModels()
  garageDraft.value = null
  garageMessage.value = ""
  garageOpen.value = true
  command("setStudioPanelOpen(true)")
  await nextTick()
  garageBack.value?.focus()
  try {
    const data = await command("getGarageOptions()")
    if (!garageOpen.value) return
    if (!data?.settings) throw new Error("Missing garage settings")
    garageCatalogue.value = Array.isArray(data.catalogue) ? data.catalogue : []
    garageRecent.value = Array.isArray(data.recent) ? data.recent : []
    currentModel.value = data.currentModel || ""
    factoryPalette.value = Array.isArray(data.factoryPalette) ? data.factoryPalette : []
    garageTracks.value = Array.isArray(data.tracks) ? data.tracks : []
    garageLocations.value = Array.isArray(data.locations) ? data.locations : []
    activeGarageLocation.value = data.activeLocation || ""
    zoneBBackgrounds.value = Array.isArray(data.zoneBBackgrounds) ? data.zoneBBackgrounds : []
    setGarageSwitching(!!data.switching)
    const paints = loadPaintSlots(data.settings.paints)
    garageDraft.value = { ...data.settings, paints, pool: Array.isArray(data.settings.pool) ? data.settings.pool : [] }
  } catch {
    if (garageOpen.value) garageMessage.value = "Garage settings could not be loaded."
  }
}

async function switchZoneBBackground(index) {
  if (garageBusy.value || activeGarageLocation.value !== "legacyZoneB") return
  garageSaving.value = true
  garageMessage.value = ""
  try {
    const changed = await command(`switchZoneBBackground(${serialize(index)})`)
    if (!Number.isInteger(changed)) throw new Error("Missing background")
    garageDraft.value.zoneBBackground = changed
  } catch {
    garageMessage.value = "Background could not be switched."
  } finally {
    garageSaving.value = false
  }
}

function closeGarage() {
  if (!garageOpen.value) return
  showModels()
  garageOpen.value = false
  command("setStudioPanelOpen(false)")
  nextTick(() => buttons[selected.value]?.focus({ preventScroll: true }))
}

async function saveGarage(carOnly = false, redraw = false) {
  if (!garageDraft.value || garageBusy.value) return
  if (!carOnly && garageDraft.value.paints.some(({ hex }) => hex && !/^#[0-9A-Fa-f]{6}$/.test(hex))) {
    garageMessage.value = "Use a six-digit HEX color, such as #2F5278."
    return
  }
  garageSaving.value = true
  garageMessage.value = ""
  const observed = lastCarEvent
  try {
    const result = await command(`saveGarageOptions(${serialize(garageDraft.value)}, ${carOnly}, ${redraw})`)
    if (observed !== lastCarEvent) return
    setGarageSwitching(!!result?.switching)
    if (garageSwitching.value) return
    garageMessage.value = result?.saved
      ? (result.live && !result.locationPending ? "Settings saved." : "Settings saved. Restart BeamNG to apply pending changes.")
      : "Settings could not be saved."
  } catch {
    garageMessage.value = "Settings could not be saved."
  } finally {
    garageSaving.value = false
  }
}

function onKey(event) {
  if (!visible.value || garageOpen.value) return
  if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return
  if (event.target !== document.body && !buttons.includes(event.target)) return
  event.preventDefault()
  event.stopPropagation()
  const delta = event.key === "ArrowDown" ? 1 : -1
  const index = selected.value < 0 && delta < 0 ? items.length - 1 : (selected.value + delta + items.length) % items.length
  buttons[index]?.focus()
}

function onEscape(event) {
  if (event.key !== "Escape" || !visible.value || !garageOpen.value) return
  event.preventDefault()
  event.stopImmediatePropagation()
  if (!event.repeat && !garageSaving.value) closeGarage()
}

function onStudioUiNav(event) {
  const { name, value } = event.detail || {}
  if ((name !== "menu" && name !== "back") || !visible.value || !garageOpen.value) return
  event.preventDefault()
  event.stopImmediatePropagation()
  onStudioNavigation(name, value)
}

function onStudioNavigation(name, value) {
  if ((name === "menu" || name === "back") && value === 1 && visible.value && garageOpen.value && !garageSaving.value) {
    closeGarage()
  }
}

function scheduleGarage(delay, retries) {
  openTimer = setTimeout(async () => {
    if (!alive || !visible.value || pending.value || phase.value !== "idle") return
    const observed = lastStatusEvent
    const state = await command("open()")
    if (!alive || lastStatusEvent !== observed) return
    if (state === "idle" && retries > 0) {
      scheduleGarage(500, retries - 1)
    } else {
      updatePhase(!state || state === "idle" ? "unavailable" : state)
    }
  }, delay)
}

watch(visible, async value => {
  document.documentElement.classList.toggle("after-nine-main-active", value)
  if (value) document.documentElement.classList.remove("after-nine-starting")
  clearTimeout(openTimer)
  if (!value) {
    closeGarage()
    setGarageSwitching(false)
    if (route.name !== "menu") pending.value = false
    return
  }
  await nextTick()
  if (!alive || !visible.value) return
  selected.value = -1
  if (phase.value === "idle") scheduleGarage(0, 16)
}, { immediate: true })

onMounted(async () => {
  window.addEventListener("keydown", onEscape, true)
  window.addEventListener("keydown", onKey, true)
  window.addEventListener("ui_nav", onStudioUiNav, true)
  events.on("UINavigation", onStudioNavigation)
  events.on("AfterNineStartupStatus", onStatus)
  events.on("AfterNineGarageCarChanged", onGarageCarChanged)
  events.on("AfterNineNowPlaying", onNowPlaying)
  const observed = lastStatusEvent
  const observedTrack = lastTrackEvent
  const [state, title] = await Promise.all([
    command("getStatus()"),
    runRaw("extensions.afterNineMusic and extensions.afterNineMusic.getNowPlaying()"),
  ])
  if (alive && lastTrackEvent === observedTrack) onNowPlaying(title)
  if (lastStatusEvent === observed) updatePhase(state || "unavailable")
})

onBeforeUnmount(() => {
  alive = false
  window.removeEventListener("keydown", onEscape, true)
  window.removeEventListener("keydown", onKey, true)
  window.removeEventListener("ui_nav", onStudioUiNav, true)
  events.off("UINavigation", onStudioNavigation)
  if (garageOpen.value) command("setStudioPanelOpen(false)")
  clearTimeout(openTimer)
  clearTimeout(garageSwitchTimer)
  document.documentElement.classList.remove("after-nine-main-active")
  events.off("AfterNineStartupStatus", onStatus)
  events.off("AfterNineGarageCarChanged", onGarageCarChanged)
  events.off("AfterNineNowPlaying", onNowPlaying)
})
</script>

<style>
html.after-nine-main-active .mainmenu-container,
html.after-nine-main-active .app-infobar-wrapper {
  visibility: hidden;
}

.after-nine {
  --an-ink: #e8ebee;
  --an-key: #ffd270;
  position: fixed;
  z-index: 9800;
  inset: 0;
  display: grid;
  grid-template-rows: auto minmax(0, 1fr) auto;
  overflow: hidden;
  padding: clamp(24px, 5vh, 68px) clamp(22px, 5.2vw, 100px);
  color: var(--an-ink);
  font-family: "Overpass", Arial, sans-serif;
  background: #10161b;
  pointer-events: auto;
  user-select: none;
}

.after-nine-live { background: transparent; }

.after-nine-brand, .after-nine-actions, .after-nine-footer {
  position: relative;
  animation: after-nine-menu-in .34s ease both;
}

@keyframes after-nine-menu-in { from { opacity: 0; } to { opacity: 1; } }

.after-nine-scene {
  position: absolute;
  inset: 0;
  pointer-events: none;
  overflow: hidden;
  background: radial-gradient(ellipse at 68% 47%, #283741, #11181e 61%, #090c0f 90%);
}

.after-nine-brand > span {
  display: inline-block;
  color: var(--an-key);
  border-top: 2px solid currentColor;
  padding-top: 0.75em;
  font: 600 clamp(10px, 1vw, 15px)/1.1 Consolas, monospace;
  letter-spacing: .24em;
}

.after-nine-brand h1 {
  margin: .13em 0 0;
  font-size: clamp(52px, 7.7vw, 145px);
  font-weight: 900;
  line-height: .96;
  letter-spacing: -.08em;
  text-shadow: 0 0.045em .22em rgba(0, 0, 0, .35);
}

.after-nine-brand h1 span { color: var(--an-key); }
.after-nine-brand h1 .after-nine-plus {
  display: inline-block;
  margin-left: .1em;
  font-size: .56em;
  vertical-align: .28em;
}

.after-nine-actions {
  grid-area: 2 / 1;
  align-self: center;
  display: grid;
  width: clamp(170px, 22vw, 360px);
  padding: 18px 0;
}

.after-nine-actions-hidden { visibility: hidden; }

.after-nine button {
  color: inherit;
  border: 0;
  font-family: inherit;
  cursor: pointer;
}

.after-nine-actions button {
  display: flex;
  align-items: center;
  justify-content: space-between;
  min-height: clamp(34px, 6.6vh, 68px);
  border-bottom: 1px solid rgba(208, 221, 227, .18);
  padding: .35em .72em;
  background: rgba(15, 21, 25, .48);
  text-align: left;
  font-size: clamp(16px, 2vw, 30px);
  font-weight: 700;
  transition: background-color .17s ease, color .17s ease;
}

.after-nine-actions button > span:last-child {
  color: var(--an-key);
  font: 400 .72em/1 Consolas, monospace;
}

.after-nine-actions button:not(:disabled):hover {
  background: var(--an-key);
  color: #141615;
}

.after-nine-actions button:not(:disabled):hover > span:last-child { color: #141615; }
.after-nine .after-nine-studio-accent { color: var(--an-key); }
.after-nine-actions .after-nine-studio:not(:disabled):hover {
  color: var(--an-ink);
  background: #392e1c;
  box-shadow: inset 3px 0 var(--an-key);
}
.after-nine-actions .after-nine-studio:not(:disabled):hover > span:last-child { color: var(--an-key); }
.after-nine-actions button:focus-visible { outline: 1px solid var(--an-key); outline-offset: -2px; }
.after-nine button:disabled { cursor: wait; }

.after-nine-footer {
  grid-row: 3;
  display: flex;
  justify-content: space-between;
  gap: 1.25rem;
  align-items: center;
  min-height: 3.25em;
  border-top: 1px solid rgba(210, 221, 225, .25);
  padding-top: 1em;
  font: 500 clamp(10px, 1.08vw, 16px)/1.2 Consolas, monospace;
  letter-spacing: .11em;
  text-transform: uppercase;
}

.after-nine-footer p { margin: 0; }
.after-nine-footer .after-nine-car, .after-nine-footer .after-nine-status { margin-inline-start: auto; text-align: right; }
.after-nine-car { color: var(--an-key); }
.after-nine-music {
  display: flex;
  align-items: center;
  gap: .55em;
  min-width: 0;
  text-transform: none;
  letter-spacing: .04em;
}
.after-nine-music-icon { color: var(--an-key); font-size: 1.25em; }
.after-nine-track { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }

.garage-backdrop {
  z-index: 1;
  grid-area: 2 / 1;
  display: grid;
  grid-template-rows: minmax(0, 1fr);
  justify-items: start;
  align-items: start;
  min-height: 0;
  margin-block: clamp(8px, 2vh, 26px);
}
.garage-panel {
  box-sizing: border-box;
  display: grid;
  grid-template-rows: auto minmax(0, 1fr) auto;
  gap: .75rem;
  width: min(100%, clamp(32rem, 43vw, 56rem));
  height: min(100%, 46rem);
  min-height: 0;
  padding: clamp(10px, 2vh, 24px);
  border: 1px solid #485058;
  background: #11171c;
  color: var(--an-ink);
}
.garage-catalogue-tools { display: flex; flex-wrap: wrap; align-items: center; gap: .45rem; }
.garage-search { flex: 1 1 12rem; min-width: 0; padding: .5rem; border: 1px solid #485058; background: #202a31; color: inherit; }
.garage-catalogue { padding-bottom: .25rem; }
.garage-catalogue h3 { margin: .7rem 0 .35rem; font-size: .95em; color: var(--an-key); }
.garage-vehicle-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 8.5rem), 1fr)); gap: .45rem; }
.garage-vehicle-card {
  display: grid;
  grid-template-rows: auto 1fr;
  gap: .35rem;
  min-width: 0;
  min-height: 3rem;
  padding: .25rem;
  background: #202a31;
  border: 1px solid #485058 !important;
  text-align: left;
  line-height: 1.15;
}
.garage-vehicle-card[aria-pressed="true"], .garage-vehicle-card:focus-visible { border-color: var(--an-key) !important; color: var(--an-key); }
.garage-vehicle-card img { width: 100%; aspect-ratio: 16 / 9; object-fit: cover; background: #151d23; }
.garage-vehicle-card span { padding: .1rem .25rem .25rem; overflow-wrap: anywhere; }
.garage-vehicle-card small { color: #b7c1c9; }
.garage-heading {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1rem;
}
.garage-heading h2 { margin: 0; font-size: clamp(1.6rem, 3vw, 2.5rem); }
.garage-wordmark { font-weight: 900; letter-spacing: -.08em; }
.garage-wordmark-plus { margin-inline-start: .12em; font-size: .64em; vertical-align: .24em; }
.garage-form {
  display: grid;
  grid-template-rows: auto minmax(0, 1fr);
  gap: .75rem;
  min-height: 0;
}
.garage-content {
  min-height: 0;
  overflow: auto;
  overscroll-behavior: contain;
  scrollbar-gutter: stable;
}
.garage-form .garage-showroom { gap: 0; padding: 0 clamp(.85rem, 2vw, 1.5rem); }
.garage-showroom-group {
  display: grid;
  gap: .65rem;
  padding-block: 1rem;
}
.garage-showroom-group + .garage-showroom-group {
  border-top: 1px solid #39434c;
}
.garage-showroom-group h3 { margin: 0; color: var(--an-key); font-size: 1rem; }
.garage-switch { position: relative; display: inline-flex; cursor: pointer; }
.garage-switch input {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  margin: 0;
  opacity: 0;
  cursor: pointer;
}
.garage-switch-track {
  display: block;
  width: 2rem;
  height: 1.15rem;
  border-radius: 1rem;
  background: #4a535e;
  pointer-events: none;
}
.garage-switch-track::before {
  content: "";
  display: block;
  width: .9rem;
  height: .9rem;
  margin: .125rem;
  border-radius: 50%;
  background: var(--an-ink);
}
.garage-switch input:checked + .garage-switch-track { background: var(--an-key); }
.garage-switch input:checked + .garage-switch-track::before { transform: translateX(.85rem); background: #533500; }
.garage-switch input:focus-visible + .garage-switch-track { outline: 2px solid white; outline-offset: 3px; }
.garage-tabs { display: flex; flex-wrap: wrap; gap: .4rem; }
.garage-tabs .garage-button[aria-pressed="true"] { border-color: var(--an-key) !important; color: var(--an-key); }
.garage-paint-default[aria-pressed="true"] { border-color: var(--an-key) !important; color: var(--an-key); }
.garage-form fieldset { display: grid; gap: .5rem; border: 1px solid #485058; padding: .65rem .85rem; min-width: 0; }
.garage-form legend { color: var(--an-key); padding: 0 .4rem; font-weight: 700; }
.garage-form label { display: flex; align-items: center; justify-content: space-between; gap: .65rem; }
.garage-form .garage-paint { gap: 0; padding: 0 clamp(.85rem, 2vw, 1.5rem); }
.garage-paint-section { display: grid; gap: .8rem; padding-block: 1.05rem; }
.garage-paint-section + .garage-paint-section { border-top: 1px solid #39434c; }
.garage-paint-section h3 { margin: 0; color: var(--an-key); font-size: 1rem; }
.garage-paint-row { display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: .7rem; }
.garage-paint-palette {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(2rem, 1fr));
  gap: .45rem;
}
.garage-paint-palette .garage-swatch { width: 100%; padding: 0; }
.garage-form .garage-paint-hex { justify-self: start; gap: .9rem; }
.garage-form input { accent-color: var(--an-key); }
.garage-material { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 12rem), 1fr)); gap: .6rem 1rem; }
.garage-material label { display: grid; gap: .25rem; }
.garage-material input { width: 100%; }
.garage-form input[type="text"] { width: 9ch; padding: .3rem .45rem; color: inherit; background: #202a31; border: 1px solid #66717b; }
.garage-choices { display: flex; flex-wrap: wrap; gap: .4rem; }
.garage-choices + .garage-choices { padding-top: .5rem; border-top: 1px solid #39434c; }
.garage-choices label { justify-content: flex-start; padding: .3rem .55rem; background: #202a31; border: 1px solid #485058; overflow-wrap: anywhere; }
.garage-choices label:has(input:checked) { border-color: var(--an-key); }
.garage-choices input { flex: 0 0 auto; margin: 0; }
.garage-track-list {
  max-height: min(38vh, 20rem);
  overflow: auto;
  overscroll-behavior: contain;
  scrollbar-gutter: stable;
  border: 1px solid #485058;
  background: #192228;
}
.garage-track-list label {
  justify-content: flex-start;
  min-height: 2.4rem;
  box-sizing: border-box;
  padding: .5rem .75rem;
  cursor: pointer;
}
.garage-track-list label + label { border-top: 1px solid #39434c; }
.garage-track-list input { flex: 0 0 auto; margin: 0; }
.garage-track-list span { min-width: 0; overflow-wrap: anywhere; }
.garage-track-list label:hover, .garage-track-list label:focus-within { background: #25313a; }
.garage-track-list label:has(input:checked) {
  color: var(--an-key);
  background: #293138;
  box-shadow: inset 3px 0 var(--an-key);
}
.garage-ambience { border-top: 1px solid #39434c; padding-top: .8rem; margin-top: .3rem; }
.garage-draw { justify-self: start; }
.garage-note { margin: 0; font-size: .88em; color: #b7c1c9; }
.garage-note code { overflow-wrap: anywhere; }
.garage-button { padding: .48rem .85rem; border: 1px solid #8e98a1 !important; color: var(--an-ink); background: #202a31; font: inherit; font-weight: 700; }
.garage-swatch { width: 2rem; min-height: 2rem; background: var(--paint); }
.garage-swatch[aria-pressed="true"] { outline: 2px solid var(--an-key); outline-offset: -3px; }
.after-nine .garage-save { justify-self: end; color: #10161b; background: var(--an-key); }
.garage-button:focus-visible { outline: 2px solid white; outline-offset: 3px; }
.garage-footer {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  align-items: center;
  gap: .65rem;
  height: 2.5rem;
  border-top: 1px solid #39434c;
  padding-top: .55rem;
}
.garage-message { margin: 0; max-height: 100%; overflow: auto; font-size: .88em; overflow-wrap: anywhere; }

@media (max-height: 480px) {
  .after-nine { padding-block: 14px; }
  .after-nine-brand h1 { font-size: clamp(40px, 7vw, 64px); }
  .after-nine-actions { padding: 7px 0; }
  .after-nine-actions button { min-height: 30px; }
  .garage-panel { padding: .5rem; gap: .4rem; }
  .garage-form { gap: .4rem; }
}

@media (prefers-reduced-motion: reduce) {
  .after-nine-brand, .after-nine-actions, .after-nine-footer { animation: none; }
  .after-nine-actions button { transition: none; }
}
</style>
