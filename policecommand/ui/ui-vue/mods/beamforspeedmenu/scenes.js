// The pictures of the title screen: our own renders (dev_tests/make_pictures.py makes them small), and BeamNG's own ones behind them.
// Nothing moves in them: a picture that slowly grows has to be drawn anew sixty times a second.
// Should a picture be missing, the next one of its list is taken, and without any the card stays dark.
// window.BeamForSpeedScenes = {css, title, freeplay, career, rts}. title: the picture behind the first page. at: which part stays in view when the card is narrow, x and y in percent
;(() => {
  "use strict"
  const OURS = "/ui/modules/apps/BeamForSpeedStyle/pictures/", MISSIONS = "/gameplay/missions/west_coast_usa/", STUDIO = "/ui/ui-vue/src/assets/images/loading/drive/"
  const PICTURES = {
    freeplay: { at: "50% 72%", files: [OURS + "freeplay.jpg", MISSIONS + "chase/005-speed/preview.jpg"] },
    career: { at: "50% 66%", files: [OURS + "career.jpg", STUDIO + "11.jpg"] },
    rts: { at: "50% 62%", files: [OURS + "police.jpg", MISSIONS + "evade/005-Partner/preview.jpg"] },
  }
  const css = `
.bfss { position: relative; overflow: hidden; background: #0c0e12; }
.bfss img { position: absolute; left: 0; top: 0; width: 100%; height: 100%; display: block; object-fit: cover; }
`
  const next = "const more = (this.dataset.more || '').split('|').filter(Boolean); if (more.length) { this.dataset.more = more.slice(1).join('|'); this.src = more[0] } else this.remove()"
  const scene = ({ at, files }) => `<div class="bfss"><img src="${files[0]}" data-more="${files.slice(1).join("|")}" style="object-position:${at}" alt="" draggable="false" onerror="${next}"></div>`
  window.BeamForSpeedScenes = { css, title: OURS + "title.jpg" }
  for (const k in PICTURES) window.BeamForSpeedScenes[k] = scene(PICTURES[k])
})()
