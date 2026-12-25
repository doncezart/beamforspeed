<template>
  <div ref="host" class="beam-for-speed-host"></div>
</template>

<script setup>
// The same display as an app for a layout. Normally not needed: /ui/ui-vue/mods/beamforspeed/index.js brings it up by itself, and then this one stays empty.
import { ref, onMounted, onBeforeUnmount } from "vue"
import { useBridge } from "@/bridge"
import { useEvents } from "@/services/events"
import "/ui/modules/apps/BeamForSpeedStyle/style.js"
import "/ui/modules/apps/BeamForSpeedHud/hud.js"

const { units } = useBridge()
const events = useEvents()
const host = ref(null)
let hud = null

const setUnits = () => { try { hud?.units(units.speed(1).unit === "mph" ? "imperial" : "metric") } catch (e) { /* stays metric */ } }

onMounted(() => {
  if (window.BeamForSpeedHudOnScreen) return
  hud = window.BeamForSpeedHud.create(host.value, { fonts: "/ui/common/" })
  setUnits()
})
onBeforeUnmount(() => { hud?.destroy(); hud = null })

events.on("BeamForSpeedHud", data => { if (data && data.key) hud?.key(data.key); hud?.feed(data) })
events.on("BeamForSpeedPose", data => hud?.pose(data))
events.on("SettingsChanged", () => setTimeout(setUnits, 0))
</script>

<style scoped>
.beam-for-speed-host {
  position: relative;
  width: 100%;
  height: 100%;
  pointer-events: none;
}
</style>
