<template>
  <Teleport to="body">
    <main
      v-if="visible"
      class="after-nine"
      :class="{ 'after-nine-live': phase === 'ready' }"
      aria-label="AfterNine DEMO"
      @keydown="onKey"
    >
      <div v-if="phase !== 'ready'" class="after-nine-scene" aria-hidden="true"></div>
      <header class="after-nine-brand">
        <span>BEAMNG.DRIVE</span>
        <h1>After<span>Nine</span> <span class="after-nine-demo">DEMO</span></h1>
      </header>

      <nav class="after-nine-actions" aria-label="Main menu">
        <button
          v-for="(item, index) in items"
          :key="item.title"
          :ref="node => { buttons[index] = node }"
          type="button"
          :class="{ 'after-nine-selected': selected === index }"
          :disabled="pending"
          @mouseenter="select(index)"
          @focus="select(index)"
          @click="activate(item)"
        >
          <span>{{ item.title }}</span>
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
import { runRaw } from "@/bridge/libs/Lua.js"
import { SysInfo } from "@/services"

const items = [
  { title: "Freeroam", route: "menu.freeroamLevels" },
  { title: "Career", route: "career.profiles" },
  { title: "Mods", route: "menu.mods.local" },
  { title: "Settings", route: "options" },
  { title: "More", route: "menu.others" },
  { title: "Quit" },
]
const { events } = useBridge()
const route = useRoute()
const phase = ref("idle")
const selected = ref(0)
const vehicleLabel = ref("")
const nowPlaying = ref("")
const pending = ref(false)
const buttons = []
let openTimer
let alive = true
let lastStatusEvent = 0
let lastTrackEvent = 0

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

function onNowPlaying(title) {
  lastTrackEvent += 1
  nowPlaying.value = typeof title === "string" ? title : ""
}

function select(index) {
  selected.value = index
}

async function activate(item) {
  if (pending.value) return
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

function onKey(event) {
  if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return
  event.preventDefault()
  event.stopPropagation()
  const delta = event.key === "ArrowDown" ? 1 : -1
  buttons[(selected.value + delta + items.length) % items.length]?.focus()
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
    if (route.name !== "menu") pending.value = false
    return
  }
  await nextTick()
  if (!alive || !visible.value) return
  buttons[selected.value]?.focus({ preventScroll: true })
  if (phase.value === "idle") scheduleGarage(0, 16)
}, { immediate: true })

onMounted(async () => {
  events.on("AfterNineStartupStatus", onStatus)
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
  clearTimeout(openTimer)
  document.documentElement.classList.remove("after-nine-main-active")
  events.off("AfterNineStartupStatus", onStatus)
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
  grid-template-rows: auto 1fr auto;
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
.after-nine-brand h1 .after-nine-demo {
  display: inline-block;
  margin-inline-start: .65em;
  padding: .32em .45em .28em;
  border: 1px solid currentColor;
  border-radius: 2px;
  font: 700 clamp(12px, 1.65vw, 25px)/1 Consolas, monospace;
  letter-spacing: .12em;
  text-shadow: none;
  vertical-align: middle;
}

.after-nine-actions {
  align-self: center;
  display: grid;
  width: clamp(170px, 22vw, 360px);
  padding: 18px 0;
}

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

.after-nine-actions button span:last-child {
  color: var(--an-key);
  font: 400 .72em/1 Consolas, monospace;
}

.after-nine-actions button.after-nine-selected,
.after-nine-actions button:focus-visible {
  background: var(--an-key);
  color: #141615;
  outline: 0;
}

.after-nine-actions button.after-nine-selected span:last-child,
.after-nine-actions button:focus-visible span:last-child { color: #141615; }
.after-nine button:disabled { cursor: wait; }

.after-nine-footer {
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

@media (max-height: 480px) {
  .after-nine { padding-block: 14px; }
  .after-nine-brand h1 { font-size: clamp(40px, 7vw, 64px); }
  .after-nine-actions { padding: 7px 0; }
  .after-nine-actions button { min-height: 30px; }
}

@media (prefers-reduced-motion: reduce) {
  .after-nine-brand, .after-nine-actions, .after-nine-footer { animation: none; }
  .after-nine-actions button { transition: none; }
}
</style>
