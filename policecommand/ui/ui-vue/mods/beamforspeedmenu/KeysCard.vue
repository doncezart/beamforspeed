<template>
  <div class="bfs-keys bf">
    <h2 class="bf-title">Keys</h2>
    <div v-for="row in rows" :key="row[1]"><kbd class="bf-key">{{ row[0] }}</kbd><span>{{ row[1] }}</span></div>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from "vue"
import { career, dress } from "./career.js"

dress()
const keys = ref({}) // the usual keys stand there at once; what the player has changed replaces them, nothing moves
const rows = computed(() => {
  const k = keys.value
  return [
    [k.power || "y", "Use your power"],
    [k.nextPower || "u", "Next power"],
    [k.nitrous || "g", "Hold: nitrous"],
    [k.action || "t", "Hold: refuel, repair, respray, accept a job"],
    [k.action || "t", "Tap: the way to gas or a garage"],
    [k.window || "k", "Settings"],
  ]
})
onMounted(async () => {
  const run = await career("getRun()")
  if (run && run.keys) keys.value = run.keys
})
</script>

<style scoped>
.bfs-keys { --u: .0625rem; padding: 1.5rem; display: grid; gap: .75rem; }
.bfs-keys .bf-title { margin-bottom: .75rem; }
.bfs-keys div { display: grid; grid-template-columns: 3.5rem 1fr; align-items: center; }
.bfs-keys .bf-key { justify-self: start; height: 2rem; min-width: 2rem; font-size: 1rem; }
</style>
