<template>
  <!-- the page itself is plain DOM (ui/modules/apps/BeamForSpeedGarage/garage.js); here it gets the keys, the gamepad and the answers of the game.
       All names in one line: then the game tells us about letting go and about the sticks too -->
  <div
    ref="host"
    class="bfs-garage"
    tabindex="0"
    v-bng-scoped-nav="{ scopeId: 'beamforspeed-garage', handlesOwnFocus: true, canDeactivate: stay }"
    v-bng-on-ui-nav:focus_u,focus_d,focus_l,focus_r,focus_lr,focus_ud,ok,back,menu,tab_l,tab_r,subtab_l,subtab_r,action_2,action_3,rotate_h_cam,rotate_v_cam="on"
  ></div>
</template>

<script setup>
import { ref, watch, onMounted, onUnmounted } from "vue"
import "/ui/modules/apps/BeamForSpeedStyle/style.js"
import "/ui/modules/apps/BeamForSpeedGarage/garage.js"
import { vBngOnUiNav, vBngScopedNav } from "@/common/directives"
import { useBridge } from "@/bridge"
import useControls from "@/services/controls"

const host = ref()
const { api, events } = useBridge()
let garage = null, stop = null, timer = null, told = false
const SOUNDS = { move: "event:>UI>Main>Hover", ok: "event:>UI>Main>Click_Tonal_01", back: "event:>UI>Main>Back", no: "event:>UI>Main>Back" }

const word = v => (typeof v === "number" ? (Number.isFinite(v) ? String(v) : "0") : typeof v === "boolean" ? String(v) : v === undefined || v === null ? "nil" : JSON.stringify(String(v)))
const send = (name, ...values) => api.engineLua(`if beamforspeed_tuning then beamforspeed_tuning.${name}(${values.map(word).join(",")}) end`)
const feed = data => {
  told = true
  if (!garage || !data) return
  if (data.kind !== "key") return garage.feed(data)
  send("heard") // Escape: the game keeps it for itself, tuning.lua hands it to us
  garage.nav(data.name, 1)
}
const on = e => { if (garage && e && e.detail) garage.nav(e.detail.name, Number(e.detail.value)); return false } // false: nobody else gets it
// the game sends the keys to whatever has the focus. Right after the page opens, or after a click beside it, that is not us
const stray = e => { if (host.value && !host.value.contains(e.target) && garage && e.detail && garage.nav(e.detail.name, Number(e.detail.value))) { e.preventDefault(); e.stopImmediatePropagation() } }
const hold = () => { if (host.value && !host.value.contains(document.activeElement)) host.value.focus({ preventScroll: true }) }
const stay = () => { if (garage) garage.nav("back", 1); return false } // one step back in our page, not out of it

onMounted(() => {
  garage = window.BeamForSpeedGarage.create(host.value, { fonts: "/ui/common/", send, sound: name => { if (SOUNDS[name]) api.engineLua(`Engine.Audio.playOnce("AudioGui", "${SOUNDS[name]}")`) } })
  events.on("BeamForSpeedGarage", feed)
  try {
    const controls = useControls()
    stop = watch(() => controls.isControllerUsed, yes => garage && garage.pad(!!yes), { immediate: true })
  } catch (e) { /* then the names of the keys are shown */ }
  window.addEventListener("ui_nav", stray, true)
  hold()
  timer = setInterval(() => { hold(); if (!told) send("ready") }, 250) // until Lua answers: one lost message must not cost the visit
  send("ready")
})

onUnmounted(() => {
  events.off("BeamForSpeedGarage", feed)
  window.removeEventListener("ui_nav", stray, true)
  clearInterval(timer)
  if (stop) stop()
  if (garage) garage.destroy()
  garage = null
  send("gone")
})
</script>

<style scoped>
.bfs-garage { position: fixed; inset: 0; pointer-events: all; outline: none; }
.bfs-garage::before { display: none !important; }
</style>
