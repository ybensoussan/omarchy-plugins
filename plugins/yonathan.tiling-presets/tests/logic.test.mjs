// node --test ~/.config/omarchy/plugins/yonathan.tiling-presets/tests/logic.test.mjs
import { test } from "node:test"
import assert from "node:assert"
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import vm from "node:vm"

const source = readFileSync(fileURLToPath(new URL("../Logic.js", import.meta.url)), "utf8").replace(".pragma library", "")
const L = {}
vm.runInNewContext(source + "\nObject.assign(out, { previewRects, describe, uniqueName, blank, strip, scope, offered, MAX_TILES })", { out: L })
const plain = value => JSON.parse(JSON.stringify(value))
const area = rects => rects.reduce((sum, r) => sum + r.w * r.h, 0)
const close = (a, b) => assert.ok(Math.abs(a - b) < 1e-9, `${a} !== ${b}`)

test("tiled layouts fill the area exactly, whatever the window count", () => {
  for (const preset of [
    { layout: "dwindle" },
    { layout: "master", orientation: "left", ratio: 0.6 },
    { layout: "master", orientation: "right", ratio: 0.3 },
    { layout: "master", orientation: "top", ratio: 0.7 },
    { layout: "master", orientation: "bottom", ratio: 0.5 },
    { layout: "master", orientation: "center", ratio: 0.5 },
    { layout: "tiles", axis: "vertical", tiles: [25, 50, 25] },
    { layout: "tiles", axis: "horizontal", tiles: [30, 70] },
  ]) {
    for (let n = 1; n <= 7; n++) {
      const rects = L.previewRects(preset, n, 1.6)
      assert.equal(rects.length, n)
      close(area(rects), 1)
    }
  }
})

test("master puts the main window where orientation says, at the ratio", () => {
  assert.deepEqual(plain(L.previewRects({ layout: "master", orientation: "left", ratio: 0.6 }, 3)[0]), { x: 0, y: 0, w: 0.6, h: 1 })
  assert.deepEqual(plain(L.previewRects({ layout: "master", orientation: "right", ratio: 0.6 }, 3)[0]), { x: 0.4, y: 0, w: 0.6, h: 1 })
  assert.deepEqual(plain(L.previewRects({ layout: "master", orientation: "top", ratio: 0.6 }, 3)[0]), { x: 0, y: 0, w: 1, h: 0.6 })
  const center = L.previewRects({ layout: "master", orientation: "center", ratio: 0.5 }, 4)[0]
  close(center.x, 0.25)
})

test("centre master with a single other window falls back to a side", () => {
  const rects = L.previewRects({ layout: "master", orientation: "center", ratio: 0.5 }, 2)
  close(rects[0].x, 0)
  close(area(rects), 1)
})

test("dwindle splits along the longer side", () => {
  const [a, b, c] = L.previewRects({ layout: "dwindle" }, 3, 1.6)
  assert.deepEqual(plain(a), { x: 0, y: 0, w: 0.5, h: 1 })
  assert.deepEqual(plain(b), { x: 0.5, y: 0, w: 0.5, h: 0.5 })
  assert.deepEqual(plain(c), { x: 0.5, y: 0.5, w: 0.5, h: 0.5 })
})

test("scrolling lays columns end to end, off screen past the first ones", () => {
  const rects = L.previewRects({ layout: "scrolling", columnWidth: 0.5, direction: "right" }, 3)
  assert.deepEqual(plain(rects.map(r => r.x)), [0, 0.5, 1])
  const left = L.previewRects({ layout: "scrolling", columnWidth: 0.5, direction: "left" }, 2)
  assert.deepEqual(plain(left.map(r => r.x)), [0.5, 0])
  const down = L.previewRects({ layout: "scrolling", columnWidth: 0.25, direction: "down" }, 2)
  assert.deepEqual(plain(down.map(r => r.y)), [0, 0.25])
})

test("monocle stacks every window on the full area", () => {
  const rects = L.previewRects({ layout: "monocle" }, 3)
  assert.ok(rects.every(r => r.w === 1 && r.h === 1))
  assert.deepEqual(plain(rects.map(r => r.z)), [3, 2, 1])
})

test("describe reads as a sentence fragment", () => {
  assert.equal(L.describe({ layout: "master", orientation: "left", ratio: 0.6 }), "Master · main on the left · 60%")
  assert.equal(L.describe({ layout: "master", orientation: "center", ratio: 0.5 }), "Master · main in the centre · 50%")
  assert.equal(L.describe({ layout: "scrolling", columnWidth: 0.5, direction: "right" }), "Scrolling · columns 50% · right")
  assert.equal(L.describe({ layout: "dwindle" }), "Dwindle")
})

test("uniqueName numbers a clash, ignoring case", () => {
  assert.equal(L.uniqueName([{ name: "Focus" }], "Brand new"), "Brand new")
  assert.equal(L.uniqueName([{ name: "Focus" }, { name: "focus 2" }], "Focus"), "Focus 3")
})

test("scope names the one orientation a preset is limited to", () => {
  assert.equal(L.scope({ monitor: "portrait" }), " · portrait only")
  assert.equal(L.scope({ monitor: "landscape" }), " · landscape only")
  assert.equal(L.scope({ monitor: "any" }), "")
  assert.equal(L.scope({}), "")
})

test("offered counts what a monitor shows", () => {
  const list = [{ monitor: "any" }, { monitor: "portrait" }, { monitor: "landscape" }, {}]
  assert.equal(L.offered(list, "portrait"), 3)
  assert.equal(L.offered(list, "landscape"), 3)
})

test("a new preset is offered everywhere", () => {
  assert.equal(L.blank().monitor, "any")
})

test("tiles: 25 / 50 / 25 from top to bottom, in opening order", () => {
  const [a, b, c] = L.previewRects({ layout: "tiles", axis: "vertical", tiles: [25, 50, 25] }, 3)
  assert.deepEqual(plain(a), { x: 0, y: 0, w: 1, h: 0.25 })
  assert.deepEqual(plain(b), { x: 0, y: 0.25, w: 1, h: 0.5 })
  assert.deepEqual(plain(c), { x: 0, y: 0.75, w: 1, h: 0.25 })
})

test("tiles: fewer windows share the whole area in the same proportions", () => {
  const [a, b] = L.previewRects({ layout: "tiles", axis: "vertical", tiles: [25, 50, 25] }, 2)
  close(a.h, 1 / 3)
  close(b.y, 1 / 3)
  close(b.h, 2 / 3)
})

test("tiles: extra windows share the last tile, side by side", () => {
  const rects = L.previewRects({ layout: "tiles", axis: "vertical", tiles: [25, 50, 25] }, 5)
  assert.equal(rects.length, 5)
  close(rects[2].h, 0.25)
  close(rects[2].w, 1 / 3)
  assert.ok(rects[3].x > rects[2].x && rects[3].y === rects[2].y)
  const cols = L.previewRects({ layout: "tiles", axis: "horizontal", tiles: [50, 50] }, 3)
  close(cols[1].h, 0.5)
  close(cols[2].y, 0.5)
})

test("describe lists the tile sizes", () => {
  assert.equal(L.describe({ layout: "tiles", axis: "vertical", tiles: [25, 50, 25] }), "Tiles · rows 25 / 50 / 25")
  assert.equal(L.describe({ layout: "tiles", axis: "horizontal", tiles: [30, 70] }), "Tiles · columns 30 / 70")
})

test("widescreen: first window opens in the middle, leaving both sides blank", () => {
  const rects = L.previewRects({ layout: "widescreen", ratio: 0.6 }, 1)
  assert.equal(rects.length, 1)
  close(rects[0].x, 0.2)
  close(rects[0].w, 0.6)
  close(rects[0].h, 1)
  close(area(rects), 0.6)
})

test("widescreen: second window takes a side, leaving the other side blank", () => {
  const rects = L.previewRects({ layout: "widescreen", ratio: 0.6 }, 2)
  assert.equal(rects.length, 2)
  close(rects[0].x, 0.2)
  close(rects[0].w, 0.6)
  close(rects[1].x, 0.8)
  close(rects[1].w, 0.2)
  close(area(rects), 0.8)
})

test("widescreen: three or more windows fill all three columns and stack on the sides", () => {
  const three = L.previewRects({ layout: "widescreen", ratio: 0.6 }, 3)
  assert.equal(three.length, 3)
  close(three[0].x, 0.2)
  close(three[0].w, 0.6)
  close(three[1].x, 0.8)
  close(three[1].w, 0.2)
  close(three[2].x, 0)
  close(three[2].w, 0.2)
  close(area(three), 1)

  for (let n = 3; n <= 7; n++) {
    const rects = L.previewRects({ layout: "widescreen", ratio: 0.6 }, n)
    assert.equal(rects.length, n)
    close(area(rects), 1)
  }
})

test("describe formats widescreen columns", () => {
  assert.equal(L.describe({ layout: "widescreen", ratio: 0.6 }), "Widescreen · 20 / 60 / 20")
  assert.equal(L.describe({ layout: "widescreen", ratio: 0.5 }), "Widescreen · 25 / 50 / 25")
})
