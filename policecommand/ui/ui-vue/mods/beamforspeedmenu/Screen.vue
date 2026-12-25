<template>
  <!-- the page itself is plain DOM (menu.js) and marks its own buttons; here it gets the keys and the answers of the game -->
  <div
    ref="host"
    class="bfs-title"
    tabindex="0"
    v-bng-scoped-nav="{ scopeId: 'beamforspeed-title', handlesOwnFocus: true, canDeactivate: stay }"
    v-bng-on-ui-nav:focus_u="() => nav('up')"
    v-bng-on-ui-nav:focus_d="() => nav('down')"
    v-bng-on-ui-nav:focus_l="() => nav('left')"
    v-bng-on-ui-nav:focus_r="() => nav('right')"
    v-bng-on-ui-nav:ok="() => nav('ok')"
    v-bng-on-ui-nav:back,menu="() => nav('back')"
  ></div>
</template>

<script setup>
import { ref, onMounted, onUnmounted } from "vue"
import { vBngOnUiNav, vBngScopedNav } from "@/common/directives"
import { career, text, go } from "./career.js"
import "/ui/modules/apps/BeamForSpeedStyle/style.js"
import "/ui/modules/apps/BeamForSpeedDeck/deck.js"
import "./scenes.js"
import "./menu.js"
import { useBridge } from "@/bridge"

const host = ref()
let menu = null
const SOUNDS = { focus: "event:>UI>Main>Hover", press: "event:>UI>Main>Click_Tonal_01", open: null, back: "event:>UI>Main>Back" }

const nav = (command, from) => { if (menu) menu.nav(command, from) }
const blur = () => { if (menu) menu.blur() }
const stay = () => { nav("back", "scope"); return false } // back goes one of our pages back, not out of the scope. The same press also comes as "back" above

onMounted(async () => {
  menu = window.BeamForSpeedMenu.create(host.value, {
    freeplay: choice => career(`freeplay(${text(choice)})`, 60),
    cars: from => career(`cars(${Number(from) || 1})`, 30),
    remove: slot => career(`remove(${text(slot)})`),
    typing: yes => { try { useBridge().lua.setCEFTyping(yes) } catch (e) { /* then the keys of the game still work while one types */ } },
    play: (slot, map, car) => career(`play(${text(slot)}, ${text(map)}, ${text(car)})`, 60),
    newGame: (slot, map, car, sure) => career(`newGame(${text(slot)}, ${text(map)}, ${text(car)}, ${sure ? "true" : "false"})`, 60),
    close: async () => { await career("gone(true)", 2); go("menu") },
    sound: name => { const s = SOUNDS[name]; if (s) useBridge().api.engineLua(`Engine.Audio.playOnce("AudioGui", "${s}")`) },
  })
  career("shown()")
  useBridge().events.on("CEFTypingLostFocus", blur)
  let state = await career("state()", 30) // the first look at all maps takes the game a moment
  for (let i = 0; menu && state && state.wait && i < 200; i++) { // the game is still reading its cars
    await new Promise(ok => setTimeout(ok, 300))
    state = await career("state()", 30)
  }
  if (menu) menu.setState(state)
})

onUnmounted(() => {
  career("gone()")
  useBridge().events.off("CEFTypingLostFocus", blur)
  if (menu) menu.destroy()
  menu = null
})
</script>

<style scoped>
.bfs-title { position: fixed; inset: 0; pointer-events: all; outline: none; background: #07080a; }
.bfs-title::before { display: none !important; }
</style>
