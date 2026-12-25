<template>
  <!-- the options of the mod, always in the pause menu, also when no game of ours runs -->
  <div class="bfs-options bf">
    <h2 class="bf-title">Options</h2>
    <BngSwitch :model-value="debug" :disabled="!known" @value-changed="set">Debug: show the Police Command window and its menu entry</BngSwitch>
    <p>For testing. It starts and steers police cars by hand. You do not need it to play.</p>
  </div>
</template>

<script setup>
import { ref, onMounted } from "vue"
import { BngSwitch } from "@/common/components/base"
import { career, dress } from "./career.js"

dress()
const debug = ref(false)
const known = ref(false) // no switch before the game has said how it stands
onMounted(async () => {
  const now = await career("debug()")
  if (now === null) return
  debug.value = now === true
  known.value = true
})
async function set(yes) {
  const now = await career(`setDebug(${yes ? "true" : "false"})`)
  debug.value = now === null ? !yes : now === true
}
</script>

<style scoped>
.bfs-options { --u: .0625rem; padding: 1.5rem; }
.bfs-options :deep(.bng-switch.with-label) { width: 100%; margin-top: 1.5rem; padding: .875rem 1rem; align-items: center; border: 0; border-radius: var(--r-control); background: rgba(244,246,248,.08); --bng-switch-toggle-size: 1.25rem; }
.bfs-options :deep(.bng-switch-label) { padding-left: .875rem; color: inherit; }
.bfs-options :deep(.bng-switch-toggle) { background: var(--ghost); }
.bfs-options :deep(.bng-switch-toggle.is-checked) { background: var(--accent); }
.bfs-options :deep(.bng-switch-toggle.is-checked)::after { background: var(--on-accent); }
.bfs-options :deep(.bng-switch:hover), .bfs-options :deep(.bng-switch.focus-visible) { background: var(--lit); box-shadow: var(--lit-edge); color: var(--ink); }
p { margin: 1rem 0 0; color: var(--soft); }
</style>
