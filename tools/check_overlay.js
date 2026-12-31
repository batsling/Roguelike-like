#!/usr/bin/env node
/* THE OBS OVERLAY, ACTUALLY RENDERED (docs/games-first-redesign.md §9).
 *
 * WHY THIS EXISTS. `test/test_obs_companion.gd` is 587 careful lines about the
 * PRODUCER — the payload's shape, that no Resource escapes into it, that the
 * forecast matches the turn the board really takes. Its own header says why that
 * matters: "nothing in obs/overlay.js will fail to compile when a key is renamed
 * out from under it, and nothing on a stream will say so either." That is exactly
 * right, and the conclusion drawn from it was to test the Godot side harder. But
 * the consumer is a browser page, and it was tested nowhere — so every bug this
 * file now guards against shipped, and all of them were invisible to GUT:
 *
 *   - `.cost { display: flex }` outranked the UA `[hidden]` rule, so the lethality
 *     warning never hid and sat there pulsing THIS KILLS YOU over a safe board,
 *     still carrying the previous forecast.
 *   - `drawRoad` restarted the auto-scroll on every payload, so the strip never
 *     walked and every stop past the sixth was unreachable.
 *   - the goal signature omitted `games`, so an event or curse countdown never
 *     redrew.
 *   - `.stop.amulet` won the cascade over `.stop.beaten`, so the stop that ends a
 *     winning run was drawn the same as an Amulet the run never reached.
 *   - a burst of toasts stood the page 900px tall inside an 828px source and the
 *     newest lines were silently clipped.
 *
 * None of these are things a human notices while glancing at their own stream.
 * All of them are three lines of assertion once the page is on a screen.
 *
 * RUNNING IT:
 *
 *     npm install playwright-core          # once, anywhere on the path below
 *     node tools/check_overlay.js
 *
 * It needs a Chromium. It looks for one in the usual Playwright locations and in
 * $CHROMIUM_PATH; pass --browser=/path/to/chrome to say outright. Nothing here is
 * wired into the GUT suite — GUT is Godot and this is a browser — so it is run by
 * hand when obs/ changes. It prints one line per check and exits non-zero on the
 * first failure, so CI can call it the day there is CI.
 *
 * The fixture below is a deliberately HEAVY run: nine goals, seven swings, both
 * shield pools, six statuses, twenty-two stops. Every measurement in the docs/streaming.md's
 * layout tables should be taken from a payload at least this size, because the
 * sizes that bite are the ones a real run reaches on hour three. */

'use strict';

const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');

const REPO = path.resolve(__dirname, '..');
const SRC = path.join(REPO, 'obs');

/* The browser source docs/streaming.md tells a streamer to make. 352 wide since the
 * checklist dropped its checkbox column and spent the width on the art; the
 * page is fluid, but this is the width the layout is tuned against and every
 * height below is measured at. It is deliberately 352 and not 350: 350 is the
 * `max-width: 349px` breakpoint where the run card's two halves stack, and a
 * default sitting on its own breakpoint tests a layout nobody runs. */
const WIDTH = 352;
const HEIGHT = 828;

/* THE ROUTE MAP'S OWN SOURCE, and it is the whole screen.
 *
 * It is not part of the column — a ladder two or three games wide and up to
 * fourteen deep does not fit 352 at any readable type size. It was drawn for
 * 640x720 first and that was still too small to read: a route runs LEFT TO
 * RIGHT now, so the 1920 is the axis distance is measured along, and a
 * full-screen source is what docs/streaming.md tells a streamer to make.
 *
 * The page is fluid and works at any size — MAP_SMALL below is a real
 * alternative and is what the growth check measures against — but every map
 * measurement here is taken at the recommended one. */
const MAP_SIZE = { width: 1920, height: 1080 };
const MAP_SMALL = { width: 640, height: 720 };
/* THE STAGE the map is laid out on, whatever the source turns out to be — the
 * `--stage-w` / `--stage-h` defaults in overlay.css. A source of this size draws
 * it 1:1; anything else is the same render, scaled. */
const MAP_STAGE = { width: 2560, height: 1440 };

let failures = 0;
function check(name, ok, detail) {
  const mark = ok ? 'ok  ' : 'FAIL';
  console.log('  ' + mark + '  ' + name + (detail === undefined ? '' : '   [' + detail + ']'));
  if (!ok) failures++;
}

/* DO THE ARROWS TOUCH THE BOXES? Run inside the page, and used twice — once on
 * the map as drawn, and again after a resize, which is the case where wires
 * measured from boxes go stale and point at nothing.
 *
 * IN SCREEN COORDINATES, VIA `getScreenCTM()`, because that is the only space
 * the SVG and the rungs are guaranteed to share. The ladder carries two nested
 * `scale()` transforms — the `.map-fit` squeeze and the `.map` stage — and the
 * wires live in the SVG's own `viewBox` units underneath both, so comparing raw
 * path coordinates against client rects is precisely the mistake that produced
 * the bug this guards. Everything here is pushed through the CTM first and
 * compared against `getBoundingClientRect()`, which is on the same side. */
const WIRES_JOIN_RUNGS = () => {
  const rows = document.getElementById('map-rows');
  if (!rows) return { total: 0, starts: 0, ends: 0, worst: 'no ladder' };
  const rungs = [...rows.querySelectorAll('[data-key]')].map((n) => {
    const r = n.getBoundingClientRect();
    return { left: r.left, right: r.right, top: r.top, bottom: r.bottom };
  });
  /* A tolerance in SCREEN pixels, and deliberately tight: the bug this is about
   * moved endpoints by hundreds of pixels, while the rounding between a CTM and
   * a client rect is well under one. */
  const NEAR = 2;
  const onEdge = (pt, edge) => rungs.some((r) =>
    Math.abs(r[edge] - pt.x) <= NEAR
    && pt.y >= r.top - NEAR && pt.y <= r.bottom + NEAR);
  const out = { total: 0, starts: 0, ends: 0, worst: null };
  for (const p of document.querySelectorAll('.wire')) {
    const m = p.getScreenCTM();
    if (!m) continue;
    const a = p.getPointAtLength(0).matrixTransform(m);
    const b = p.getPointAtLength(p.getTotalLength()).matrixTransform(m);
    out.total++;
    if (onEdge(a, 'right')) out.starts++;
    else if (!out.worst) out.worst = 'start ' + Math.round(a.x) + ',' + Math.round(a.y);
    if (onEdge(b, 'left')) out.ends++;
    else if (!out.worst) out.worst = 'end ' + Math.round(b.x) + ',' + Math.round(b.y);
  }
  return out;
};

const joinsAll = (j) => j.total > 0 && j.starts === j.total && j.ends === j.total;
const describeJoin = (j) =>
  j.starts + '/' + j.total + ' leave a rung, ' + j.ends + '/' + j.total
  + ' arrive at one' + (j.worst ? ' — stray ' + j.worst : '');

/* ASK PLAYWRIGHT FIRST, GUESS SECOND.
 *
 * This used to be the directory scan alone, and the scan knew one Linux layout:
 * `chrome-linux/chrome`. Playwright has since renamed it to `chrome-linux64/`,
 * and it now also ships a separate `chromium_headless_shell-<rev>` build whose
 * binary is called `headless_shell`. A fresh `npx playwright install chromium`
 * therefore produces a browser this function could not see — which is exactly
 * what happened the first time CI ran it, while the same code passed locally
 * only because a STALE older download with the old layout was still on disk.
 * A path-guesser that works on the machine it was written on and nowhere else
 * is the worst kind, so the guessing is now the fallback.
 *
 * `chromium.executablePath()` is Playwright telling us where it actually put the
 * browser for this installed version. It throws when nothing is installed, which
 * is not an error here — it just means try the scan. */
function findBrowser() {
  const flag = process.argv.find((a) => a.startsWith('--browser='));
  if (flag) return flag.slice('--browser='.length);
  if (process.env.CHROMIUM_PATH) return process.env.CHROMIUM_PATH;
  try {
    // Its own require: this runs before main() has one, and a missing
    // playwright-core is reported there with a better message than a throw here.
    const p = require('playwright-core').chromium.executablePath();
    if (p && fs.existsSync(p)) return p;
  } catch (_) { /* not installed, or no browser for this version — try the scan */ }
  const roots = [process.env.PLAYWRIGHT_BROWSERS_PATH, '/opt/pw-browsers',
    path.join(os.homedir(), '.cache/ms-playwright')].filter(Boolean);
  for (const root of roots) {
    if (!fs.existsSync(root)) continue;
    for (const dir of fs.readdirSync(root)) {
      for (const rel of [
        'chrome-linux64/chrome',        // current Playwright
        'chrome-linux/chrome',          // older Playwright
        'chrome-linux/headless_shell',  // the chromium_headless_shell-* build
        'chrome-linux64/headless_shell',
        'chrome-mac/Chromium.app/Contents/MacOS/Chromium',
        'chrome-win/chrome.exe']) {
        const p = path.join(root, dir, rel);
        if (fs.existsSync(p)) return p;
      }
    }
  }
  return null;
}

/* THE TEXT BOXES TO SAMPLE, collected IN THE PAGE. Module scope because two
 * passes now share it — the default column and the route map's own source —
 * and a sampler that exists in two copies is a sampler where one copy quietly
 * stops matching the other.
 *
 * A RANGE, NOT THE ELEMENT BOX. An element box runs the full width of its
 * column whatever the text in it does, so a short subtitle in a wide row is
 * mostly empty ground, and a sampler splitting THAT by percentile finds no
 * glyph and scores the halo against the card. A Range over the node's contents
 * gives the line boxes the glyphs actually occupy.
 *
 * AND THE RECTS MUST BE CLIPPED TO THE ELEMENT, which cost an hour to work out.
 * `.now-game`, `.dest-game` and `.rung-name` are all `-webkit-line-clamp: 2`,
 * and a Range hands back a rect for EVERY line the text would have taken,
 * clipped ones included — so on a long title the sampler was reading rects
 * sitting 40px below the visible box, over the health bar and the cost line,
 * and reporting their unrelated colours as a contrast failure of the title. The
 * real text was scoring 8.9 to 11.3 the whole time. Any rect outside its own
 * element's border box is not on screen and is dropped.
 *
 * EVERY MATCH, not the first. This took `querySelector` while every selector
 * named something there was one of; a map has seven rungs and sampling only the
 * first would leave the Amulet's own name — the one a viewer is most likely to
 * be reading — unmeasured. */
function sampleBoxes(selectors) {
  const out = [];
  for (const sel of selectors) {
    for (const n of document.querySelectorAll(sel)) {
      if (!n.textContent.trim()) continue;
      const box = n.getBoundingClientRect();
      if (box.width < 1 || box.height < 1) continue;
      /* AND CLIPPED TO EVERY CLIPPING ANCESTOR, not just to the element.
       * Sampling all matches rather than the first is what exposed this: the
       * checklist is a 260px scroller with `overflow: hidden` and a list taller
       * than itself, so the rows past the fold have perfectly good rects that
       * are not on screen. Measured over a bright capture they scored 1.45 — a
       * true reading of pixels belonging to something else entirely, reported
       * as a contrast failure of the checklist. The map's ladder sits in the
       * same kind of box. */
      const clips = [box];
      for (let a = n.parentElement; a; a = a.parentElement) {
        const cs = getComputedStyle(a);
        if (cs.overflowX !== 'visible' || cs.overflowY !== 'visible') {
          clips.push(a.getBoundingClientRect());
        }
      }
      const range = document.createRange();
      range.selectNodeContents(n);
      for (const r of range.getClientRects()) {
        if (r.width < 20 || r.height < 7) continue;
        if (clips.some((c) => r.top < c.top - 1 || r.bottom > c.bottom + 1
          || r.left < c.left - 1 || r.right > c.right + 1)) continue;
        out.push({ sel, x: Math.round(r.x), y: Math.round(r.y),
          w: Math.round(r.width), h: Math.round(r.height) });
      }
    }
  }
  return out;
}

/* ------------------------------------------------ reading back real pixels -- */

/* A MINIMAL PNG DECODER, because the contrast check has to look at what was
 * actually composited and node ships no image decoding. Playwright screenshots
 * are non-interlaced 8-bit RGB or RGBA (colour type 2 or 6) — which of the two
 * depends on whether the page is fully opaque, so both are handled and anything
 * else throws rather than returning quiet nonsense.
 *
 * The five PNG row filters are the whole of it: each scanline is prefixed with a
 * filter byte saying how it was predicted from the row above and the pixel to the
 * left, and undoing them in order is the decode. */
function decodePng(buf) {
  let pos = 8;                        /* past the signature */
  let w = 0, h = 0, depth = 0, type = 0;
  const idat = [];
  while (pos < buf.length) {
    const len = buf.readUInt32BE(pos);
    const tag = buf.toString('ascii', pos + 4, pos + 8);
    const body = buf.subarray(pos + 8, pos + 8 + len);
    if (tag === 'IHDR') {
      w = body.readUInt32BE(0); h = body.readUInt32BE(4);
      depth = body[8]; type = body[9];
    } else if (tag === 'IDAT') {
      idat.push(body);
    } else if (tag === 'IEND') break;
    pos += 12 + len;                  /* length + tag + data + CRC */
  }
  if (depth !== 8 || (type !== 6 && type !== 2)) {
    throw new Error('expected 8-bit RGB(A) png, got depth ' + depth + ' type ' + type);
  }
  const raw = require('zlib').inflateSync(Buffer.concat(idat));
  const bpp = type === 6 ? 4 : 3;
  const stride = w * bpp;
  const out = Buffer.alloc(h * stride);
  for (let y = 0; y < h; y++) {
    const filter = raw[y * (stride + 1)];
    const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    for (let x = 0; x < stride; x++) {
      const a = x >= bpp ? out[y * stride + x - bpp] : 0;          /* left */
      const b = y > 0 ? out[(y - 1) * stride + x] : 0;             /* up */
      const c = (x >= bpp && y > 0) ? out[(y - 1) * stride + x - bpp] : 0;
      let v = line[x];
      if (filter === 1) v += a;
      else if (filter === 2) v += b;
      else if (filter === 3) v += (a + b) >> 1;
      else if (filter === 4) {
        const p = a + b - c;
        const pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c);
        v += (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c);
      }
      out[y * stride + x] = v & 0xff;
    }
  }
  return { w, h, bpp, data: out };
}

/* THE PAGE OVER A CAPTURE, COMPOSITED HERE RATHER THAN IN THE PAGE.
 *
 * This is the whole point of the `omitBackground` screenshot: OBS puts the scene
 * behind a transparent browser-source texture, so the only faithful way to model
 * it is to take that texture and do the `src-over` ourselves. Setting a
 * background inside the page instead is what produced years of contrast numbers
 * that were about a situation no stream is ever in. */
function compositeOver(png, capture) {
  if (png.bpp !== 4) throw new Error('compositeOver needs an RGBA texture');
  const out = Buffer.alloc(png.w * png.h * 3);
  for (let i = 0, j = 0; i < png.data.length; i += 4, j += 3) {
    const a = png.data[i + 3] / 255;
    for (let k = 0; k < 3; k++) {
      out[j + k] = Math.round(png.data[i + k] * a + capture[k] * (1 - a));
    }
  }
  return { w: png.w, h: png.h, bpp: 3, data: out };
}

const srgb = (v) => { const s = v / 255; return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4; };
const relLum = (r, g, b) => 0.2126 * srgb(r) + 0.7152 * srgb(g) + 0.0722 * srgb(b);

/* THE GLYPH AGAINST WHAT IT SITS ON, read off the composited page.
 *
 * Inside a line of text the pixels fall into two populations: the strokes, and
 * everything the strokes are read against (the halo, then the card, then the
 * capture). Sorting by luminance and taking a high percentile against a low one
 * separates them without needing to know which pixel is which. The percentiles
 * are 98 and 25 rather than something tidier because glyph coverage inside a
 * line box is LOW — even tight to the text a line is mostly the space between
 * letters, so the stroke core is a thin slice at the top of the distribution and
 * a 90th percentile lands on antialiasing.
 *
 * Returns null for a box with no real range in it, which the caller skips rather
 * than scoring. */
function glyphContrast(png, box) {
  const lums = [];
  const x1 = Math.min(png.w, box.x + box.w), y1 = Math.min(png.h, box.y + box.h);
  for (let y = Math.max(0, box.y); y < y1; y++) {
    for (let x = Math.max(0, box.x); x < x1; x++) {
      const i = (y * png.w + x) * png.bpp;
      lums.push(relLum(png.data[i], png.data[i + 1], png.data[i + 2]));
    }
  }
  if (lums.length < 40) return null;
  lums.sort((a, b) => a - b);
  const at = (f) => lums[Math.min(lums.length - 1, Math.floor(lums.length * f))];
  const ink = at(0.98), ground = at(0.25);
  if (ink - ground < 0.02) return null;      /* nothing drawn in this box */
  return (ink + 0.05) / (ground + 0.05);
}

/* ------------------------------------------------------------- the fixture -- */

/* Real art off disk, so the sizes measured are the sizes a stream gets. A missing
 * folder is not a failure of the page — it just means this is a partial check.
 *
 * STAGED BESIDE THE PAGE AND NAMED RELATIVELY, exactly as ObsCompanion._stage
 * does it. This used to hand the fixture `file:///…/images2.0/games/x.png`, and
 * that is the shape that broke OBS and could not be caught here: an absolute
 * file:// subresource loads fine from a file:// document, which is what this
 * harness and a double-clicked overlay.html both are, and is refused outright by
 * a document served any other way — which is what OBS's browser source gives the
 * page. Keeping the fixture in the producer's real shape is what lets the
 * over-http check below mean anything. */
function pick(stageDir, sub, n, only) {
  const full = path.join(REPO, sub);
  if (!fs.existsSync(full)) return [];
  const names = only
    ? (fs.existsSync(path.join(full, only)) ? [only] : [])
    : fs.readdirSync(full).filter((f) => /\.(png|jpg|jpeg)$/i.test(f)).sort();
  const covers = path.join(stageDir, 'covers');
  fs.mkdirSync(covers, { recursive: true });
  const out = [];
  for (let i = 0; i < n && names.length; i++) {
    const name = sub.replace(/\//g, '-') + '-' + names[i % names.length];
    fs.copyFileSync(path.join(full, names[i % names.length]), path.join(covers, name));
    out.push('covers/' + name);
  }
  return out;
}

function fixture(dir) {
  const games = pick(dir, 'images2.0/games', 22);
  const enemies = pick(dir, 'images2.0/enemies', 7);
  const statuses = pick(dir, 'images2.0/statuses', 6);
  const at = Math.floor(Date.now() / 1000);

  const kinds = ['goal', 'goal', 'bonus', 'instead', 'status', 'event', 'curse', 'goal', 'goal'];
  /* EVERY ROW CARRIES ITS OWN ART NOW, and the art it carries depends on the
   * kind — an enemy's face, a status's pip, a curse's, an event's. `addon` rows
   * (a bonus, an `instead`) deliberately have none: they hang off the row above
   * and are indented under it instead of repeating its face. */
  const goals = kinds.map((kind, i) => {
    const addon = kind === 'bonus' || kind === 'instead';
    return {
      kind,
      text: kind === 'curse'
        ? 'Curse of the Ledger — beat a game without dying (if failed, lose 3 Health)'
        : 'Reach the second boss without spending a single healing item this game',
      who: 'The Wretched Cartographer',
      icon: addon ? '' : (kind === 'status' ? statuses[i % statuses.length]
        : enemies[i % enemies.length]),
      addon,
      boss: i === 1,
      front: i === 0,
      done: i >= kinds.length - 2,
      games: (kind === 'event' || kind === 'curse') ? 3 : 0,
      /* A body's row wears its own swing; a status's wears its stack total. */
      damage: kind === 'goal' ? 3 + i : 0,
      blocked: i === 0,
      stacks: kind === 'status' ? 4 : 0,
      good: kind === 'status',
      /* Identical bodies share one row (ReportChecklist.group_bodies). */
      count: i === 0 ? 3 : 0,
      cleared: i === 0 ? 1 : 0,
    };
  });

  /* THE CHARACTER'S OWN GOAL, which `ReportChecklist` has always drawn and this
   * page did not until the hero card was folded away. Its art is the portrait. */
  goals.unshift({
    kind: 'levelup', text: 'Level up — beat three games without losing a run',
    who: 'Isaac \u00b7 Level 3', icon: enemies[0] || '', addon: false,
    boss: false, front: false, done: false, games: 0, damage: 0, stacks: 0,
  });

  const swings = enemies.map((icon, i) => ({
    damage: 3 + i, who: 'Body ' + i, blocked: i < 2, icon, instance: i + 1,
  }));

  /* The four road states that matter, and then the tail, so both the cascade and
   * the walk have something to work on. The last stop is the Amulet, unreached. */
  const road = games.map((cover, i) => ({
    id: 'g' + i, name: 'Game ' + i, cover, visit: 1,
    beaten: i % 3 === 0,
    amulet: i === games.length - 1,
    current: i === games.length - 2,
    unreached: i === games.length - 1,
    dropped: 0,
  }));

  /* THE ROUTE MAP'S FIXTURE — a deliberately AWKWARD route, because a straight
   * line proves nothing about a ladder. Four layers: you-are-here alone, then
   * two layers three and two wide (so edges cross the gap diagonally and the
   * fit has real width to place), then the Amulet. One rung is a rift and one
   * has been beaten before, which are the two states easiest to lose in a
   * cascade. Every layer is fully connected to the next, which is the worst
   * case for the wires: 3 × 2 + 2 × 1 + 1 × 3 crossings to lay out. */
  const routeLayers = [
    [{ id: 'r0', name: 'Vampire Survivors: Legacy of the Moonspell', depth: 0,
       here: true, amulet: false, rift: false, beaten: false }],
    [{ id: 'r1a', name: 'Hollow Knight', depth: 1 },
     { id: 'r1b', name: 'Slay the Spire', depth: 1, beaten: true },
     { id: 'r1c', name: 'Dead Cells', depth: 1 }],
    [{ id: 'r2a', name: 'The Binding of Isaac: Rebirth', depth: 2, rift: true },
     { id: 'r2b', name: 'Enter the Gungeon', depth: 2 }],
    [{ id: 'r3', name: 'The Legend of Zelda: Tears of the Kingdom', depth: 3,
       amulet: true }],
  ].map((layer, d) => layer.map((n, i) => Object.assign({
    here: false, amulet: false, rift: false, beaten: false,
    cover: games[(d * 3 + i) % games.length] || '',
    /* A shop the player opened, as ObsCompanion._rung sends it — on some boxes
     * and blank on the rest, so "no badge" is drawn as well as "a badge" — and a
     * nudge off the slot in -1..1, as RouteLadder.jitter deals them, including
     * the extremes. */
    kind: (d + i) % 3 === 1 ? '🛒' : '',
    kind_name: (d + i) % 3 === 1 ? 'Shop' : '',
    kind_color: (d + i) % 3 === 1 ? '#6fdc8d' : '',
    nudge: [[1, -1], [-1, 1], [0.4, 0.6]][i % 3],
  }, n)));
  const routeEdges = [];
  for (let d = 0; d < routeLayers.length - 1; d++) {
    for (const a of routeLayers[d]) {
      for (const b of routeLayers[d + 1]) {
        routeEdges.push({ from: a.id, from_depth: d, to: b.id, to_depth: d + 1 });
      }
    }
  }

  return {
    v: 1, at,
    events: [{ tone: 'info', text: 'Now playing', at: at - 1 }],
    hero: { name: 'The Completionist', icon: enemies[3] || '', level: 3, levelup: '' },
    art: {
      timer: pick(dir, 'images2.0/general', 1, 'Timer.png')[0] || '',
      shield: pick(dir, 'images2.0/general', 1, 'Shield.png')[0] || '',
    },
    vitals: { hp: 7, max: 20, shields: 4, shields_kept: 2, shields_timed: 2 },
    run: { played: 8, beaten: 5, gold: 120, hops: 3,
      /* The headline's right-hand half. A deliberately long title, because the
       * destination's column is the narrower of the two and this is where it
       * would bite. */
      amulet: { game: 'The Legend of Zelda: Tears of the Kingdom',
        cover: games[games.length - 1] || '' } },
    now: {
      playing: true, game: 'Vampire Survivors: Legacy of the Moonspell',
      cover: games[0] || '', attempts: 4,
      rank: { rank: 3, fraction: 0.4 },
    },
    goals,
    board: { bodies: 5, front: swings.length, incoming: 18 },
    threat: { swings, raw: 18, blocked: 2, damage: 12, hp_after: 0, lethal: true,
      turns_away: 0 },
    statuses: statuses.map((icon, i) => ({
      name: 'Status ' + i, stacks: 2 + i, good: i % 2 === 0, icon,
      letter: 'S', games: i === 1 ? 2 : 0,
    })),
    road,
    route: { layers: routeLayers, edges: routeEdges, dropped: 0,
      arrived: false },
    /* THE SPEEDRUN CLOCK, mid-run: a game being timed on its fifth try, with
     * four games already banked in all three outcomes. The seconds are ugly on
     * purpose — an hour and change on the run, a game past ten minutes, a split
     * under ten seconds — because those are exactly the cases where a clock's
     * padding goes wrong (`1:2:3`, `5:7.2`, an hour that never appears). */
    timer: {
      running: true, game_running: true,
      game: 622.4, attempt: 91.2, attempts: 4, run: 4210.8,
      splits: [
        { game: 'Hollow Knight', seconds: 1840.5, attempts: 7, outcome: 'beaten' },
        { game: 'Slay the Spire', seconds: 612.0, attempts: 1, outcome: 'beaten' },
        { game: 'Dead Cells', seconds: 9.4, attempts: 2, outcome: 'escaped' },
        { game: 'The Binding of Isaac: Rebirth', seconds: 1120.0, attempts: 3,
          outcome: 'missed' },
      ],
    },
  };
}

/* ---------------------------------------------------------------- the run -- */

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/* A `seconds`-long 440 Hz mono WAV, for the radio's checks: a real file the
 * <audio> element can load, seek and play, made here so no audio ships in the
 * repo. */
function toneWav(seconds) {
  const rate = 8000;
  const n = rate * seconds;
  const buf = Buffer.alloc(44 + n * 2);
  buf.write('RIFF', 0); buf.writeUInt32LE(36 + n * 2, 4); buf.write('WAVE', 8);
  buf.write('fmt ', 12); buf.writeUInt32LE(16, 16); buf.writeUInt16LE(1, 20);
  buf.writeUInt16LE(1, 22); buf.writeUInt32LE(rate, 24); buf.writeUInt32LE(rate * 2, 28);
  buf.writeUInt16LE(2, 32); buf.writeUInt16LE(16, 34);
  buf.write('data', 36); buf.writeUInt32LE(n * 2, 40);
  for (let i = 0; i < n; i++) {
    buf.writeInt16LE(Math.round(Math.sin(2 * Math.PI * 440 * i / rate) * 3000), 44 + i * 2);
  }
  return buf;
}

async function main() {
  const exe = findBrowser();
  if (!exe) {
    console.error('No Chromium found. Pass --browser=/path/to/chrome, set '
      + '$CHROMIUM_PATH, or install one with `npx playwright install chromium`.');
    process.exit(2);
  }
  let chromium;
  try {
    ({ chromium } = require('playwright-core'));
  } catch (e) {
    console.error('playwright-core is not installed. `npm install playwright-core`.');
    process.exit(2);
  }

  /* The page is COPIED somewhere writable and run from there, exactly as the game
   * installs it into user://obs/ — state.js has to sit beside it, and obs/ in the
   * repo is not the place to be writing one. */
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'obs-overlay-'));
  for (const f of ['overlay.html', 'overlay.css', 'overlay.js']) {
    fs.copyFileSync(path.join(SRC, f), path.join(dir, f));
  }
  fs.writeFileSync(path.join(dir, 'custom.css'), '');

  const state = fixture(dir);
  const write = (mut) => {
    if (mut) mut(state);
    fs.writeFileSync(path.join(dir, 'state.js'),
      'window.OBS_STATE = ' + JSON.stringify(state, null, 2) + ';\n');
  };
  write();

  /* OBS's browser source plays audio without a click; a stock headless Chromium
   * does not, so the radio's checks would read a correct page as a broken one. */
  const browser = await chromium.launch({ executablePath: exe,
    args: ['--autoplay-policy=no-user-gesture-required'] });
  const page = await browser.newPage({ viewport: { width: WIDTH, height: HEIGHT } });
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(1200);

  console.log('the page draws a heavy run');
  check('no uncaught page errors', errors.length === 0, errors.join(' / '));
  const drew = await page.evaluate(() => ({
    /* The cards ON THE DEFAULT PAGE. `.road`, `.map` and `.radio` are in the
     * document either way — each is built on every payload and shown only at
     * its own fragment — so they are excluded here rather than counted as page
     * furniture this check would then have to keep renumbering. */
    cards: document.querySelectorAll('.card:not(.road):not(.map):not(.radio)').length,
    goals: document.querySelectorAll('.goal').length,
    art: document.querySelectorAll('.goal-art img').length,
    badges: document.querySelectorAll('.goal-badge').length,
    stops: document.querySelectorAll('.stop').length,
    shields: document.querySelectorAll('.shield-pip').length,
    dest: document.getElementById('dest-game').textContent,
    barW: Math.round(document.querySelector('.bar').getBoundingClientRect().width),
  }));
  check('every section has content', drew.goals > 0 && drew.art > 0
    && drew.stops > 0 && drew.shields > 0, JSON.stringify(drew));
  /* THREE CARDS ON THE DEFAULT PAGE: the run, the clock and the checklist. It
   * was two — the hero card lost its portrait and name to the level-up row and
   * had only a health bar left in it, which is not a card — and the speedrun
   * clock is the third, which earns its four lines by answering the question
   * every long game on a stream provokes. The road and the map are excluded by
   * the selector above: they are their own sources. */
  check('the page is three cards', drew.cards === 3, drew.cards + ' cards');

  /* THE HEADLINE. The premise of the whole run — this game, that far, that game —
   * has to be on the page without scrolling anything. */
  check('the Amulet is named beside the game in play', /Tears of the Kingdom/.test(drew.dest),
    drew.dest);
  /* THE DISTANCE LABELS THE DESTINATION, in the column the destination is in —
   * that adjacency is what lets it drop the words "to the" and stay readable. */
  check('the distance labels the destination column',
    await page.evaluate(() => document.getElementById('hops').textContent)
      === '3 games to Amulet');
  /* THE TWO GAMES ARE ON ONE LINE. Asserted on the boxes rather than on the
   * markup: what matters is that a viewer reads them as a pair, which means
   * their tops line up and the Amulet's is the one on the right. */
  const pair = await page.evaluate(() => {
    const a = document.getElementById('now-cover').getBoundingClientRect();
    const b = document.getElementById('dest-cover').getBoundingClientRect();
    return { dy: Math.round(Math.abs(a.top - b.top)), right: b.left > a.left };
  });
  check('the two games share a line, Amulet on the right',
    pair.dy < 12 && pair.right, JSON.stringify(pair));
  /* THE GAME'S RANK (spec §20.5) stands on the cover's bottom-left corner, with the
   * number and the XP the payload sent, the XP as how far round its rim the gold is. */
  const rank = await page.evaluate(() => {
    const cover = document.getElementById('now-cover').getBoundingClientRect();
    const badge = document.getElementById('now-rank');
    const r = badge.getBoundingClientRect();
    return { shown: !badge.hidden, text: document.getElementById('now-rank-num').textContent,
      left: Math.round(r.left - cover.left), below: Math.round(r.bottom - cover.bottom),
      xp: badge.style.getPropertyValue('--xp'),
      rim: getComputedStyle(badge).backgroundImage.includes('40%') };
  });
  check('the rank stands on the corner of the current game\'s cover, its rim part gold',
    rank.shown && rank.text === '3' && rank.left < 0 && rank.left > -8 && rank.below > 0
      && rank.below < 8 && rank.xp === '40%' && rank.rim,
    JSON.stringify(rank));
  /* THE HEAD OF THE CHECKLIST: the chat command, then the list's label, then the
   * list. Asserted in that ORDER and not merely present — the command is above
   * the label on purpose (it answers the question the rows raise), and a card
   * that grew a header back is one where the two could be swapped by accident.
   *
   * The command is also asserted to be ONE LINE. It is the only thing on the
   * page a viewer is meant to type, and a command wrapped across two lines is a
   * command nobody types. */
  const head = await page.evaluate(() => {
    const box = (s) => {
      const n = document.querySelector(s);
      if (!n) return null;
      const r = n.getBoundingClientRect();
      /* THE TEXT'S OWN WIDTH, off a Range, NOT `scrollWidth`. `scrollWidth` is
       * `max(content, client)` and so can never come back under the box —
       * measured that way this line read "304 of 304px" both when it fit and
       * when it was one pixel from ellipsising, which is a check that passes on
       * the failure it was written for. A Range measures the line box the glyphs
       * actually occupy. */
      const range = document.createRange();
      range.selectNodeContents(n);
      const rects = [...range.getClientRects()];
      const textW = rects.length ? Math.max(...rects.map((q) => q.width)) : 0;
      return { text: n.textContent.trim(), top: Math.round(r.top),
               h: Math.round(r.height), w: Math.round(r.width),
               textW: Math.round(textW) };
    };
    return { lookup: box('.goals .lookup'), label: box('.goals .goals-label'),
             first: box('.goals .goal') };
  });
  check('the checklist is headed by the chat command and a label',
    !!head.lookup && !!head.label && /^!\S+/.test(head.lookup.text)
      && /goals/i.test(head.label.text), JSON.stringify(head));
  check('…the command above the label, the label above the list',
    head.lookup.top < head.label.top && head.label.top < head.first.top,
    JSON.stringify([head.lookup.top, head.label.top, head.first.top]));
  /* WITH REAL SLACK, not merely fitting. A monospaced draft of this line
   * measured 304px into a 304px column: it fit here and was one advance width
   * from ellipsising `…details` away on a machine whose fonts are not this
   * one's — which is every machine OBS actually runs on. 12px of margin is the
   * bar, so a rename has somewhere to go and a substituted font does not eat
   * the end of the command. */
  check('…and the command fits on one line with room to spare',
    head.lookup.h < 20 && head.lookup.textW <= head.lookup.w - 12,
    head.lookup.h + 'px tall, ' + head.lookup.textW + ' of ' + head.lookup.w + 'px wide');

  /* EVERY ROW WEARS ITS OWN ART, except the two that hang off the row above. An
   * addon repeating its parent's face read as another enemy. */
  const rows = await page.evaluate(() => [...document.querySelectorAll('.goal')].map((g) => ({
    kind: g.className.replace('goal ', ''),
    art: !!g.querySelector('.goal-art img'),
    indent: Math.round(parseFloat(getComputedStyle(g).paddingLeft)),
  })));
  check('every non-addon row has a picture',
    rows.filter((r) => !/addon/.test(r.kind)).every((r) => r.art),
    rows.filter((r) => !/addon/.test(r.kind) && !r.art).length + ' without');
  check('an addon carries no face and is indented under its parent',
    rows.filter((r) => /addon/.test(r.kind)).every((r) => !r.art && r.indent > 20),
    JSON.stringify(rows.filter((r) => /addon/.test(r.kind))));

  /* A GROUP OF IDENTICAL BODIES IS ONE ROW wearing ×N — on the corner OPPOSITE
   * the damage badge, so "how many" and "how hard" can never print over each
   * other — and its subtitle says how far through the group the game is. */
  const group = await page.evaluate(() => {
    const badge = document.querySelector('.goal-badge.count');
    if (!badge) return null;
    const row = badge.closest('.goal');
    const dmg = row.querySelector('.goal-badge.dmg, .goal-badge.shield');
    const a = badge.getBoundingClientRect();
    const b = dmg ? dmg.getBoundingClientRect() : null;
    const apart = !b || a.right <= b.left || a.bottom <= b.top
      || b.right <= a.left || b.bottom <= a.top;
    return { text: badge.textContent, apart,
             who: row.querySelector('.who') ? row.querySelector('.who').textContent : '' };
  });
  check('a group of identical bodies wears its count on the art',
    !!group && group.text === '\u00d73', JSON.stringify(group));
  check('…clear of the damage badge', !!group && group.apart, JSON.stringify(group));
  check('…and says how many of them are cleared',
    !!group && /1 of 3 cleared/.test(group.who), JSON.stringify(group));

  /* THE CARD IS A TINT AND THE HALO IS WHAT MAKES THAT SAFE. Two mechanism pins;
   * the pixel sampling further down is what actually holds the line.
   *
   * `backdrop-filter` MUST STAY GONE, and that is asserted rather than assumed.
   * It does nothing in an OBS browser source — the page renders to a transparent
   * texture and OBS composites the scene behind it afterwards, so there is no
   * backdrop inside the page to filter — while doing something visible behind a
   * double-clicked overlay.html. A declaration that behaves differently in the
   * preview and on the stream is exactly how this page carried a broken
   * legibility model through two redesigns, so re-adding one should fail here
   * rather than look nice on somebody's desk. */
  const glass = await page.evaluate(() => {
    const cs = getComputedStyle(document.querySelector('.card'));
    const bg = cs.backgroundColor;
    const m = bg.match(/rgba?\(([^)]+)\)/);
    const parts = m ? m[1].split(',').map((n) => parseFloat(n)) : [];
    const filter = cs.backdropFilter || cs.webkitBackdropFilter || 'none';
    return { alpha: parts.length === 4 ? parts[3] : 1, filter };
  });
  check('the card lets the stream through', glass.alpha <= 0.35, 'alpha ' + glass.alpha);
  check('…and does not rely on backdrop-filter, which is inert in OBS',
    glass.filter === 'none', glass.filter);
  check('…and every glyph carries its own ground',
    await page.evaluate(() => {
      const sh = getComputedStyle(document.getElementById('overlay')).textShadow;
      return (sh.match(/rgb/g) || []).length >= 3;
    }), 'the halo is at least three stacked shadows');

  /* THE CHARACTER'S GOAL IS ON THE LIST. The portrait and the name left the hero
   * card for this row, and if it did not draw, both would simply be gone. */
  const lvl = await page.evaluate(() => {
    const n = document.querySelector('.goal.levelup');
    return n ? { art: !!n.querySelector('.goal-art img'),
                 who: n.querySelector('.who') ? n.querySelector('.who').textContent : '' }
             : null;
  });
  check('the level-up goal is a checklist row, wearing the character',
    !!lvl && lvl.art && /Isaac/.test(lvl.who), JSON.stringify(lvl));

  /* STRETCHING: `#fill` makes the page take the whole source and gives the slack
   * to the checklist, which is the only part of it that can use the room. */
  await page.goto('file://' + path.join(dir, 'overlay.html') + '#fill');
  await sleep(900);
  const filled = await page.evaluate(() => ({
    page: Math.round(document.getElementById('overlay').getBoundingClientRect().height),
    scroller: Math.round(document.getElementById('goal-scroll').getBoundingClientRect().height),
  }));
  check('#fill takes the whole source', filled.page === HEIGHT,
    filled.page + ' of ' + HEIGHT);
  check('…and the checklist is what grows into it', filled.scroller > 320,
    filled.scroller + 'px of scroller');
  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(700);

  /* STRETCHING SIDEWAYS: the page fills whatever width the source is, rather than
   * rendering a 440 column with dead space beside it. */
  await page.setViewportSize({ width: 640, height: HEIGHT });
  await sleep(500);
  const wide = await page.evaluate(() => ({
    page: Math.round(document.getElementById('overlay').getBoundingClientRect().width),
    title: Math.round(document.getElementById('now-game').getBoundingClientRect().width),
  }));
  check('a wider source is filled, not letterboxed', wide.page === 640, wide.page + 'px');
  /* The title is one of TWO columns now, so the slack it takes is half the
   * page's — 640 wide gives each half ~290 before its cover and gutters. */
  check('…and the text columns are what take the slack', wide.title > 200,
    wide.title + 'px of title');
  await page.setViewportSize({ width: WIDTH, height: HEIGHT });
  await sleep(500);

  /* THE ROAD IS OFF THE DEFAULT PAGE — it is a scroller that cannot be read at a
   * glance, and lives at #road now. It must still be IN the document (the strip
   * is built either way) and simply not displayed. */
  check('the road is built but not shown on the default page',
    await page.evaluate(() => document.querySelectorAll('.stop').length > 0
      && getComputedStyle(document.querySelector('.road')).display === 'none'));

  /* 1. `hidden` has to actually hide — the regression that left THIS KILLS YOU on
   *    screen over a board that could not reach the player. */
  console.log('a board that cannot reach you');
  write((s) => {
    s.at++;
    s.threat = { swings: [], raw: 0, blocked: 0, damage: 0, hp_after: s.vitals.hp,
      lethal: false, turns_away: 2 };
    s.vitals = { hp: 18, max: 20, shields: 0, shields_kept: 0, shields_timed: 0 };
    s.statuses = [];
  });
  await sleep(900);
  const gone = await page.evaluate(() => {
    const vis = (id) => {
      const n = document.getElementById(id);
      return { shown: getComputedStyle(n).display !== 'none', h: Math.round(n.getBoundingClientRect().height) };
    };
    return { cost: vis('cost'), lethal: vis('cost-lethal'),
      shields: document.querySelectorAll('.shield-pip').length,
      barW: Math.round(document.querySelector('.bar').getBoundingClientRect().width),
      total: document.getElementById('cost-total').textContent,
      quiet: document.getElementById('cost').classList.contains('quiet') };
  });
  /* THE LINE STAYS AND READS N/A, which is the state to get right: it does not
   * hide (a row that vanishes moves everything under it) and it does not go red.
   * What must still hide is the LETHALITY WARNING — that is the regression this
   * file was written for, where the badge sat pulsing over a safe board still
   * carrying the previous forecast. */
  check('the cost line says N/A rather than hiding',
    gone.cost.shown && gone.total.trim() === 'N/A', gone.total);
  check('…and stops being an alarm while it does', gone.quiet);
  check('the lethality warning is gone, not merely flagged', !gone.lethal.shown,
    JSON.stringify(gone.lethal));
  /* THE SHIELDS SIT BESIDE THE BAR NOW, so an unarmoured run has to give the bar
   * the whole width rather than leave a gap where the sprites would be —
   * `.pips:empty` is what does that, and it is easy to lose. */
  check('no shields are drawn', gone.shields === 0, gone.shields + ' drawn');
  check('…and the bar takes back the width they were using',
    gone.barW > drew.barW, drew.barW + 'px armoured -> ' + gone.barW + 'px bare');
  /* A BOARD THAT CAN NEVER CLOSE READS THE SAME N/A, and that is deliberate:
   * `turns_away` is no longer on the line, so "nothing this turn" and "nothing
   * ever" are one state here. It still rides in the payload. */
  write((s) => { s.at++; s.threat.turns_away = -1; });
  await sleep(900);
  check('a board that never closes reads N/A too',
    'N/A' === (await page.evaluate(() =>
      document.getElementById('cost-total').textContent)).trim());

  /* THE ARITHMETIC, when there is some: a label and two numbers, on one line.
   *
   * Measured WITHOUT the Death badge, because that is the resting state and the
   * one whose height the rest of the card depends on. The lethal state is
   * allowed to wrap and does at 380 — a badge is not a number, it arrives at the
   * one moment the page is meant to shout, and pushing the checklist down 18px
   * while it does is the correct trade. */
  write((s) => { s.at++; Object.assign(s, fixture(dir)); s.threat.lethal = false;
    s.at = Date.now(); });
  await sleep(900);
  const cost = await page.evaluate(() => ({
    text: document.getElementById('cost-total').textContent.trim(),
    h: Math.round(document.getElementById('cost').getBoundingClientRect().height),
  }));
  check('the cost line is the two numbers and nothing else',
    /^−\d+ Shields?, −\d+ Health$|^−\d+ (Shields?|Health)$/.test(cost.text), cost.text);
  /* One line is ~31px (two 11-12px runs on a baseline, 6px of padding, a
   * border); a wrapped one is past 45. */
  check('…on one line', cost.h < 40, cost.h + 'px tall');

  /* 2. the road's outcome colours, including the combinations the cascade used to
   *    lose. --success #6fdc8d, --gold #ffcc66, --unbeaten #d97821. */
  console.log('the road says how each stop went');
  /* AT #road, WHICH IS WHERE THE ROAD LIVES NOW. A `display: none` scroller has
   * no scrollWidth, so the walk below cannot be measured on the default page —
   * and the colours are worth asserting on the source that actually shows them. */
  await page.goto('file://' + path.join(dir, 'overlay.html') + '#road');
  await sleep(900);
  write((s) => {
    s.at++;
    const cover = s.road[0].cover;
    const stop = (o) => Object.assign({ id: 'x', name: 'x', cover, visit: 1, beaten: false,
      amulet: false, current: false, unreached: false, dropped: 0 }, o);
    s.road = [
      stop({ id: 'a', name: 'walked away' }),
      stop({ id: 'b', name: 'beaten', beaten: true }),
      stop({ id: 'c', name: 'standing on', current: true }),
      stop({ id: 'd', name: 'amulet beaten', beaten: true, amulet: true }),
      stop({ id: 'e', name: 'amulet unreached', amulet: true, unreached: true }),
    ];
  });
  await sleep(900);
  const stops = await page.evaluate(() => [...document.querySelectorAll('.stop')].map((s) => {
    const cs = getComputedStyle(s.querySelector('img'));
    return { name: s.title, border: cs.borderTopColor, width: cs.borderTopWidth,
             outline: cs.outlineStyle === 'none' ? '' : cs.outlineColor };
  }));
  const byName = (n) => stops.find((s) => s.name === n) || {};
  check('a stop walked away from is --unbeaten',
    byName('walked away').border === 'rgb(217, 120, 33)', byName('walked away').border);
  check('a beaten stop is --success',
    byName('beaten').border === 'rgb(111, 220, 141)', byName('beaten').border);
  check('the stop being played is --gold',
    byName('standing on').border === 'rgb(255, 204, 102)', byName('standing on').border);
  check('a BEATEN Amulet keeps the beaten colour (the cascade used to eat it)',
    byName('amulet beaten').border === 'rgb(111, 220, 141)', byName('amulet beaten').border);
  check('…and still rings as the destination',
    byName('amulet beaten').outline === 'rgb(255, 138, 60)', byName('amulet beaten').outline);
  check('an unreached Amulet is the destination colour',
    byName('amulet unreached').border === 'rgb(255, 138, 60)', byName('amulet unreached').border);
  check('the outcome border survives a stream encode (2px)',
    stops.every((s) => s.width === '2px'), stops.map((s) => s.width).join(','));

  /* 3. an event/curse countdown has to redraw when only the clock moved. */
  console.log('a clock ticking down');
  write((s) => {
    s.at++;
    s.goals = [{ kind: 'curse', text: 'Curse of the Ledger', who: 'Ledger',
      boss: false, front: false, done: false, games: 3 }];
  });
  await sleep(700);
  const clockBefore = await page.evaluate(() => document.querySelector('.goal .who').textContent);
  write((s) => { s.at++; s.goals[0].games = 1; });
  await sleep(900);
  const clockAfter = await page.evaluate(() => document.querySelector('.goal .who').textContent);
  check('the row redraws when only `games` changed',
    clockBefore !== clockAfter && /1 game left/.test(clockAfter),
    clockBefore + ' -> ' + clockAfter);

  /* 4. the road has to walk while the run is moving, which is the only time it
   *    matters. A payload every 2s here is gentler than the real 5s heartbeat. */
  console.log('the road walks while the run moves');
  write((s) => {
    s.at++;
    s.road = fixture(dir).road;   /* long again, so there is something to walk */
  });
  await sleep(3500);           /* clear of SCROLL_PAUSE */
  const walked = [];
  for (let i = 0; i < 4; i++) {
    write((s) => { s.at++; s.vitals.hp = 7 + (i % 2); });   /* the run moves, the road does not */
    await sleep(1000);
    walked.push(await page.evaluate(() => document.getElementById('road-scroll').scrollLeft));
  }
  check('the strip is still moving after four payloads',
    walked[walked.length - 1] > walked[0], 'scrollLeft ' + walked.join(' -> '));

  /* Back to the default page for everything below — the road's own source is not
   * the shape the docs/streaming.md's layout tables are about. */
  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(900);

  /* 4b. THE SPEEDRUN CLOCK — the one part of this page that MOVES WITHOUT A
   *     PAYLOAD, which is precisely what GUT cannot see. `test_obs_companion`
   *     pins the numbers going into the file; whether the page counts forward
   *     between writes, stops counting when the run does, and formats an hour
   *     without mangling it is all only visible here.
   *
   *     The tolerances below are deliberately loose: this is a headless browser
   *     on a shared runner, and the claim being checked is "the clock is running
   *     at roughly real speed", not "requestAnimationFrame is punctual." */
  console.log('the speedrun clock');
  write((s) => { s.at++; Object.assign(s, fixture(dir)); s.at = Date.now(); });
  await sleep(600);
  const readClock = () => page.evaluate(() => ({
    now: document.getElementById('timer-now').textContent,
    total: document.getElementById('timer-total').textContent,
    tryRow: document.getElementById('timer-try').hidden
      ? '' : document.getElementById('timer-try').textContent,
    splits: [...document.querySelectorAll('.split')].map((r) => ({
      name: r.querySelector('.split-name').textContent,
      time: r.querySelector('.split-time').textContent,
      tries: r.querySelector('.split-tries') ? r.querySelector('.split-tries').textContent : '',
      outcome: r.className.replace('split ', ''),
    })),
  }));
  const parseClock = (t) => {
    const parts = String(t).split(':').map(Number);
    return parts.length === 3 ? parts[0] * 3600 + parts[1] * 60 + parts[2]
      : parts[0] * 60 + parts[1];
  };
  const first = await readClock();
  check('the clock draws the game in play', /^10:2\d(\.\d)?$/.test(first.now),
    first.now + ' (payload said 622.4s)');
  /* AN HOUR APPEARS AS AN HOUR. 4210.8s is 1:10:10 — the case a clock written as
   * mm:ss gets wrong by printing 70 minutes, and the case a clock written as
   * hh:mm:ss gets wrong by printing 0:10:10 for everything under one. */
  check('…and an hour-long run reads as an hour', /^1:10:1\d$/.test(first.total),
    first.total + ' (payload said 4210.8s)');
  check('…and the try being timed is named beside it',
    /^try 5 · 1:3\d\.\d$/.test(first.tryRow), first.tryRow);
  await sleep(2200);
  const later = await readClock();
  const moved = parseClock(later.now) - parseClock(first.now);
  /* THE WHOLE POINT: no payload was written between those two reads. */
  check('it counts forward between payloads, on its own',
    moved >= 1.5 && moved <= 3.5, first.now + ' -> ' + later.now + ' (+' + moved.toFixed(1) + 's)');
  check('…and the run total counts with it',
    parseClock(later.total) - parseClock(first.total) >= 1,
    first.total + ' -> ' + later.total);

  /* A STOPPED CLOCK STOPS. The run ends, the payload says so, and a page that
   * went on counting would be the one lie this overlay cannot tell. */
  write((s) => { s.at++; s.timer.running = false; s.timer.game_running = false; });
  await sleep(700);
  const stopped = await readClock();
  await sleep(1800);
  const stillStopped = await readClock();
  check('a stopped clock stops', stopped.now === stillStopped.now
    && stopped.total === stillStopped.total,
    stopped.now + '/' + stopped.total + ' -> ' + stillStopped.now + '/' + stillStopped.total);

  /* The splits: every banked game, in the order it was played, each with how it
   * ended and how many tries it took. */
  check('every banked split is listed', stillStopped.splits.length === 4,
    stillStopped.splits.length + ' splits');
  check('…in the order the run played them',
    stillStopped.splits[0].name === 'Hollow Knight'
    && stillStopped.splits[3].name === 'The Binding of Isaac: Rebirth',
    stillStopped.splits.map((x) => x.name).join(' → '));
  check('…each saying how the board closed on it',
    stillStopped.splits.map((x) => x.outcome).join(',') === 'beaten,beaten,escaped,missed',
    stillStopped.splits.map((x) => x.outcome).join(','));
  /* A ten-minute split and a nine-second one in the same column, both padded to
   * two digits of seconds so the times line up down the list. */
  check('…and a short split is padded like a long one',
    stillStopped.splits[2].time === '0:09' && stillStopped.splits[0].time === '30:40',
    stillStopped.splits.map((x) => x.time).join(' '));
  check('…with the tries it took, where it took more than one',
    stillStopped.splits[0].tries === '×7' && stillStopped.splits[1].tries === '',
    stillStopped.splits.map((x) => x.tries || '-').join(' '));

  /* ITS OWN SOURCE draws the clock and nothing else from the column. */
  await page.goto('file://' + path.join(dir, 'overlay.html') + '#timer');
  await sleep(900);
  const onlyClock = await page.evaluate(() => {
    const vis = (sel) => {
      const n = document.querySelector(sel);
      return !!n && n.getBoundingClientRect().height > 0;
    };
    return { timer: vis('.timer'), run: vis('.run'), goals: vis('.goals'),
      size: Math.round(parseFloat(getComputedStyle(
        document.getElementById('timer-now')).fontSize)) };
  });
  check('#timer draws the clock alone',
    onlyClock.timer && !onlyClock.run && !onlyClock.goals, JSON.stringify(onlyClock));
  check('…at a size worth a source of its own',
    onlyClock.size >= 44, onlyClock.size + 'px');
  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(900);

  /* 5. a burst of toasts must not push the page out of its browser source. */
  console.log('a burst of toasts');
  const base = Math.floor(Date.now() / 1000) + 50;
  write((s) => {
    s.at++;
    /* BACK TO A FULL PAGE FIRST. The checks above shrank the goals and the road to
     * make their own points, and a burst measured against a short page proves
     * nothing — it is the tall page the toasts have to fit under. */
    Object.assign(s, { goals: fixture(dir).goals, road: fixture(dir).road,
      threat: fixture(dir).threat, vitals: fixture(dir).vitals, statuses: fixture(dir).statuses });
    s.events = ['Defeated The Wretched Cartographer', 'Took 4 damage — 2 shields broke',
      'Now playing Vampire Survivors: Legacy of the Moonspell', 'Lost a run — attempt 5',
      'Beat Hollow Knight', 'Found the Golden Idol'].map((text, i) =>
      ({ tone: i % 2 ? 'bad' : 'good', text, at: base + i }));
  });
  await sleep(400);
  const quietH = await page.evaluate(() =>
    Math.round(document.getElementById('overlay').getBoundingClientRect().height));
  await sleep(900);
  const burst = await page.evaluate(() => ({
    toasts: document.querySelectorAll('.toast').length,
    overlayH: Math.round(document.getElementById('overlay').getBoundingClientRect().height),
    tickerTop: Math.round(document.getElementById('ticker').getBoundingClientRect().top),
    tickerBottom: Math.round(document.getElementById('ticker').getBoundingClientRect().bottom),
  }));
  check('the stack is capped', burst.toasts <= 3, burst.toasts + ' toasts');
  check('a burst does not grow the page (the ticker is anchored)',
    burst.overlayH === quietH, quietH + ' -> ' + burst.overlayH);
  check('every toast is inside the browser source',
    burst.tickerTop >= 0 && burst.tickerBottom <= HEIGHT,
    burst.tickerTop + '..' + burst.tickerBottom + ' of ' + HEIGHT);

  /* 6. a payload the page cannot draw must not leave it frozen and looking alive:
   *    the clocks stay put so staleness still fires. */
  console.log('a payload that cannot be drawn');
  const stampBefore = await page.evaluate(() => window.__lastSeen === undefined);
  write((s) => { s.at++; s.goals = 'not an array'; });
  await sleep(900);
  const broke = await page.evaluate(() => ({
    waiting: document.getElementById('overlay').classList.contains('waiting'),
    message: document.getElementById('offline').textContent,
  }));
  check('the failure is said out loud on the page',
    broke.waiting && /could not draw/.test(broke.message), broke.message.slice(0, 60));
  write((s) => { s.at++; s.goals = fixture(dir).goals; });
  await sleep(900);
  const recovered = await page.evaluate(() => ({
    waiting: document.getElementById('overlay').classList.contains('waiting'),
    goals: document.querySelectorAll('.goal').length,
  }));
  check('and the next good payload is a real retry',
    !recovered.waiting && recovered.goals > 0, JSON.stringify(recovered));

  /* 7. the heights the docs/streaming.md's layout tables promise. Asserted against the HEAVY
   *    column, not the ceiling: the ceiling is a pathological run and the tables
   *    are what a streamer sizes a scene against. A page that grows past these has
   *    either gained a card or lost the ticker's anchoring, and either way the
   *    docs/streaming.md is now wrong — which is the thing that is hard to notice by eye. */
  /* The whole page came down from 777 to 608 on the same heavy run — the road
   * left the default column and the hero card lost its status strip, and the
   * checklist took ~60px of that back as a taller scroller (260 -> 320), which is
   * where the space is worth spending. `#road` is its own source now and is the
   * one that does NOT bound: a 22-stop strip is 1008px wide and 84 tall. */
  /* The whole page grew by the clock card (183px on this fixture): the run card
   * and the clock are `#top` now, the checklist and the ticker `#bottom`, and
   * `#timer` is the clock alone at its own source size. */
  /* +1px on the whole page and `#top`: the rank badge (spec §20) stands a
   * little below the current game's cover and the run card makes room for its overhang. */
  const DOCUMENTED = { '': 716, '#top': 386, '#bottom': 346, '#goals': 346,
    '#road': 116, '#timer': 224 };
  console.log('the shape docs/streaming.md documents');
  write((s) => { s.at++; s.events = []; Object.assign(s, fixture(dir)); s.at = Date.now(); });
  await sleep(1000);
  for (const [hash, label] of [['', 'whole page'], ['#top', '#top'], ['#bottom', '#bottom'],
    ['#goals', '#goals'], ['#road', '#road'], ['#timer', '#timer']]) {
    await page.goto('file://' + path.join(dir, 'overlay.html') + hash);
    await sleep(900);
    const h = await page.evaluate(() =>
      Math.round(document.getElementById('overlay').getBoundingClientRect().height));
    check(label + ' still measures what docs/streaming.md says on a heavy run',
      h === DOCUMENTED[hash], h + 'px, documented ' + DOCUMENTED[hash]);
  }

  /* THE PICTURES ACTUALLY LOAD WHEN THE PAGE IS NOT A file:// DOCUMENT.
   *
   * This is the one check in the file that is not about the page at all — it is
   * about the URLs the producer writes, and it exists because that is what broke
   * on a real stream. The overlay's art used to travel as absolute
   * `file:///…/images2.0/games/x.png`. Chromium treats an absolute file:// URL as
   * a LOCAL RESOURCE LOAD and refuses it from any document that is not itself
   * file://; OBS's browser source does not serve local files as file:// documents,
   * so in OBS — the only place this page is ever used — the text was perfect and
   * EVERY picture was missing. Nothing could see it: double-clicking the page
   * makes it a file:// document, and so did every `page.goto('file://…')` above.
   *
   * So the same fixture is served over http and the images are asked whether they
   * decoded. `naturalWidth` is the question that matters — an <img> with a
   * refused src is still in the DOM, still the size its CSS gives it, and reports
   * 0 there. Serving it also proves the relative form resolves against a base
   * that is not a folder path, which is the property the fix actually relies on. */
  /* #goals IS #bottom WITHOUT THE TICKER, and that is the only difference worth
   * asserting: the ticker is pinned to the foot of the source and would land on
   * a checklist sized to itself. The list must still be there and still walk. */
  console.log('the checklist on its own');
  await page.goto('file://' + path.join(dir, 'overlay.html') + '#goals');
  await sleep(900);
  const only = await page.evaluate(() => ({
    goals: document.querySelectorAll('.goal').length,
    run: !!document.querySelector('.run').getClientRects().length,
    ticker: !!document.querySelector('.ticker').getClientRects().length,
    road: !!document.querySelector('.road').getClientRects().length,
  }));
  check('#goals draws the checklist', only.goals > 0, only.goals + ' rows');
  check('…and nothing else', !only.run && !only.ticker && !only.road,
    JSON.stringify(only));

  /* ------------------------------------------------------------------------
   * THE PER-VIEW PAGES, which are how a split is actually asked for.
   *
   * THE FRAGMENT DOES NOT SURVIVE OBS. Everything this file asserts about `#map`
   * and `#goals` is true in a browser and unreachable in a Browser Source: with
   * "Local file" ticked the field is a path, so the `#` is escaped and never
   * becomes a fragment, and pasting a `file:///…#map` URL into the URL box does
   * not arrive either. The split is baked into a generated file per view instead
   * (ObsCompanion.SPLIT_VIEWS), and THAT is the mechanism a streamer uses — so
   * it is the one that has to be rendered here rather than only reasoned about.
   *
   * The file is built the way the game builds it: overlay.html with one line in
   * front of the script tag. If that rule and ObsCompanion's ever disagree, the
   * GUT side pins the anchor and this side proves the result draws.
   * --------------------------------------------------------------------- */
  console.log('the per-view pages, which is how OBS asks for a split');
  const anchor = '<script src="overlay.js"></script>';
  const pageSrc = fs.readFileSync(path.join(dir, 'overlay.html'), 'utf8');
  check('overlay.html carries the anchor the view pages are built on',
    pageSrc.includes(anchor));
  for (const [file, view] of [['map.html', 'map'], ['goals.html', 'goals']]) {
    fs.writeFileSync(path.join(dir, file), pageSrc.replace(anchor,
      '<script>window.OBS_VIEW = "' + view + '";</script>\n' + anchor));
  }
  await page.setViewportSize(MAP_SIZE);
  await page.goto('file://' + path.join(dir, 'map.html'));
  await sleep(1100);
  const viaFile = await page.evaluate(() => ({
    hash: location.hash,
    rungs: document.querySelectorAll('.rung').length,
    wires: document.querySelectorAll('.wire').length,
    run: !!document.querySelector('.run').getClientRects().length,
    goals: !!document.querySelector('.goals').getClientRects().length,
  }));
  /* THE POINT OF THE WHOLE MECHANISM: no fragment in the URL, and the map draws
   * anyway. A check that allowed a hash here would pass on the broken design. */
  check('map.html draws the map with NO fragment in the url',
    viaFile.hash === '' && viaFile.rungs > 0 && viaFile.wires > 0,
    JSON.stringify(viaFile));
  check('…and nothing else from the column', !viaFile.run && !viaFile.goals,
    JSON.stringify({ run: viaFile.run, goals: viaFile.goals }));
  /* The wires are the half that could plausibly break here and nowhere else:
   * they are measured, and a page that starts life already showing the map takes
   * a different path through applySplit than one switched to it later. */
  check('…with its arrows drawn, not left empty by the first layout',
    viaFile.wires === fixture(dir).route.edges.length,
    viaFile.wires + ' wires');

  await page.setViewportSize({ width: WIDTH, height: HEIGHT });
  await page.goto('file://' + path.join(dir, 'goals.html'));
  await sleep(900);
  const goalsFile = await page.evaluate(() => ({
    goals: document.querySelectorAll('.goal').length,
    run: !!document.querySelector('.run').getClientRects().length,
    ticker: !!document.querySelector('.ticker').getClientRects().length,
  }));
  check('goals.html is the checklist alone, the same as #goals was',
    goalsFile.goals > 0 && !goalsFile.run && !goalsFile.ticker,
    JSON.stringify(goalsFile));

  /* THE FRAGMENT STILL COMBINES, which is why the baked view is UNIONED with the
   * hash rather than replacing it: `map.html#fill` has to be both. */
  await page.goto('file://' + path.join(dir, 'goals.html') + '#fill');
  await sleep(900);
  check('a view page still takes #fill on top of its own view',
    await page.evaluate(() =>
      document.getElementById('overlay').classList.contains('fill')
      && document.getElementById('overlay').classList.contains('only-goals')));

  /* ------------------------------------------------------------------------
   * THE ROUTE MAP, at its own source size.
   *
   * The ladder is the one thing on this page whose geometry is COMPUTED rather
   * than laid out by CSS: the arrows are drawn from measured boxes, and the
   * whole ladder is scaled to fit the panel. Both of those are exactly the kind
   * of thing that works on the machine it was written on and silently draws
   * nothing everywhere else, so all of it is asserted.
   * --------------------------------------------------------------------- */
  console.log('the route map');
  await page.setViewportSize(MAP_SIZE);
  await page.goto('file://' + path.join(dir, 'overlay.html') + '#map');
  await sleep(900);
  const map = await page.evaluate(() => {
    const rungs = [...document.querySelectorAll('.rung')];
    const rows = [...document.querySelectorAll('.map-row')];
    const fit = document.getElementById('map-fit');
    const body = document.getElementById('map-body');
    const wires = [...document.querySelectorAll('.wire')];
    const box = (n) => { const r = n.getBoundingClientRect();
      return { top: r.top, bottom: r.bottom, left: r.left, right: r.right }; };
    return {
      rungs: rungs.length,
      rows: rows.map((r) => r.querySelectorAll('.rung').length),
      wires: wires.length,
      /* Every wire must actually go somewhere: a path whose start and end are
       * the same point is what a rect of zeroes produces, which is what
       * measuring a hidden ladder gives you. */
      degenerate: wires.filter((w) => {
        const r = w.getBoundingClientRect();
        return r.width < 0.5 && r.height < 0.5;
      }).length,
      here: rungs.filter((n) => n.classList.contains('here')).length,
      amulet: rungs.filter((n) => n.classList.contains('amulet')).length,
      rift: rungs.filter((n) => n.classList.contains('rift')).length,
      hereFirst: rungs.length ? rungs[0].classList.contains('here') : false,
      amuletLast: rungs.length
        ? rungs[rungs.length - 1].classList.contains('amulet') : false,
      sub: document.getElementById('map-sub').textContent,
      transform: getComputedStyle(fit).transform,
      ladder: box(document.getElementById('map-rows')),
      panel: box(body),
      run: !!document.querySelector('.run').getClientRects().length,
      goals: !!document.querySelector('.goals').getClientRects().length,
      ticker: !!document.querySelector('.ticker').getClientRects().length,
      pageH: Math.round(document.getElementById('overlay').getBoundingClientRect().height),
    };
  });
  check('#map draws the ladder', map.rungs > 0 && map.rows.length > 1,
    map.rungs + ' rungs in ' + map.rows.length + ' layers');
  /* A LAYER WIDER THAN ONE IS THE POINT OF THIS SOURCE. If the fixture ever
   * collapses to a single column the map has stopped being a map — every check
   * below would still pass on a strip. */
  check('…with layers that are genuinely more than one game wide',
    Math.max(...map.rows) > 1, map.rows.join('/'));
  check('…and nothing else from the column', !map.run && !map.goals && !map.ticker,
    JSON.stringify({ run: map.run, goals: map.goals, ticker: map.ticker }));

  /* THE ARROWS. One per edge, and none of them degenerate — a wire measured off
   * a hidden ladder is a zero-length path, which draws as nothing at all and is
   * invisible in a screenshot review. */
  const edgeCount = fixture(dir).route.edges.length;
  check('every edge is drawn as a wire', map.wires === edgeCount,
    map.wires + ' wires for ' + edgeCount + ' edges');
  check('…and none of them is zero-length', map.degenerate === 0,
    map.degenerate + ' degenerate');

  /* STRAIGHT, AND WITH A HEAD ON IT. These were cubic curves once, which read as
   * wobble rather than as a road — a wire lives entirely inside the gap between
   * two layers and no box is in that gap, so the curve was avoiding a collision
   * that could not happen. And the head is what makes it an ARROW: this graph
   * has a direction, towards the Amulet, and without one the only thing saying
   * so is that the Amulet happens to be on the right. */
  const wires = await page.evaluate(() => {
    const paths = [...document.querySelectorAll('.wire')];
    return {
      curved: paths.filter((p) => /[CSQTA]/i.test(p.getAttribute('d') || '')).length,
      lines: paths.filter((p) => /^M[^A-Za-z]+L[^A-Za-z]+$/.test(
        (p.getAttribute('d') || '').trim())).length,
      headed: paths.filter((p) => p.getAttribute('marker-end')).length,
      /* The marker itself has to exist, or `marker-end` points at nothing and
       * every arrow silently loses its head — which looks exactly like the
       * design before this change. */
      marker: !!document.querySelector('marker#wire-head'),
      headFill: (() => {
        const h = document.querySelector('.wire-head');
        return h ? getComputedStyle(h).fill : '';
      })(),
    };
  });
  check('every wire is a straight line, not a curve',
    wires.curved === 0 && wires.lines === map.wires,
    wires.lines + ' straight of ' + map.wires + ', ' + wires.curved + ' curved');
  check('…and every one of them ends in an arrowhead that exists',
    wires.headed === map.wires && wires.marker,
    wires.headed + ' headed, marker ' + (wires.marker ? 'defined' : 'MISSING'));
  /* The head is a FILL and the line is a STROKE — a marker does not inherit the
   * path's stroke, so the two are painted by different properties and can drift
   * apart into a green line with a black tip. */
  check('…painted the same green as the line it ends',
    wires.headFill === 'rgb(111, 220, 141)', wires.headFill);

  /* …AND ACTUALLY JOINING THE BOXES THEY CLAIM TO JOIN.
   *
   * Every check above passes on a wire drawn in the wrong place: there were
   * eleven of them, they were straight, none was zero-length and each had a
   * head. They simply were not touching anything. `layoutWires` measures the
   * rungs with `getBoundingClientRect()` — screen pixels, every transform above
   * already applied — and then writes those numbers into the SVG's `viewBox`,
   * which is in LAYOUT pixels. It divided the `.map-fit` squeeze back out but
   * not the `.map` stage scale, so on any source that is not exactly the
   * stage's own 2560x1440 the whole bundle was drawn at `--stage-scale` of its
   * proper size, pulled toward the middle of the panel. At the 1920x1080 the
   * docs/streaming.md recommends that is 0.75, and the only size it looked right at was
   * one nobody runs.
   *
   * So this asserts the thing the picture is FOR: a wire starts on the right
   * edge of one rung and ends on the left edge of another. Measured through
   * `getScreenCTM()`, which is the one space the SVG and the boxes share
   * whatever either is transformed by. */
  const joined = await page.evaluate(WIRES_JOIN_RUNGS);
  check('…and every wire actually joins the two rungs it runs between',
    joinsAll(joined), describeJoin(joined));

  /* A SHOP'S BOX WEARS 🛒 ON ITS TOP-RIGHT CORNER, as the in-game map does
   * (RouteLadder.shop_marker): the badge straddles the box's top edge, sits in
   * its right half, carries the mark, and is ringed in its colour. A badge that
   * drifted into the middle of a cover, or off the box entirely, would pass
   * every count above; a box with no shop wears none. */
  const shopKeys = new Set(fixture(dir).route.layers.flat().filter((n) => n.kind)
    .map((n) => n.depth + '|' + n.id));
  const kinds = await page.evaluate((keys) => [...document.querySelectorAll('.rung')].map((n) => {
    const b = n.querySelector('.rung-kind');
    const r = n.getBoundingClientRect();
    const want = keys.includes(n.dataset.key);
    if (!want) return { ok: !b, why: 'a badge on ' + n.dataset.key + ', which has no shop' };
    if (!b) return { ok: false, why: 'no badge on ' + n.dataset.key };
    const k = b.getBoundingClientRect();
    const midY = (k.top + k.bottom) / 2;
    return {
      ok: Math.abs(midY - r.top) <= k.height * 0.6 && k.left >= r.left + r.width / 2
        && k.right <= r.right + 1 && b.textContent.trim().length > 0
        && getComputedStyle(b).borderTopColor === getComputedStyle(b).color,
      why: n.dataset.key + ' badge at ' + Math.round(k.left - r.left) + ','
        + Math.round(midY - r.top) + ' of a ' + Math.round(r.width) + 'px box',
    };
  }), [...shopKeys]);
  check('every shop\'s box wears 🛒 on its top-right corner, and no other box does',
    shopKeys.size > 0 && kinds.length === map.rungs && kinds.every((k) => k.ok),
    (kinds.find((k) => !k.ok) || { why: kinds.length + ' badges' }).why);

  /* …AND THE LAYERS ARE SPREAD, as the in-game map's are: a layer's games take
   * the whole column rather than a clump in its middle. Measured on the
   * fixture's two-game layer against the three-game one — spread, the two-game
   * layer covers most of the height the three-game one does. */
  const spread = await page.evaluate(() => {
    const extent = (row) => {
      const rs = [...row.querySelectorAll('.rung')].map((n) => n.getBoundingClientRect());
      return Math.max(...rs.map((r) => r.bottom)) - Math.min(...rs.map((r) => r.top));
    };
    const rows = [...document.querySelectorAll('.map-row')];
    const three = rows.find((r) => r.children.length === 3);
    const two = rows.find((r) => r.children.length === 2);
    return three && two ? { three: extent(three), two: extent(two),
      body: document.getElementById('map-body').getBoundingClientRect().height } : null;
  });
  check('each layer is spread down the column, not clumped in its middle',
    spread && spread.two > spread.three * 0.5 && spread.three > spread.body * 0.5,
    JSON.stringify(spread));

  /* THE THREE RUNGS THAT ARE NOT JUST A GAME ON THE WAY, and their ORDER: the
   * game under your feet is the root and the Amulet is the last thing on the
   * road. A ladder drawn upside down would satisfy every count above. */
  check('here, the Amulet and the rift are each marked once',
    map.here === 1 && map.amulet === 1 && map.rift === 1,
    JSON.stringify({ here: map.here, amulet: map.amulet, rift: map.rift }));
  check('…with you at the top and the Amulet at the foot',
    map.hereFirst && map.amuletLast,
    JSON.stringify({ hereFirst: map.hereFirst, amuletLast: map.amuletLast }));

  /* THE DESTINATION IS NAMED ON THE MAP ITSELF. This source is shown ALONE, so
   * a ladder with no destination on it is a diagram of nothing. */
  check('the distance and the destination are on the map',
    /3 games to .*Tears of the Kingdom/.test(map.sub), map.sub);

  check('the whole ladder lands inside the panel',
    map.ladder.bottom <= map.panel.bottom + 1 && map.ladder.top >= map.panel.top - 1
      && map.ladder.right <= map.panel.right + 1 && map.ladder.left >= map.panel.left - 1,
    JSON.stringify({ ladder: [Math.round(map.ladder.right), Math.round(map.ladder.bottom)],
      panel: [Math.round(map.panel.right), Math.round(map.panel.bottom)] }));
  check('the map source is filled, not content-height',
    map.pageH === MAP_SIZE.height, map.pageH + ' of ' + MAP_SIZE.height);

  /* THE LADDER GROWS INTO THE SOURCE IT IS GIVEN, and this is the check the
   * whole layout exists for.
   *
   * It used to be a flat 152px rung with a fit that only ever scaled DOWN, so a
   * 1920x1080 source drew exactly the ladder a 640x720 one did and surrounded it
   * with a thousand pixels of empty card — going full screen made the map WORSE,
   * not better, and nothing here noticed because every assertion was about the
   * ladder being inside the panel, which an under-sized ladder satisfies
   * beautifully. So the assertion is that the rung, the cover and the NAME are
   * all materially bigger at 1920x1080 than at 640x720, and that the ladder
   * genuinely fills the room rather than huddling in the middle of it. */
  const sizeAt = async (size) => {
    await page.setViewportSize(size);
    await sleep(700);
    return page.evaluate(() => {
      const rung = document.querySelector('.rung');
      const name = document.querySelector('.rung-name');
      const img = document.querySelector('.rung > img');
      const rows = document.getElementById('map-rows').getBoundingClientRect();
      const body = document.getElementById('map-body').getBoundingClientRect();
      return {
        rung: Math.round(rung.getBoundingClientRect().width),
        cover: Math.round(img.getBoundingClientRect().width),
        /* MEASURED ON SCREEN, NOT IN CSS. The name's type is a fraction of the
         * rung and the rung is now solved into a FIXED stage (see MAP_STAGE), so
         * `getComputedStyle().fontSize` is the same number at every source size —
         * it is a layout value and the stage's transform is not part of it. What
         * this check has always been about is whether the name is bigger for the
         * viewer, and the drawn rect is the only thing that answers that. */
        name: Math.round(name.getBoundingClientRect().height),
        fillW: rows.width / body.width,
        fillH: rows.height / body.height,
      };
    });
  };
  const small = await sizeAt(MAP_SMALL);
  const full = await sizeAt(MAP_SIZE);
  check('a full-screen source draws a materially bigger ladder',
    full.rung > small.rung * 1.4 && full.cover > small.cover * 1.4,
    'rung ' + small.rung + '->' + full.rung + 'px, cover ' + small.cover
      + '->' + full.cover + 'px');
  check('…and the names grow with it, which is the point',
    full.name > small.name * 1.4, small.name + 'px -> ' + full.name + 'px');
  /* At least 70% of one axis. A ladder that fits but uses a third of the source
   * is the exact failure this pass is about. */
  check('…and it fills the source rather than huddling in the middle of it',
    Math.max(full.fillW, full.fillH) > 0.7,
    (full.fillW * 100).toFixed(0) + '% wide, ' + (full.fillH * 100).toFixed(0) + '% tall');

  /* THE STAGE: the map is LAID OUT at a fixed size and SCALED into the source.
   *
   * This is what makes it the one source here you can zoom in OBS. A ladder
   * solved into the source's own pixels renders small in a small source, and
   * cranking that source up in OBS then enlarges small pixels — the check above
   * ("materially bigger at 1920 than at 640") is satisfied by exactly that
   * behaviour, so it cannot tell the two apart. What separates them is the
   * LAYOUT size: the stage's own box, and the rung within it, must come out
   * IDENTICAL at both source sizes, with only the transform between them.
   *
   * `clientWidth` is layout and ignores transforms; `getBoundingClientRect` is
   * what the viewer actually sees. Reading both is the whole test. */
  const stageAt = async (size) => {
    await page.setViewportSize(size);
    await sleep(700);
    return page.evaluate(() => {
      const map = document.querySelector('.map');
      const rung = document.querySelector('.rung');
      const r = map.getBoundingClientRect();
      const cs = getComputedStyle(map);
      return {
        /* `offsetWidth`, not `clientWidth`: the card has a 1px border and
         * `clientWidth` leaves it out, which would read as a 2558px stage. */
        layout: [map.offsetWidth, map.offsetHeight],
        drawn: [Math.round(r.width), Math.round(r.height)],
        rungLayout: Math.round(parseFloat(cs.getPropertyValue('--rung'))
          || parseFloat(getComputedStyle(document.getElementById('map-fit'))
            .getPropertyValue('--rung'))),
        /* Nothing may hang off the source: an overflowing stage is what puts
         * scrollbars on a browser source. */
        overflow: Math.max(0, Math.round(r.right - window.innerWidth),
          Math.round(r.bottom - window.innerHeight),
          Math.round(-r.left), Math.round(-r.top)),
        scrollW: document.documentElement.scrollWidth,
      };
    });
  };
  const stageSmall = await stageAt(MAP_SMALL);
  const stageFull = await stageAt(MAP_SIZE);
  check('the map is laid out on a fixed stage, whatever the source is',
    stageFull.layout[0] === MAP_STAGE.width && stageFull.layout[1] === MAP_STAGE.height
      && stageSmall.layout[0] === MAP_STAGE.width
      && stageSmall.layout[1] === MAP_STAGE.height,
    JSON.stringify({ small: stageSmall.layout, full: stageFull.layout }));
  check('…so the ladder is rendered at the same size in both, and only scaled',
    stageSmall.rungLayout === stageFull.rungLayout && stageFull.rungLayout > 0,
    stageSmall.rungLayout + 'px vs ' + stageFull.rungLayout + 'px of stage');
  check('…and the whole stage lands inside the source rather than overflowing it',
    stageFull.overflow <= 1 && stageSmall.overflow <= 1
      && stageFull.scrollW <= MAP_SIZE.width,
    JSON.stringify({ small: stageSmall.overflow, full: stageFull.overflow,
      scrollW: stageFull.scrollW }));
  /* A 16:9 source takes the whole width of a 16:9 stage. This is the promise the
   * docs/streaming.md makes about matching the aspect, and the reason the scale is a single
   * `min` rather than two. */
  check('…filling a source of the same aspect edge to edge',
    Math.abs(stageFull.drawn[0] - MAP_SIZE.width) <= 1
      && Math.abs(stageFull.drawn[1] - MAP_SIZE.height) <= 1,
    stageFull.drawn.join('x') + ' drawn into ' + MAP_SIZE.width + 'x' + MAP_SIZE.height);

  /* LEFT TO RIGHT: distance on the LONG axis. A ladder that ran top-to-bottom
   * would satisfy every size check above and still waste the 16:9 it is drawn
   * for, so the direction is asserted rather than assumed. */
  const flow = await page.evaluate(() => {
    const here = document.querySelector('.rung.here').getBoundingClientRect();
    const amulet = document.querySelector('.rung.amulet').getBoundingClientRect();
    return { dx: Math.round(amulet.left - here.left),
      dy: Math.round(Math.abs(amulet.top - here.top)) };
  });
  check('the road runs left to right, you on the left and the Amulet on the right',
    flow.dx > 0 && flow.dx > flow.dy, JSON.stringify(flow));
  await page.setViewportSize(MAP_SIZE);
  await sleep(500);

  /* THE EMPTY STATES ARE TWO DIFFERENT SENTENCES, and neither is a blank panel
   * — which is what a viewer reads as a broken source. */
  write((s) => { s.at++; s.route = { layers: [], edges: [], dropped: 0,
    arrived: true }; });
  await sleep(900);
  const arrived = await page.evaluate(() => ({
    note: document.getElementById('map-note').textContent,
    shown: getComputedStyle(document.getElementById('map-note')).display !== 'none',
    rungs: document.querySelectorAll('.rung').length,
  }));
  check('standing on the Amulet says so instead of drawing nothing',
    arrived.shown && /under your feet/.test(arrived.note) && arrived.rungs === 0,
    JSON.stringify(arrived));
  write((s) => { s.at++; s.route = { layers: [], edges: [], dropped: 0,
    arrived: false }; });
  await sleep(900);
  check('…and a dead end says THAT instead, which is a different fact',
    /No road/.test(await page.evaluate(() =>
      document.getElementById('map-note').textContent)));

  /* A TRIMMED FAR END IS SAID OUT LOUD. `_route` keeps the near layers, so what
   * a trim loses is the approach to the Amulet — the difference between a map
   * that is short and a map that is wrong. */
  write((s) => { s.at++; s.route = Object.assign({}, fixture(dir).route, { dropped: 3 }); });
  await sleep(900);
  const trimmed = await page.evaluate(() => ({
    note: document.getElementById('map-note').textContent,
    rungs: document.querySelectorAll('.rung').length,
  }));
  check('a trimmed route says how much of itself is missing',
    /\+3 more layers/.test(trimmed.note) && trimmed.rungs > 0,
    JSON.stringify(trimmed));

  /* THE WIRES SURVIVE A RESIZE. They are drawn from measured boxes, so a source
   * the streamer stretches is the case where they silently stay where they
   * were — pointing at nothing.
   *
   * ASSERTED AS "STILL JOINED", NOT AS "THE PATH DATA CHANGED". It used to be
   * the latter, and that was a proxy for the real thing which the stage has
   * since made WRONG: the ladder is solved into a fixed 2560x1440 stage and the
   * source only scales it, so a correct `d` is now the SAME string at every
   * source size, and the old check could only pass while the stage scale was
   * leaking into the wire coordinates — i.e. exactly while they were broken. It
   * went green on the bug and red on the fix, which is the whole hazard of
   * asserting on a proxy. What matters is that the arrows still land on the
   * boxes after the resize, so that is what this asks now, at a source size the
   * map is deliberately never measured at anywhere else. */
  write((s) => { s.at++; s.route = fixture(dir).route; });
  await sleep(900);
  await page.setViewportSize({ width: 900, height: 720 });
  await sleep(600);
  const resized = await page.evaluate(WIRES_JOIN_RUNGS);
  const stillStraight = await page.evaluate(() =>
    [...document.querySelectorAll('.wire')].filter((w) => {
      const r = w.getBoundingClientRect();
      return r.width < 0.5 && r.height < 0.5;
    }).length);
  check('the wires still join their rungs after the source is resized',
    joinsAll(resized) && stillStraight === 0,
    describeJoin(resized) + ', ' + stillStraight + ' degenerate');
  await page.setViewportSize({ width: WIDTH, height: HEIGHT });
  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(700);

  /* ------------------------------------------------------------------------
   * THE TEXT HOLDS ITS GROUND OVER ANY CAPTURE.
   *
   * WHY THIS SAMPLES PIXELS INSTEAD OF DOING THE ARITHMETIC. The old page was a
   * near-opaque card, so a WCAG ratio of the text colour against the composited
   * CARD was a fair description of it, and that is where the 4.73 in the docs
   * came from — computed by hand, never asserted here. Two things are wrong with
   * carrying that forward. It was never re-derived after the palette moved:
   * recomputing the same model over today's tokens gives 4.66 for the worst TEXT
   * colour (`--faint`), not 4.73 — the 4.73 belonged to an earlier palette and
   * had been quoted in three documents since. (The lowest token of any kind was
   * `--unbeaten` at 4.06, but that one is a border on the road's thumbnails and
   * never text, so the 4.5 text bar never applied to it; against the 3:1 bar for
   * non-text it passes.) And the model itself is now wrong outright — at 0.12
   * alpha the text is not read against the card, it is read against its own halo,
   * and arithmetic on the card alone scores a page that looks fine at 2.6.
   *
   * AND THE COMPOSITING HAS TO HAPPEN THE WAY OBS DOES IT, which is the second
   * thing this check got wrong and the more expensive one. The obvious way to
   * put a capture behind the page is to set `document.body.background` — and
   * that is what this did, and what the hand-computed 4.73 before it assumed.
   * OBS DOES NOT WORK THAT WAY. A browser source renders to a TRANSPARENT
   * texture and OBS composites the scene behind it afterwards, so inside the
   * page there is nothing behind the cards at all. Measured: screenshot the page
   * with `omitBackground` and the card pixels come back at alpha 0.122 against a
   * `--card-bg` of 0.12 — `backdrop-filter` contributed exactly nothing.
   *
   * That invalidated every contrast number this page has ever had, in both
   * directions: with a background inside the page the worst text measured 4.96,
   * and composited the way OBS does it, 3.00. The filter has never darkened
   * anybody's stream; it only ever darkened the white page behind a
   * double-clicked overlay.html, which is why the design looked right to
   * everyone who checked it that way.
   *
   * So: screenshot with `omitBackground` to get the texture OBS gets, composite
   * it over each capture HERE, and sample that. For each text element take its
   * box, split the pixels by luminance into glyph and ground, and take the WCAG
   * ratio between them. That is a PROXY and is documented as one — there is no
   * single flat ground behind a haloed glyph — but it is measured on what the
   * viewer sees, and it moves the moment the halo, the card or a palette colour
   * does.
   * --------------------------------------------------------------------- */
  console.log('the text holds its ground over any capture');
  const CAPTURES = [['dark', [16, 16, 20]], ['mid', [124, 124, 128]],
    ['bright', [246, 246, 250]]];

  /* ONE SAMPLER, RUN OVER EVERY SOURCE THAT HAS TEXT OF ITS OWN. It used to be
   * a straight-line block that only ever looked at the default page, which was
   * fine while the default page was the only place text lived. It is not: the
   * route map is its own browser source at its own size, and its rungs and
   * heading never appear on the default page at all — a `display: none` ladder
   * has no rects, so sampling it there measures nothing and reports success. */
  async function worstText(hash, selectors, size) {
    if (size) await page.setViewportSize(size);
    await page.goto('file://' + path.join(dir, 'overlay.html') + hash);
    await sleep(700);
    const shot = { w: (size || {}).width || WIDTH, h: (size || {}).height || HEIGHT };
    const texture = decodePng(await page.screenshot({ omitBackground: true,
      clip: { x: 0, y: 0, width: shot.w, height: Math.min(shot.h, 720) } }));
    const boxes = await page.evaluate(sampleBoxes, selectors);
    let ratio = Infinity, where = 'nothing sampled';
    for (const [name, capture] of CAPTURES) {
      const composited = compositeOver(texture, capture);
      for (const b of boxes) {
        const r = glyphContrast(composited, b);
        if (r && r < ratio) { ratio = r; where = b.sel + ' over ' + name; }
      }
    }
    return { ratio, where, boxes: boxes.length, bpp: texture.bpp };
  }

  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(700);
  /* CLIPPED TO THE WHOLE COLUMN, not to a fixed 520. It WAS 520 — comfortably
   * past the page's height at the time — and the clock card pushed the checklist
   * past it, at which point `.goal .text` was being sampled against pixels the
   * screenshot did not contain and reported 1.6:1 over a bright capture. A
   * sampler that silently reads outside its own texture is worse than no
   * sampler, so the clip follows the page. */
  const columnH = await page.evaluate(() => Math.ceil(
    document.getElementById('overlay').getBoundingClientRect().height));
  const texture = decodePng(await page.screenshot({ omitBackground: true,
    clip: { x: 0, y: 0, width: WIDTH, height: Math.min(HEIGHT, columnH) } }));
  check('the page hands OBS a transparent texture, not an opaque one',
    texture.bpp === 4, texture.bpp + ' bytes per pixel');
  /* THE DEFAULT COLUMN'S TEXT. `.lookup` and `.goals-label` are in here for a
   * reason: the chat command is 12px in the accent colour and is the one line
   * on this page a viewer is expected to read character by character and type,
   * which is a stricter job than any other text here does. If a future pass
   * dims the accent or lightens the card, this is what notices.
   *
   * The map's rungs are NOT here — they are `display: none` on this page and
   * would sample nothing at all. They get their own pass below, at their own
   * source size. */
  const boxes = await page.evaluate(sampleBoxes,
    ['.now-game', '.dest-game', '#hops', '#now-label', '.lookup', '.goals-label',
      '.bar-text', '.cost-label', '.cost-total', '.goal .text', '.goal .who']);
  let worstRatio = Infinity, worstWhere = '';
  for (const [name, capture] of CAPTURES) {
    const shot = compositeOver(texture, capture);
    for (const b of boxes) {
      const r = glyphContrast(shot, b);
      if (r && r < worstRatio) { worstRatio = r; worstWhere = b.sel + ' over ' + name; }
    }
  }
  /* 4.5 is AA for body text, and the page clears it by sampling rather than by
   * assertion — if a future pass lightens the card, weakens the halo or dims a
   * palette colour, this is the check that notices. */
  check('the worst text on the page is still legible over any capture',
    worstRatio >= 4.5, worstRatio.toFixed(2) + ':1 — ' + worstWhere);

  /* THE MAP'S OWN SOURCE, SAMPLED AT ITS OWN SIZE. Its text is nowhere on the
   * default page, so without this pass the ladder could go unreadable over a
   * bright capture and every check here would still be green. A rung's name is
   * the half of the map a viewer can act on — it is what they would search —
   * and `.rung-tag` is 10px, the smallest type anywhere on this page. */
  const mapText = await worstText('#map',
    ['.map-sub', '#map-rows .rung-name', '#map-rows .rung-tag', '.map .label'],
    MAP_SIZE);
  check('the map sampled something at all', mapText.boxes > 0,
    mapText.boxes + ' text boxes');
  check('…and its worst text is legible over any capture too',
    mapText.ratio >= 4.5, mapText.ratio.toFixed(2) + ':1 — ' + mapText.where);
  await page.setViewportSize({ width: WIDTH, height: HEIGHT });

  console.log('the art loads from a page that is not a file:// document');
  const server = http.createServer((req, res) => {
    const rel = decodeURIComponent(req.url.split('?')[0]).replace(/^\/+/, '');
    const file = path.join(dir, rel);
    if (!file.startsWith(dir) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      res.writeHead(404); res.end(); return;
    }
    const type = { '.html': 'text/html', '.css': 'text/css', '.js': 'text/javascript',
      '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg' }[path.extname(file)];
    res.writeHead(200, { 'Content-Type': type || 'application/octet-stream' });
    res.end(fs.readFileSync(file));
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  await page.goto('http://127.0.0.1:' + server.address().port + '/overlay.html');
  await sleep(1200);
  const art = await page.evaluate(() => {
    const imgs = [...document.querySelectorAll('img[src]')];
    return { total: imgs.length,
      broken: imgs.filter((i) => !i.complete || i.naturalWidth === 0).map((i) => i.getAttribute('src')),
      absolute: imgs.map((i) => i.getAttribute('src')).filter((s) => /^[a-z]+:/i.test(s)) };
  });
  check('the page draws some art at all', art.total > 0, art.total + ' <img> with a src');
  check('every picture decoded', art.broken.length === 0,
    art.broken.length + ' broken: ' + art.broken.slice(0, 3).join(', '));
  check('no art url carries a scheme — they are all relative to the page',
    art.absolute.length === 0, art.absolute.slice(0, 3).join(', '));
  await new Promise((r) => server.close(r));

  /* ---------------------------------------------------------------------
   * ROGUELIKE RADIO (docs/roguelike-radio.md). The game keeps the time and the
   * page follows it, and only radio.html makes a sound — every view is the same
   * page, so without that rule a scene with three of them plays the music three
   * times over. All of it is behaviour of a real <audio> element, which GUT
   * cannot see.
   * --------------------------------------------------------------------- */
  console.log('roguelike radio');
  fs.mkdirSync(path.join(dir, 'radio'), { recursive: true });
  fs.writeFileSync(path.join(dir, 'radio', 'tone.wav'), toneWav(30));
  fs.writeFileSync(path.join(dir, 'radio.html'), pageSrc.replace(anchor,
    '<script>window.OBS_VIEW = "radio";</script>\n' + anchor));
  const radioOn = (over) => ({
    output: 'obs', playing: true, seq: 1, volume: 0.5, station: '',
    src: 'radio/tone.wav', offset: 10, since: Date.now() / 1000, duration: 30,
    song: { title: 'No Escape', artist: 'Darren Korb', album: 'Hades OST',
      year: 2020, game: 'Hades', tags: ['boss'] },
    art: state.now && state.now.cover ? state.now.cover : '',
    ...over,
  });
  const radioReading = () => page.evaluate(() => {
    const a = document.getElementById('radio-audio');
    const vis = (sel) => {
      const n = document.querySelector(sel);
      return !!n && n.getBoundingClientRect().height > 0;
    };
    return { paused: a.paused, t: a.currentTime, volume: a.volume,
      card: vis('.card.radio'), run: vis('.run'), goals: vis('.goals'),
      timer: vis('.timer'), offline: vis('.offline'),
      title: document.getElementById('radio-title').textContent,
      meta: document.getElementById('radio-meta').textContent };
  });
  const savedState = state.state;

  write((s) => { s.at += 1; s.radio = radioOn({}); });
  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(1200);
  let r = await radioReading();
  check('the default page has no radio card', !r.card, JSON.stringify(r));
  check('…and does not play the music — radio.html is the only speaker', r.paused);

  /* ON THE MENU, where most of a stream's music plays: no run, and the card
   * must stand anyway, alone. */
  write((s) => { s.at += 1; s.state = 'idle'; s.radio = radioOn({ since: Date.now() / 1000 }); });
  await page.goto('file://' + path.join(dir, 'radio.html'));
  await sleep(1500);
  r = await radioReading();
  check('radio.html draws the now-playing card on the menus, and nothing else',
    r.card && !r.run && !r.goals && !r.timer && !r.offline, JSON.stringify(r));
  check('…with the song and where it is from',
    r.title === 'No Escape' && r.meta.includes('2020') && r.meta.includes('Hades'),
    r.title + ' / ' + r.meta);
  check('…and plays it', !r.paused, 'paused=' + r.paused);
  check('…from where the game says it is, not from the top',
    r.t >= 10 && r.t < 14, r.t.toFixed(2) + 's');
  check('…at the game\'s volume', Math.abs(r.volume - 0.5) < 0.01, r.volume);

  /* THE LEARNED GAIN (Radio.gd, "Loudness"): a song the game measured as loud
   * plays quieter by its gain; a quiet one is raised only as far as 1. */
  write((s) => { s.at += 1; s.state = 'idle'; s.radio = radioOn({ since: Date.now() / 1000, gain_db: -6 }); });
  await sleep(1000);
  r = await radioReading();
  check('a song learned as loud is turned down by its gain',
    Math.abs(r.volume - 0.5 * Math.pow(10, -6 / 20)) < 0.01, r.volume);
  write((s) => { s.at += 1; s.state = 'idle'; s.radio = radioOn({ since: Date.now() / 1000, gain_db: 8, volume: 0.9 }); });
  await sleep(1000);
  r = await radioReading();
  check('…and a quiet one raised no further than full volume', Math.abs(r.volume - 1) < 0.001, r.volume);
  write((s) => { s.at += 1; s.state = 'idle'; s.radio = radioOn({ since: Date.now() / 1000 }); });
  await sleep(600);

  write((s) => { s.at += 1; s.radio = radioOn({ playing: false, seq: 2, offset: 4 }); });
  await sleep(1000);
  r = await radioReading();
  check('pause in the game pauses the page, where the game paused it',
    r.paused && Math.abs(r.t - 4) < 0.5, 'paused=' + r.paused + ' t=' + r.t.toFixed(2));

  write((s) => { s.at += 1; s.radio = radioOn({ seq: 3, offset: 0, since: Date.now() / 1000 }); });
  await sleep(1000);
  r = await radioReading();
  check('a restart (Back) seeks to the top even on the same track',
    !r.paused && r.t < 2.5, 't=' + r.t.toFixed(2));

  const starred = () => page.evaluate(() => {
    const t = document.getElementById('radio-title');
    return getComputedStyle(t, '::before').content;
  });
  check('a song that is not a favourite has no star', (await starred()) === 'none',
    await starred());
  write((s) => { s.at += 1; s.radio = radioOn({ seq: 3, offset: 0, since: Date.now() / 1000,
    song: { title: 'Tone', artist: 'Test', album: '', year: 0, game: 'Hades', tags: [], favorite: true } }); });
  await sleep(1000);
  check('a favourite shows the star before its title', (await starred()).includes('★'),
    await starred());

  write((s) => { s.at += 1; s.radio = radioOn({ output: 'game', seq: 4 }); });
  await sleep(1000);
  r = await radioReading();
  check('playing from the game window silences the page', r.paused);

  write((s) => { s.at += 1; s.radio = { output: 'obs', playing: false, seq: 5, volume: 0.5, station: '' }; });
  await sleep(1000);
  r = await radioReading();
  check('with nothing to play the card goes rather than standing empty',
    !r.card && r.paused, JSON.stringify(r));

  write((s) => { s.at += 1; s.state = savedState; delete s.radio; });

  const shot = path.join(dir, 'overlay.png');
  await page.goto('file://' + path.join(dir, 'overlay.html'));
  await sleep(900);
  await page.screenshot({ path: shot, fullPage: true });
  console.log('\nscreenshot: ' + shot);

  await browser.close();
  console.log(failures === 0 ? '\nall checks passed' : '\n' + failures + ' check(s) failed');
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((e) => { console.error(e); process.exit(2); });
