// Records the demo video required for the submission like a person would: a moving pointer, typing,
// wheel scrolling, no captions. Walks through regions, pagination, likes 0 → 0.5 → 5, seed change
// and return, trailers and the gallery, and checks each requirement on the page as it goes.
// Trailers are rendered in a warm-up pass first, so the recording never waits on the server,
// and their sound is mixed into the final mp4.
//
//   node record.mjs [base_url] [--headed]
//   node record.mjs https://reelhouse-xxxx.onrender.com
//
// Output: tmp/demo/reelhouse-demo.mp4 in the project root.
import { chromium } from "playwright-core"
import { execFileSync } from "node:child_process"
import { existsSync, mkdirSync, readdirSync, rmSync, writeFileSync } from "node:fs"
import { homedir } from "node:os"
import { join, resolve } from "node:path"

const args = process.argv.slice(2)
const BASE = (args.find((a) => !a.startsWith("--")) || "http://localhost:3000").replace(/\/$/, "")
const HEADED = args.includes("--headed")
const SEED = "20251204"
const OTHER_SEED = "777"
const OUT_DIR = resolve(import.meta.dirname, "../../tmp/demo")
const VIEW = { width: 1440, height: 900 }

function chromePath() {
  if (process.env.CHROME_PATH) return process.env.CHROME_PATH
  const root = join(homedir(), ".cache/ms-playwright")
  const builds = existsSync(root) ? readdirSync(root).filter((d) => /^chromium-\d+$/.test(d)).sort() : []
  for (const build of builds.reverse()) {
    const path = join(root, build, "chrome-linux64/chrome")
    if (existsSync(path)) return path
  }
  throw new Error("Chromium not found: run `npx playwright install chromium` or set CHROME_PATH")
}

const query = (params) => `${BASE}/?${new URLSearchParams({ likes: "3.7", reviews: "2", view: "table", ...params })}`
const trailerUrl = (region, seed, index, ext) => `${BASE}/trailers/${region}/${seed}/${index}.${ext}`

// Trailers the scenario plays, and posters it shows, rendered before recording starts.
const PLAYED = [["en-US", SEED, 2], ["uk", SEED, 1], ["en-US", SEED, 6]]
const POSTERS = [
  ...Array.from({ length: 40 }, (_, i) => ["en-US", SEED, i + 1]),
  ...Array.from({ length: 3 }, (_, i) => ["uk", SEED, i + 1])
]

async function warmUp() {
  console.log(`Warming up ${BASE} (on a free server this takes a few minutes)…`)
  await fetch(BASE + "/up").catch(() => {})
  for (const [region, seed, index] of POSTERS) await fetchOk(trailerUrl(region, seed, index, "jpg"))
  for (const [region, seed, index] of PLAYED) {
    process.stdout.write(`  trailer ${region}/${seed}/${index}… `)
    const started = Date.now()
    await fetchOk(trailerUrl(region, seed, index, "mp4"))
    console.log(`${((Date.now() - started) / 1000).toFixed(0)}s`)
  }
}

async function fetchOk(url) {
  for (let attempt = 1; attempt <= 3; attempt++) {
    const response = await fetch(url, { signal: AbortSignal.timeout(300_000) }).catch((e) => ({ ok: false, status: e.message }))
    if (response.ok) return Buffer.from(await response.arrayBuffer())
    console.log(`  retry ${url} (${response.status})`)
  }
  throw new Error(`Cannot load ${url}`)
}

// Playwright videos have no mouse pointer: draw a system-like arrow that turns into a hand over
// anything clickable, the way a screen recorder shows it.
const CURSOR = () => {
  const arrow = `url("data:image/svg+xml,${encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="M3 2v17l4.6-4.4 2.9 6.6 2.7-1.2-2.9-6.5H17z" fill="#fff" stroke="#000" stroke-width="1.3" stroke-linejoin="round"/></svg>')}")`
  const hand = `url("data:image/svg+xml,${encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><path d="M9 2.8c-.9 0-1.6.7-1.6 1.6v8.3l-1.3-1.4c-.7-.7-1.8-.7-2.4 0-.6.6-.6 1.5-.1 2.1l3.9 5.3c1 1.4 2.6 2.3 4.4 2.3h2.2c3 0 5.4-2.4 5.4-5.4v-4.4c0-.9-.7-1.6-1.6-1.6-.4 0-.7.1-1 .4v-.2c0-.9-.7-1.6-1.6-1.6-.5 0-.9.2-1.2.5-.2-.7-.9-1.2-1.6-1.2-.4 0-.7.1-1 .3V4.4c0-.9-.7-1.6-1.6-1.6z" fill="#fff" stroke="#000" stroke-width="1.2" stroke-linejoin="round"/></svg>')}")`
  addEventListener("DOMContentLoaded", () => {
    const style = document.createElement("style")
    style.textContent = `
      #rec-cursor { position: fixed; z-index: 2147483647; width: 24px; height: 24px; left: -40px; top: -40px;
        pointer-events: none; background: ${arrow} no-repeat; filter: drop-shadow(0 1px 1.5px rgba(0,0,0,.45)); }
      #rec-cursor.hand { background-image: ${hand}; margin: -2px 0 0 -8px; }
      #rec-cursor.down { transform: scale(.9); }`
    document.head.append(style)
    const cursor = Object.assign(document.createElement("div"), { id: "rec-cursor" })
    document.body.append(cursor)
    let x = -40, y = -40
    const pointerAt = () => {
      const el = document.elementFromPoint(x, y)
      cursor.classList.toggle("hand", !!el && getComputedStyle(el).cursor === "pointer")
    }
    addEventListener("mousemove", (e) => { x = e.clientX; y = e.clientY; cursor.style.left = x + "px"; cursor.style.top = y + "px"; pointerAt() })
    addEventListener("scroll", pointerAt, true)
    addEventListener("mousedown", () => cursor.classList.add("down"))
    addEventListener("mouseup", () => cursor.classList.remove("down"))
  })
}

const rand = (min, max) => min + Math.random() * (max - min)
const results = []
function check(name, ok, detail = "") {
  results.push({ name, ok, detail })
  console.log(`  ${ok ? "✓" : "✗"} ${name}${detail ? ` (${detail})` : ""}`)
}

async function record() {
  rmSync(join(OUT_DIR, "raw"), { recursive: true, force: true })
  mkdirSync(join(OUT_DIR, "raw"), { recursive: true })
  const browser = await chromium.launch({ executablePath: chromePath(), headless: !HEADED, args: ["--autoplay-policy=no-user-gesture-required"] })
  const context = await browser.newContext({ viewport: VIEW, recordVideo: { dir: join(OUT_DIR, "raw"), size: VIEW } })
  context.setDefaultTimeout(120_000)
  await context.addInitScript(CURSOR)
  const page = await context.newPage()
  const errors = []
  page.on("pageerror", (e) => errors.push(e.message))
  page.on("console", (m) => m.type() === "error" && errors.push(m.text()))
  const recordingStarted = Date.now()
  const sounds = []
  let mx = VIEW.width * 0.55, my = VIEW.height * 0.4

  const pause = (ms) => page.waitForTimeout(ms)
  const think = (min = 350, max = 900) => pause(rand(min, max))

  // Curved path with ease-in-out speed and, on long moves, a small overshoot and correction.
  async function glide(x, y) {
    const dx = x - mx, dy = y - my, dist = Math.hypot(dx, dy)
    if (dist < 2) return
    const bend = rand(-0.18, 0.18) * dist
    const cx = mx + dx / 2 - (dy / dist) * bend, cy = my + dy / 2 + (dx / dist) * bend
    const steps = Math.round(Math.min(70, Math.max(14, dist / 14)))
    const [sx, sy] = [mx, my]
    for (let i = 1; i <= steps; i++) {
      const t = i / steps, e = t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2
      const px = (1 - e) ** 2 * sx + 2 * (1 - e) * e * cx + e * e * x
      const py = (1 - e) ** 2 * sy + 2 * (1 - e) * e * cy + e * e * y
      await page.mouse.move(px, py)
      await pause(rand(7, 14))
    }
    mx = x; my = y
  }
  async function moveTo(x, y) {
    const dist = Math.hypot(x - mx, y - my)
    if (dist > 260 && Math.random() < 0.35) {
      const k = rand(8, 16) / dist
      await glide(x + (x - mx) * k, y + (y - my) * k)
      await pause(rand(60, 140))
    }
    await glide(x, y)
  }
  const stickyTop = () => page.evaluate(() => document.querySelector(".masthead").getBoundingClientRect().bottom)
  async function wheel(total) {
    const dir = Math.sign(total)
    let left = Math.abs(total)
    while (left > 0) {
      const step = Math.min(left, rand(80, 130))
      await page.mouse.wheel(0, dir * step)
      left -= step
      await pause(rand(18, 40))
    }
    await pause(rand(250, 450))
  }
  // The toolbar is sticky and always visible. Scrolling for it would also spin a focused number
  // field under the pointer, which Chrome does on wheel.
  async function reveal(locator) {
    if (await locator.evaluate((el) => !!el.closest(".masthead"))) return locator.boundingBox()
    for (let i = 0; i < 25; i++) {
      const box = await locator.boundingBox()
      const top = (await stickyTop()) + 20, bottom = VIEW.height - 30
      if (box.y >= top && box.y + Math.min(box.height, bottom - top) <= bottom) return box
      const target = box.y < top ? box.y - top - 60 : box.y + Math.min(box.height, 300) - bottom + 80
      await wheel(Math.max(-900, Math.min(900, target)))
    }
    return locator.boundingBox()
  }
  async function hover(locator) {
    const box = await reveal(locator)
    await moveTo(box.x + box.width * rand(0.35, 0.65), box.y + box.height * rand(0.35, 0.65))
    await pause(rand(120, 260))
  }
  async function click(locator) {
    await hover(locator)
    await page.mouse.down(); await pause(rand(60, 120)); await page.mouse.up()
    await pause(rand(250, 500))
  }
  const settled = async () => {
    await page.waitForFunction(() => !document.querySelector("turbo-frame#results[busy], turbo-frame[busy]"))
    await pause(700)
  }
  // Keep the gaps under the toolbar's 300 ms debounce, so only the finished value is submitted.
  async function typeInto(selector, text) {
    const field = page.locator(selector)
    await click(field)
    await page.keyboard.press("Control+A"); await pause(rand(120, 220))
    for (const ch of text) { await page.keyboard.type(ch); await pause(rand(70, 200)) }
    await page.waitForFunction(([name, value]) => new URL(location.href).searchParams.get(name) === value,
      [selector.slice(1), text])
    await settled()
    await think()
  }
  async function chooseRegion(code) {
    await hover(page.locator("#region"))
    await page.mouse.down(); await pause(90); await page.mouse.up()
    await pause(rand(400, 700))
    await page.selectOption("#region", code)
    await settled()
  }

  const row = (n) => page.locator(`tbody.movie:nth-of-type(${n})`)
  const toggleRow = (n) => click(row(n).locator("tr.summary td.title"))
  async function expand(n) {
    await toggleRow(n)
    await page.waitForFunction((i) => {
      const img = document.querySelector(`tbody.movie:nth-of-type(${i}) tr.details img`)
      return !img || (img.complete && img.naturalWidth > 0)
    }, n)
  }
  async function playTrailer(scope, name) {
    await click(scope.locator(".play"))
    const video = scope.locator("video")
    await video.evaluate((v) => new Promise((ok) => (v.currentTime > 0 && !v.paused ? ok() : v.addEventListener("playing", ok, { once: true }))))
    sounds.push({ offset: Date.now() - recordingStarted, src: await video.evaluate((v) => v.currentSrc) })
    await pause(rand(1200, 2000))
    await moveTo(mx + rand(-180, 180), Math.min(VIEW.height - 60, my + rand(80, 200)))
    const info = await video.evaluate((v) => new Promise((ok) => {
      const done = () => ok({ duration: v.duration, width: v.videoWidth, height: v.videoHeight })
      v.ended ? done() : v.addEventListener("ended", done, { once: true })
    }))
    check(`${name}: trailer is a real video and plays to the end`,
      info.width > 0 && info.duration >= 5 && info.duration <= 12, `${info.width}x${info.height}, ${info.duration.toFixed(1)} s`)
    await think(500, 900)
  }
  const tableRows = () => page.$$eval("tbody.movie", (rows) => rows.map((r) => ({
    index: +r.querySelector("td.num").textContent.replace(/\D/g, ""),
    title: r.querySelector("td.title").textContent.trim(),
    actors: r.querySelector("td.actors").textContent.trim(),
    year: r.querySelector("td.year").textContent.trim(),
    genre: r.querySelector(".genre").textContent.trim(),
    likes: +r.querySelector("dd.likes").textContent.replace(/[^\d]/g, ""),
    reviews: r.querySelectorAll("li.review").length
  })))
  const core = (rows) => rows.map(({ index, title, actors, year, genre }) => ({ index, title, actors, year, genre }))
  const same = (a, b) => JSON.stringify(a) === JSON.stringify(b)
  const cyrillic = (s) => /[А-Яа-яІіЇїЄєҐґ]/.test(s)
  const indexes = (rows) => `${rows[0].index}–${rows.at(-1).index}`

  // --- Load: data is there without any input
  await page.goto(query({ region: "en-US", seed: SEED }))
  await page.mouse.move(mx, my)
  await think(1500, 2000)
  const original = await tableRows()
  check("first page is shown on load, 20 records numbered from 1",
    original.length === 20 && original[0].index === 1 && original[19].index === 20, indexes(original))
  check("English (USA): titles, actors and genres are in English", original.every((r) => !cyrillic(r.title + r.actors + r.genre)))

  // --- Expand a row, watch the trailer, collapse
  await moveTo(560, 380); await think()
  await expand(2)
  await think(1200, 1800)
  await playTrailer(row(2), "English")
  await toggleRow(2)
  check("expanded row collapses again", await row(2).locator("tr.details").isHidden())
  await think()

  // --- Pagination
  await click(page.getByRole("link", { name: "Next →" })); await settled(); await think(900, 1400)
  const page2 = await tableRows()
  check("Next → page 2 continues the numbering", page2[0].index === 21 && page2[19].index === 40, indexes(page2))
  await wheel(700); await think(500, 900)
  await click(page.getByRole("link", { name: "Next →" })); await settled(); await think(900, 1400)
  const page3 = await tableRows()
  check("Next → page 3 continues the numbering", page3[0].index === 41 && page3[19].index === 60, indexes(page3))
  check("pages have different movies", !page3.some((r) => original.some((o) => o.title === r.title && o.actors === r.actors)))
  await click(page.getByRole("link", { name: "← Prev" })); await settled(); await think(700, 1100)
  check("← Prev returns to page 2 with the same data", same(core(await tableRows()), core(page2)))
  await wheel(500)
  await click(page.locator(".page-link", { hasText: /^1$/ })); await settled(); await think()
  check("page 1 again shows the same data", same(core(await tableRows()), core(original)))

  // --- Region: Ukrainian
  await chooseRegion("uk"); await think(1500, 2200)
  const uk = await tableRows()
  check("Українська (Україна): titles, actors and genres are in Ukrainian",
    uk.filter((r) => cyrillic(r.title) && cyrillic(r.actors) && cyrillic(r.genre)).length >= 19)
  await expand(1); await think(1200, 1800)
  await playTrailer(row(1), "Ukrainian")
  await toggleRow(1)
  await wheel(400); await think(600, 1000); await wheel(-400)
  await chooseRegion("en-US"); await think(900, 1300)
  check("back to English (USA): the same movies as before", same(await tableRows(), original))

  // --- Likes 0 → 0.5 → 5
  const likeChecks = [
    ["0", (l) => l.every((v) => v === 0), "every movie has 0 likes"],
    ["0.5", (l) => l.every((v) => v === 0 || v === 1) && l.includes(0) && l.includes(1), "each movie has 0 or 1 like"],
    ["5", (l) => l.every((v) => v === 5), "every movie has exactly 5 likes"]
  ]
  for (const [value, test, label] of likeChecks) {
    await typeInto("#likes", value)
    await expand(1); await think(500, 800)
    await expand(3); await think(1400, 2000)
    const rows = await tableRows()
    const likes = rows.map((r) => r.likes)
    check(`likes = ${value}: ${label}`, test(likes), `${likes.join(" ")}`)
    check(`likes = ${value}: titles, actors, years and genres did not change`, same(core(rows), core(original)))
    await toggleRow(3); await toggleRow(1)
  }

  // --- Reviews; changing a parameter on page 2 resets to page 1
  await wheel(1400)
  await click(page.getByRole("link", { name: "Next →" })); await settled(); await think()
  await typeInto("#reviews", "4")
  const withReviews = await tableRows()
  check("changing a parameter on page 2 resets to page 1", withReviews[0].index === 1, indexes(withReviews))
  check("reviews = 4: every movie has 4 reviews, nothing else changed",
    withReviews.every((r) => r.reviews === 4) && same(core(withReviews), core(original)))
  await expand(1); await think(600, 900)
  await wheel(380); await think(1600, 2200); await wheel(-380)
  await toggleRow(1)

  // --- Seed: change, random, return
  await typeInto("#seed", OTHER_SEED); await think(1200, 1700)
  const other = await tableRows()
  check(`seed ${OTHER_SEED}: different data`, other.filter((r, i) => r.title !== original[i].title).length >= 18)
  await wheel(600); await think(800, 1200); await wheel(-600)
  await click(page.locator("button.dice")); await settled(); await think(1200, 1700)
  const diceSeed = await page.inputValue("#seed")
  const dice = await tableRows()
  check("random seed button sets a new seed and new data",
    diceSeed !== OTHER_SEED && diceSeed !== SEED && !same(core(dice), core(other)), `seed ${diceSeed}`)
  await typeInto("#seed", SEED)
  await typeInto("#likes", "3.7")
  await typeInto("#reviews", "2")
  const back = await tableRows()
  const diff = back.findIndex((r, i) => !same(r, original[i]))
  check(`seed back to ${SEED}: exactly the same data as at the start (incl. likes and reviews)`, diff === -1,
    diff === -1 ? "" : `${page.url()} row ${diff + 1}: ${JSON.stringify(back[diff])} vs ${JSON.stringify(original[diff])}`)
  await expand(2); await think(1500, 2200); await toggleRow(2)

  // --- Gallery with infinite scroll
  await click(page.locator(".segmented label", { hasText: "Gallery" })); await settled()
  await page.waitForFunction(() => [...document.querySelectorAll(".card img")].slice(0, 8).every((i) => i.complete && i.naturalWidth > 0))
  await think(1200, 1700)
  const card = page.locator("article.card").nth(5)
  await playTrailer(card, "Gallery")
  await click(card.locator("details summary")); await think(1500, 2000)
  for (let i = 0; i < 7; i++) { await wheel(rand(650, 900)); await think(500, 900) }
  await page.waitForFunction(() => document.querySelectorAll("article.card").length >= 60)
  const cards = await page.$$eval("article.card .num", (n) => n.map((e) => +e.textContent.replace(/\D/g, "")))
  check("gallery: scrolling loads more batches, numbering is continuous",
    cards.length >= 60 && cards.every((v, i) => v === i + 1), `${cards.length} cards`)
  await typeInto("#seed", OTHER_SEED); await think(1000, 1500)
  const reset = await page.evaluate(() => ({ y: scrollY, cards: document.querySelectorAll("article.card").length }))
  check("gallery: a parameter change goes back to the top and to the first batch", reset.y === 0 && reset.cards === 20, `scrollY ${reset.y}, ${reset.cards} cards`)
  await typeInto("#seed", SEED); await think(1500, 2000)

  check("no errors in the browser console", errors.length === 0, errors.slice(0, 3).join(" | "))
  const video = page.video()
  await context.close()
  await browser.close()
  return { raw: await video.path(), sounds }
}

async function finish({ raw, sounds }) {
  const inputs = ["-i", raw]
  const filters = []
  for (const [i, sound] of sounds.entries()) {
    const file = join(OUT_DIR, "raw", `sound-${i}.mp4`)
    writeFileSync(file, await fetchOk(sound.src))
    inputs.push("-i", file)
    filters.push(`[${i + 1}:a]adelay=${sound.offset}|${sound.offset}[a${i}]`)
  }
  const out = join(OUT_DIR, "reelhouse-demo.mp4")
  const audio = sounds.length
    ? ["-filter_complex", `${filters.join(";")};${sounds.map((_, i) => `[a${i}]`).join("")}amix=inputs=${sounds.length}:duration=longest:normalize=0,apad[a]`,
       "-map", "0:v", "-map", "[a]", "-c:a", "aac", "-b:a", "160k"]
    : []
  execFileSync("ffmpeg", ["-y", "-loglevel", "error", ...inputs, ...audio, "-c:v", "libx264", "-preset", "medium",
                          "-crf", "22", "-pix_fmt", "yuv420p", "-movflags", "+faststart", "-shortest", out])
  return out
}

await warmUp()
const out = await finish(await record())
const failed = results.filter((r) => !r.ok)
console.log(`\nChecks: ${results.length - failed.length}/${results.length} passed`)
for (const r of failed) console.log(`  ✗ ${r.name} ${r.detail}`)
console.log(`Video: ${out}`)
process.exitCode = failed.length ? 1 : 0
