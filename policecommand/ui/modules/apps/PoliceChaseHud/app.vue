<template>
  <div ref="host" class="police-chase-host"></div>
</template>

<script setup>
// The same display as an app for a layout. Normally not needed: /ui/ui-vue/mods/policecommand/index.js brings it up by itself, and then this one stays empty.
import { ref, onMounted, onBeforeUnmount } from "vue"
import { useBridge } from "@/bridge"
import { useEvents, useStreams } from "@/services/events"
import "/ui/modules/apps/BeamForSpeedStyle/style.js"
import "/ui/modules/apps/PoliceChaseHud/hud.js"

const { units } = useBridge()
const events = useEvents()
const host = ref(null)
let hud = null

const setUnits = () => { try { hud?.units(units.speed(1).unit === "mph" ? "imperial" : "metric") } catch (e) { /* stays km/h */ } }

onMounted(() => {
  if (window.PoliceChaseHudOnScreen) return
  hud = window.PoliceChaseHud.create(host.value, { fonts: "/ui/common/" })
  setUnits()
})
onBeforeUnmount(() => { hud?.destroy(); hud = null })

events.on("PoliceChaseHud", data => hud?.feed(data))
events.on("BeamForSpeedHud", data => hud?.car(data))
events.on("BeamForSpeedPose", data => hud?.pose(data))
events.on("PoliceChaseRoads", list => hud?.roads(list))
events.on("SettingsChanged", () => setTimeout(setUnits, 0))
useStreams(["engineInfo", "electrics"], data => hud?.streams(data))
</script>

<style scoped>
.police-chase-host {
  position: relative;
  width: 100%;
  height: 100%;
  pointer-events: none;
}
</style>
