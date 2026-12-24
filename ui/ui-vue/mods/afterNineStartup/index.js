import { useBridge } from "@/bridge"
import { runRaw } from "@/bridge/libs/Lua.js"
import "./showroom.css"

const className = "after-nine-showroom"
const eventName = "AfterNineStartupStatus"
let generation = 0

function updateShowroom(state) {
  generation += 1
  document.documentElement.classList.toggle(className, state === "ready")
}

export async function onLoad() {
  useBridge().events.on(eventName, updateShowroom)
  const observed = ++generation
  const state = await runRaw("extensions.afterNineStartup and extensions.afterNineStartup.getStatus()")
  if (observed === generation) updateShowroom(state)
}

export function onUnload() {
  useBridge().events.off(eventName, updateShowroom)
  updateShowroom(undefined)
}
