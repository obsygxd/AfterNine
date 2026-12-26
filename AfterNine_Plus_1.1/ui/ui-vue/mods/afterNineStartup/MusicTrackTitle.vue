<template>
  <strong ref="viewport" class="music-track-title" :title="title">
    <span ref="label" :class="{ 'music-track-title-moving': overflow > 0 }"
      :style="{ '--title-shift': -overflow + 'px', '--title-duration': Math.max(4, overflow / 32 + 2) + 's' }">
      {{ title }}
    </span>
  </strong>
</template>

<script setup>
import { onBeforeUnmount, onMounted, ref } from "vue"

defineProps({ title: { type: String, required: true } })

const viewport = ref(null)
const label = ref(null)
const overflow = ref(0)
let observer

function measureTitle() {
  if (!viewport.value || !label.value) return
  overflow.value = Math.max(0, label.value.scrollWidth - viewport.value.clientWidth)
}

onMounted(() => {
  observer = new ResizeObserver(measureTitle)
  observer.observe(viewport.value)
  observer.observe(label.value)
  measureTitle()
})

onBeforeUnmount(() => observer?.disconnect())
</script>

<style scoped>
.music-track-title {
  flex: 1 1 0;
  min-width: 0;
  overflow: hidden;
  white-space: nowrap;
}
.music-track-title span { display: block; width: max-content; }
.music-track-title-moving {
  animation: music-track-scroll var(--title-duration) linear infinite alternate;
}
@keyframes music-track-scroll {
  0%, 15% { transform: translateX(0); }
  85%, 100% { transform: translateX(var(--title-shift)); }
}
@media (prefers-reduced-motion: reduce) {
  .music-track-title span { width: auto; overflow: hidden; text-overflow: ellipsis; animation: none; }
}
</style>
