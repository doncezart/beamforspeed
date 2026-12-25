<template>
  <!-- in the slot of the game this is a small button at the top left. If the rows of big buttons are found, it becomes one more row there -->
  <Teleport v-if="shown" :to="row" :disabled="!row">
    <div class="bfs-tile bf" :class="{ wide: row }" bng-nav-item tabindex="0" v-bng-sound-class="'bng_main_primary'" @click="open">
      <div class="art"></div>
      <div class="bf-logo"><b>Beam for</b><strong>Speed</strong></div>
      <p v-if="row">Outrun the police, earn money, build your car</p>
      <span v-if="row" class="go" v-html="icon('right')"></span>
    </div>
  </Teleport>
</template>

<script>
const modInfo = {
  uiSlots: ["mainmenu.top"],
}
</script>

<script setup>
import { ref, watch, nextTick, onMounted, onUnmounted } from "vue"
import { useRoute } from "vue-router"
import { vBngSoundClass } from "@/common/directives"
import { SCREEN, career, go, dress, icon } from "./career.js"

dress()
const route = useRoute()
const shown = ref(false)
const row = ref(null)
let timer = null, quick = 0, asks = 0

// The rows of the game's menu, or null when the page looks different from what we know: then we stay in our slot
function findRow() {
  const all = document.querySelectorAll(".mainmenu-container .stage > .primary")
  const one = all.length === 1 && all[0].querySelector(":scope > .row .mainmenu-button") ? all[0] : null
  return one
}

function look() {
  const here = route.name === "menu"
  const ready = window.BeamForSpeedMenuReady === true
  const found = here && ready ? findRow() : null
  if (row.value !== found) row.value = found
  shown.value = here && ready
}

function ask() {
  look()
  if (shown.value && asks < 10) { // back from a game: on to the title screen as soon as the map is gone. After ten seconds nobody expects that any more
    asks++
    career("wants()").then(yes => { if (yes === true && route.name === "menu") go(SCREEN) })
  }
}

// once per second: the menu can be drawn again under us, for example after a change in the options
// right after the menu comes up we look more often, so our row is there with the others and does not push them down later
function soon() { cancelAnimationFrame(quick); let n = 0; const next = () => { look(); if (!row.value && ++n < 60) quick = requestAnimationFrame(next) }; next() }
onMounted(() => { soon(); ask(); timer = setInterval(ask, 1000) })
onUnmounted(() => { clearInterval(timer); cancelAnimationFrame(quick) })
watch(() => route.name, () => { asks = 0; shown.value = false; nextTick(() => { soon(); ask() }) })

const open = () => go(SCREEN)
</script>

<style scoped>
.bfs-tile { --u: calc(var(--ui-rem, 16px) / 16); position: relative; overflow: hidden; display: flex; align-items: center; height: calc(72 * var(--u)); padding: 0 calc(24 * var(--u)); border-radius: var(--r-control); background: var(--page); cursor: pointer; pointer-events: all; }
.art { position: absolute; inset: 0; background: linear-gradient(90deg, rgba(8, 10, 13, .84), rgba(8, 10, 13, 0) 60%), url("/ui/modules/apps/BeamForSpeedStyle/pictures/title.jpg") center 56% / cover no-repeat; } 
.bfs-tile::after { content: ""; position: absolute; inset: 0; border-radius: inherit; background: radial-gradient(ellipse 60% 120% at 20% 110%, rgba(255,122,47,.60), rgba(255,122,47,0) 100%); box-shadow: inset 0 calc(-3 * var(--u)) 0 0 var(--accent); opacity: 0; transition: opacity var(--move) ease-out; pointer-events: none; }
.bfs-tile:hover::after, .bfs-tile.focus-visible::after { opacity: 1; }
.bfs-tile .bf-logo { position: relative; font-size: calc(30 * var(--u)); }
.bfs-tile p { position: relative; margin: 0 0 0 calc(48 * var(--u)); }
.bfs-tile.wide { height: calc(112 * var(--u)); padding: 0 calc(32 * var(--u)); }
.bfs-tile.wide .bf-logo { font-size: calc(44 * var(--u)); }
.go { position: relative; margin-left: auto; font-size: calc(24 * var(--u)); }
@media (prefers-reduced-motion: reduce) { .bfs-tile::after { transition: none; } }
</style>
