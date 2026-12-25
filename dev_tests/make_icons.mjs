// The icons of the readme, taken from the icon set of the mod: node dev_tests/make_icons.mjs
import { readFileSync, writeFileSync, mkdirSync } from "node:fs"
const root = new URL("../", import.meta.url)
const style = readFileSync(new URL("policecommand/ui/modules/apps/BeamForSpeedStyle/style.js", root), "utf8")
const body = style.match(/const ICON = (\{[\s\S]*?\n  \})/)[1]
const ICON = new Function("return " + body)()
const names = ["police", "heat", "search", "car", "race", "nitro", "garage", "event", "radio"]
mkdirSync(new URL("docs/icons/", root), { recursive: true })
for (const n of names) {
  const g = ICON[n]
  writeFileSync(new URL(`docs/icons/${n}.svg`, root), `<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 24 24" fill="none" stroke="#ff7a2f" stroke-width="${g.w || 2}" stroke-linecap="round" stroke-linejoin="round">${g.s ? `<path d="${g.s}"/>` : ""}${g.f ? `<path d="${g.f}" fill="#ff7a2f" stroke="none"/>` : ""}</svg>\n`)
}
console.log(names.length + " icons")
