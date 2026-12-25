<template>
  <!-- everything has its place from the start; what depends on the game only fades in when it has answered -->
  <div class="bfs-pause bf">
    <div class="bf-logo"><b>Beam for</b><strong>Speed</strong></div>
    <div class="run" :class="{ here: run }">
      <h2 class="bf-title">{{ free ? "Freeplay" : "Career" }}<span v-if="run && !free" class="bf-tag">Beta</span></h2>
      <p>{{ facts }}</p>
      <div v-if="run && !free" class="bf-cash">${{ Math.floor(run.money || 0).toLocaleString("en-US") }}</div>
      <div v-else-if="run && run.unit === 'points'" class="bf-cash">{{ Math.floor(run.money || 0).toLocaleString("en-US") }} pts</div>
      <p v-if="run" class="rules"><b>{{ RULES[run.rules].name }}.</b> {{ RULES[run.rules].text }}</p>
    </div>
    <div class="buttons">
      <template v-if="free">
        <BngButton :accent="ACCENTS.secondary" @click="career('changeCar()')">Change car</BngButton>
        <BngButton :accent="ACCENTS.secondary" @click="change">Change rules to {{ RULES[other].name }}</BngButton>
      </template>
      <BngButton :accent="ACCENTS.secondary" :disabled="leaving || !run" @click="leave">{{ free || !run ? "Back to the main menu" : "Save and go to the main menu" }}</BngButton>
    </div>
    <p>{{ said || (free ? "A running chase ends." : "A running chase or job ends.") }}</p>
  </div>
</template>

<script setup>
import { ref, computed, onMounted } from "vue"
import { ACCENTS, BngButton } from "@/common/components/base"
import { career, dress } from "./career.js"

dress()
const RULES = {
  arcade: { name: "Arcade", text: "Everything is allowed." },
  realistic: { name: "Realistic", text: "No resets, no teleports, no taking cars." },
}
const run = ref(null)
const leaving = ref(false)
const said = ref("")
const free = computed(() => !!run.value && run.value.mode === "freeplay")
const other = computed(() => (run.value && run.value.rules === "arcade" ? "realistic" : "arcade"))
const facts = computed(() => (run.value ? [run.value.map, run.value.time, free.value ? "" : `highest heat ${run.value.heat}`].filter(Boolean).join(", ") : "\u00a0"))
async function ask() {
  const r = await career("getRun()")
  run.value = r ? { ...r, rules: RULES[r.rules] ? r.rules : "arcade" } : null
}
onMounted(ask)
async function change() {
  const want = other.value, r = await career(`setRules("${want}")`)
  said.value = !r ? "The rules could not be changed." : r.now ? `${RULES[want].name} rules count from now on.` : `${RULES[want].name} rules count from the next start on.`
  ask()
}
async function leave() {
  if (leaving.value) return
  leaving.value = true
  if (await career("leave()", 20) !== true) leaving.value = false
}
</script>

<style scoped>
.bfs-pause { --u: .0625rem; padding: 1.5rem; }
.bfs-pause .bf-logo { font-size: 2.75rem; margin-left: -.2rem; }
.run { margin: 2rem 0; min-height: 9rem; opacity: 0; transform: translateY(.4rem); transition: opacity var(--move) ease-out, transform var(--move) var(--ease); }
.run.here { opacity: 1; transform: none; }
.bf-title { display: flex; align-items: center; gap: .75rem; }
.bfs-pause .bf-cash { font-size: var(--t-big); line-height: 1; margin: 1.25rem 0; }
.rules { margin-top: 1.25rem; }
p { color: var(--soft); margin: .25rem 0 0; }
p b { font-weight: inherit; color: var(--ink); }
.buttons { display: grid; gap: .5rem; margin-bottom: 1rem; }
.buttons :deep(.bng-button) { width: 100%; max-width: none; min-height: 3.25rem; margin: 0; padding: 0 1.25rem; align-items: center; font: 400 var(--t-body)/1.3 var(--text) !important; color: var(--ink);
  --bng-bg-enabled: rgba(244,246,248,.08); --bng-bg-hover: rgba(255,122,47,.42); --bng-bg-active: rgba(255,122,47,.60); --bng-bg-focus: rgba(255,122,47,.42); --bng-bg-border-width: 0; --bng-bg-border-radius: var(--r-control);
  --bng-button-text-hover-color: var(--ink); --bng-button-text-active-color: var(--ink); --bng-button-text-focus-color: var(--ink); }
.buttons :deep(.bng-button:hover), .buttons :deep(.bng-button.focus-visible) { color: var(--ink); box-shadow: var(--lit-edge); }
.buttons :deep(.bng-button:disabled) { color: var(--ink); }
@media (prefers-reduced-motion: reduce) { .run { transition: none; } }
</style>
