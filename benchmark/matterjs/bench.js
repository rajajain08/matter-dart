#!/usr/bin/env node
// The matter_dart benchmark scenes in Matter.js, under Node or in a browser.
//
//   dart run benchmark/tool/export_scenes.dart benchmark/.cache/scenes.json
//   MATTER_JS=/path/to/node_modules/matter-js node benchmark/matterjs/bench.js --scenes benchmark/.cache/scenes.json
//
// Without MATTER_JS (or --matter <path>) the copy in benchmark/matterjs/node_modules is used; install it with
// `npm install` in this folder (matter-js 0.20.0, and 0.17.1 under the name matter-js-0.17).
//
// Options:
//   --scenes <file>   the JSON written by export_scenes.dart (required)
//   --matter <path>   the matter-js package to load
//   --runs <n>        timed runs per scene, the median is reported (default 5)
//   --only a,b        only these scenes
//   --no-capacity     skip the search for the largest scene that fits a frame
//
// In a browser, index.html loads matter.js, this file and scenes.json from its own folder and calls runBenchmark;
// `benchmark/run_all.sh` puts those files together and opens the page in headless Chrome, the browser the
// matter_dart web builds are measured in.
//
// The scenes are read from the JSON, so Matter.js gets exactly the bodies matter_dart gets. Timing follows
// example/lib/benchmark/harness.dart line by line: fresh world per run, untimed warm-up frames, one clock around
// the timed frames. Matter.js has no true circles: Bodies.circle makes a polygon of 10 to 14 sides for these radii.
'use strict';

// Runs the benchmark. `Matter` is the library, `exported` the parsed scenes file, `now` a clock in milliseconds,
// `mode` what to call the runtime in the results.
function runBenchmark({ Matter, exported, runs = 5, only = null, capacity = true, now, mode, log = console.log }) {
const { Engine, Bodies, Body, Composite, Constraint } = Matter;
const engineName = `Matter.js ${Matter.version}`;
const frameDelta = 1000 / 60;

// --- Scenes -----------------------------------------------------------------------------------------------------

const KINDS = ['circle', 'box', 'polygon', 'compound'];

// SceneSpec.checksum, on the parsed JSON: proves this harness simulates the scene the Dart harnesses simulate.
function checksum(scene) {
  let sum = scene.width * 3 + scene.height * 7 + (scene.sleeping ? 11 : 0) + scene.subSteps * 13;
  let index = 0;
  const add = (numbers) => {
    for (const value of numbers) {
      index++;
      sum += value * (1 + (index % 17));
    }
  };
  for (const b of scene.bodies) {
    const numbers = [
      KINDS.indexOf(b.kind),
      b.x,
      b.y,
      b.radius || 0,
      b.width || 0,
      b.height || 0,
      b.sides || 0,
      b.friction === undefined ? -1 : b.friction,
      b.restitution === undefined ? -1 : b.restitution,
      b.isStatic ? 1 : 0,
      b.group || 0,
      b.fixedRotation ? 1 : 0,
    ];
    for (const part of b.parts || []) numbers.push(part[0], part[1], part[2], part[3]);
    add(numbers);
  }
  for (const c of scene.constraints) add([c.bodyA, c.bodyB, c.ax, c.ay, c.bx, c.by, c.length, c.stiffness]);
  return sum.toFixed(3);
}

// Park-Miller generator and the `rain` scene, ported from scenes.dart for the capacity search, which needs scenes
// of any size. `verifyPort` checks the port against the exported scenes.
class Lcg {
  constructor(seed) {
    this.state = seed % 2147483647 === 0 ? 1 : seed % 2147483647;
  }
  nextDouble() {
    this.state = (this.state * 48271) % 2147483647;
    return this.state / 2147483647;
  }
  nextInt(max) {
    return Math.floor(this.nextDouble() * max);
  }
}

function walls(width, height) {
  return [
    { kind: 'box', x: width / 2, y: height + 25, width: width + 100, height: 50, isStatic: true },
    { kind: 'box', x: width / 2, y: -25, width: width + 100, height: 50, isStatic: true },
    { kind: 'box', x: -25, y: height / 2, width: 50, height: height, isStatic: true },
    { kind: 'box', x: width + 25, y: height / 2, width: 50, height: height, isStatic: true },
  ];
}

function rain(kind, n, seed, { sleeping = false, subSteps = 1 } = {}) {
  const rng = new Lcg(seed);
  const cell = kind === 'circles' ? 30 : 34;
  const margin = 20;
  const columns = Math.max(1, Math.floor(Math.sqrt((n * 10) / 7)));
  const rows = Math.ceil(n / columns);
  const bodies = [];
  for (let i = 0; i < n; i++) {
    const cx = margin + ((i % columns) + 0.5) * cell;
    const cy = margin + (Math.floor(i / columns) + 0.5) * cell;
    const circle = kind === 'circles' || (kind === 'mixed' && i % 2 === 0);
    if (circle) {
      const r = 6 + rng.nextDouble() * 8;
      const x = cx + (rng.nextDouble() - 0.5) * (cell - 2 * r);
      const y = cy + (rng.nextDouble() - 0.5) * (cell - 2 * r);
      bodies.push({ kind: 'circle', x, y, radius: r, friction: 0.05, restitution: 0.4 });
    } else {
      const s = 14 + rng.nextDouble() * 18;
      const x = cx + (rng.nextDouble() - 0.5) * (cell - s);
      const y = cy + (rng.nextDouble() - 0.5) * (cell - s);
      const shape = rng.nextInt(10);
      bodies.push(
        shape < 5
          ? { kind: 'box', x, y, width: s, height: s, friction: 0.3 }
          : { kind: 'polygon', x, y, sides: 3 + shape - 5, radius: s / 2, friction: 0.3 }
      );
    }
  }
  const width = columns * cell + 2 * margin;
  const height = rows * cell + 2 * margin;
  return {
    name: `${kind}-${n}`,
    width,
    height,
    sleeping,
    subSteps,
    warmup: 240,
    steps: 240,
    bodies,
    walls: walls(width, height),
    constraints: [],
  };
}

function verifyPort(scenes) {
  const checks = [
    ['circles-1000', () => rain('circles', 1000, 11)],
    ['polygons-1000', () => rain('polygons', 1000, 14)],
    ['pile-2000-sleeping', () => rain('mixed', 2000, 16, { sleeping: true })],
  ];
  for (const [name, make] of checks) {
    const exported = scenes.find((scene) => scene.name === name);
    if (!exported) continue;
    if (checksum(make()) !== exported.checksum) {
      throw new Error(`The JavaScript port of rain() no longer matches scenes.dart (scene ${name}).`);
    }
  }
}

// --- Building a world -------------------------------------------------------------------------------------------

function buildBody(spec) {
  const options = {};
  if (spec.friction !== undefined) options.friction = spec.friction;
  if (spec.restitution !== undefined) options.restitution = spec.restitution;
  if (spec.isStatic) options.isStatic = true;
  if (spec.group) options.collisionFilter = { group: spec.group };
  if (spec.fixedRotation) options.inertia = Infinity;
  switch (spec.kind) {
    case 'circle':
      return Bodies.circle(spec.x, spec.y, spec.radius, options);
    case 'box':
      return Bodies.rectangle(spec.x, spec.y, spec.width, spec.height, options);
    case 'polygon':
      return Bodies.polygon(spec.x, spec.y, spec.sides, spec.radius, options);
    case 'compound':
      options.parts = spec.parts.map((p) => Bodies.rectangle(spec.x + p[0], spec.y + p[1], p[2], p[3]));
      return Body.create(options);
    default:
      throw new Error(`unknown body kind ${spec.kind}`);
  }
}

// Same order as matter_dart: bodies are created first, then the walls; the walls are added to the world first.
function buildWorld(scene) {
  const engine = Engine.create({ enableSleeping: scene.sleeping });
  const bodies = scene.bodies.map(buildBody);
  const wallBodies = scene.walls.map(buildBody);
  Composite.add(engine.world, [...wallBodies, ...bodies]);
  for (const c of scene.constraints) {
    Composite.add(
      engine.world,
      Constraint.create({
        bodyA: c.bodyA < 0 ? undefined : bodies[c.bodyA],
        bodyB: bodies[c.bodyB],
        pointA: { x: c.ax, y: c.ay },
        pointB: { x: c.bx, y: c.by },
        length: c.length,
        stiffness: c.stiffness,
      })
    );
  }
  const dynamic = bodies.filter((body) => !body.isStatic);
  const subSteps = scene.subSteps;
  const delta = frameDelta / subSteps;
  return {
    engine,
    dynamic,
    step() {
      // Matter.js has no sub-steps inside Engine.update: several shorter updates are the same thing.
      for (let i = 0; i < subSteps; i++) Engine.update(engine, delta);
    },
  };
}

// --- Measuring --------------------------------------------------------------------------------------------------

const round = (value, digits) => (Number.isFinite(value) ? Number(value.toFixed(digits)) : -1);

function median(values) {
  const sorted = [...values].sort((a, b) => a - b);
  const mid = sorted.length >> 1;
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

function measureStats(scene, world) {
  const n = world.dynamic.length;
  const before = world.dynamic.map((body) => [body.position.x, body.position.y]);
  world.step();
  let inside = 0;
  let finite = true;
  let sumY = 0;
  let maxMove = 0;
  let sumMove = 0;
  const heights = [];
  for (let i = 0; i < n; i++) {
    const { x, y } = world.dynamic[i].position;
    if (!Number.isFinite(x) || !Number.isFinite(y)) {
      finite = false;
      heights.push(0);
      continue;
    }
    if (x >= 0 && x <= scene.width && y >= 0 && y <= scene.height) inside++;
    const height = (scene.height - y) / scene.height;
    heights.push(height);
    sumY += height;
    const move = Math.hypot(x - before[i][0], y - before[i][1]);
    if (move > maxMove) maxMove = move;
    sumMove += move;
  }
  heights.sort((a, b) => a - b);
  const fps = 1000 / frameDelta;
  return {
    dynamicBodies: n,
    inside,
    finite,
    meanY: round(n ? sumY / n : 0, 4),
    topY: round(n ? heights[Math.floor((n - 1) * 0.98)] : 0, 4),
    maxSpeed: round(maxMove * fps, 2),
    meanSpeed: round(n ? (sumMove / n) * fps : 0, 3),
    awake: world.dynamic.filter((body) => !body.isSleeping).length,
    contacts: world.engine.pairs.list.filter((pair) => pair.isActive).length,
  };
}

function runScene(scene, runs) {
  const settle = [];
  const timed = [];
  let stats;
  for (let run = 0; run < runs; run++) {
    const world = buildWorld(scene);
    let start = now();
    for (let i = 0; i < scene.warmup; i++) world.step();
    settle.push(scene.warmup ? (now() - start) / scene.warmup : 0);
    start = now();
    for (let i = 0; i < scene.steps; i++) world.step();
    timed.push((now() - start) / scene.steps);
    if (run === runs - 1) stats = measureStats(scene, world);
  }
  return {
    engine: engineName,
    config: 'defaults',
    mode,
    scene: scene.name,
    description: scene.description,
    checksum: checksum(scene),
    bodies: scene.bodies.length,
    constraints: scene.constraints.length,
    warmup: scene.warmup,
    steps: scene.steps,
    median: round(median(timed), 4),
    min: round(Math.min(...timed), 4),
    max: round(Math.max(...timed), 4),
    settleMedian: round(median(settle), 4),
    runs: timed.map((ms) => round(ms, 4)),
    stats,
  };
}

// Mirrors findCapacity in harness.dart.
function findCapacity(kind, budgets) {
  const samples = new Map();
  const measure = (n) => {
    if (samples.has(n)) return samples.get(n);
    const world = buildWorld(rain(kind, n, 21));
    for (let i = 0; i < 240; i++) world.step();
    const start = now();
    for (let i = 0; i < 120; i++) world.step();
    const ms = (now() - start) / 120;
    samples.set(n, ms);
    return ms;
  };
  const largest = Math.max(...budgets);
  for (let n = 500; n <= 64000; n *= 2) {
    if (measure(n) > largest) break;
  }
  return budgets.map((budget) => {
    let low = 0;
    let high = 0;
    for (const n of [...samples.keys()].sort((a, b) => a - b)) {
      if (samples.get(n) <= budget) low = n;
      else {
        high = n;
        break;
      }
    }
    while (high !== 0 && high - low > 50 && (high - low) / high > 0.05) {
      const mid = Math.round((low + high) / 2 / 50) * 50;
      if (mid <= low || mid >= high) break;
      if (measure(mid) <= budget) low = mid;
      else high = mid;
    }
    const all = {};
    for (const [n, ms] of [...samples.entries()].sort((a, b) => a[0] - b[0])) all[n] = round(ms, 3);
    return {
      engine: engineName,
      config: 'defaults',
      mode,
      kind,
      budgetMs: round(budget, 3),
      bodies: low,
      samples: all,
    };
  });
}

function formatMs(ms) {
  if (ms >= 100) return ms.toFixed(0);
  if (ms >= 10) return ms.toFixed(1);
  if (ms >= 1) return ms.toFixed(2);
  return ms.toFixed(3);
}

// --- Main -------------------------------------------------------------------------------------------------------

for (const scene of exported.scenes) {
  if (checksum(scene) !== scene.checksum) {
    throw new Error(`Scene ${scene.name} does not match its checksum: bench.js and scenes.dart disagree.`);
  }
}
verifyPort(exported.scenes);

log(`MODE ${mode} ${engineName} runs=${runs}`);

// Let the JavaScript engine compile the library before the first measured scene, as the Dart harness does.
for (const scene of [rain('mixed', 300, 99), rain('mixed', 300, 98, { sleeping: true })]) {
  const world = buildWorld(scene);
  for (let i = 0; i < 400; i++) world.step();
}

const results = [];
for (const scene of exported.scenes) {
  if (only && !only.has(scene.name)) continue;
  const result = runScene(scene, runs);
  results.push(result);
  log(`BENCH ${scene.name.padEnd(22)} bodies=${String(result.bodies).padStart(4)}  ${result.median.toFixed(3)} ms/step`);
  log(`RESULT ${JSON.stringify(result)}`);
}

log(`\n| Scene | Bodies | ${engineName} |\n| --- | ---: | ---: |`);
for (const result of results) log(`| \`${result.scene}\` | ${result.bodies} | ${formatMs(result.median)} |`);
log('');

if (capacity && !only) {
  for (const kind of ['circles', 'polygons']) {
    for (const found of findCapacity(kind, [frameDelta, frameDelta / 2])) {
      log(`CAPACITY-LINE ${kind}: ${found.bodies} bodies fit ${found.budgetMs.toFixed(2)} ms per frame`);
      log(`CAPACITY ${JSON.stringify(found)}`);
    }
  }
}
log('BENCH-DONE');
}

// --- Node -------------------------------------------------------------------------------------------------------

if (typeof module !== 'undefined' && typeof require !== 'undefined' && require.main === module) {
  const fs = require('fs');
  const path = require('path');
  const args = { runs: 5, capacity: true };
  for (let i = 2; i < process.argv.length; i++) {
    const arg = process.argv[i];
    if (arg === '--scenes') args.scenes = process.argv[++i];
    else if (arg === '--matter') args.matter = process.argv[++i];
    else if (arg === '--runs') args.runs = parseInt(process.argv[++i], 10);
    else if (arg === '--only') args.only = new Set(process.argv[++i].split(','));
    else if (arg === '--no-capacity') args.capacity = false;
    else throw new Error(`unknown argument ${arg}`);
  }
  if (!args.scenes) throw new Error('--scenes <file> is required');
  const matterPath = args.matter || process.env.MATTER_JS || 'matter-js';
  runBenchmark({
    Matter: require(matterPath.startsWith('.') ? path.resolve(matterPath) : matterPath),
    exported: JSON.parse(fs.readFileSync(args.scenes, 'utf8')),
    runs: args.runs,
    only: args.only || null,
    capacity: args.capacity,
    now: () => Number(process.hrtime.bigint()) / 1e6,
    mode: `node ${process.versions.node}`,
  });
}
