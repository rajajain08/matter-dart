#!/usr/bin/env node
// Serves a Flutter web build, opens it in headless Chrome and prints what the page writes to the console, until a
// line containing BENCH-DONE appears. Needs Node 22 or newer (built-in WebSocket) and nothing from npm.
//
//   node benchmark/tool/chrome_run.js --dir /path/to/build/web [--query a=1&b=2] [--timeout 1800]
//                                     [--chrome /path/to/chrome]
//
// Chrome runs with its own temporary profile, so a Chrome that is already open is left alone. Virtual time is not
// used: the page's clocks are real.
'use strict';

const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');

function parseArgs(argv) {
  const args = { timeout: 1800 };
  for (let i = 2; i < argv.length; i++) {
    if (argv[i] === '--dir') args.dir = argv[++i];
    else if (argv[i] === '--timeout') args.timeout = parseInt(argv[++i], 10);
    else if (argv[i] === '--chrome') args.chrome = argv[++i];
    else if (argv[i] === '--query') args.query = argv[++i];
    else throw new Error(`unknown argument ${argv[i]}`);
  }
  if (!args.dir) throw new Error('--dir <web build folder> is required');
  return args;
}

function findChrome(explicit) {
  const candidates = [
    explicit,
    process.env.CHROME_EXECUTABLE,
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    '/usr/bin/google-chrome',
    '/usr/bin/google-chrome-stable',
    '/usr/bin/chromium',
    '/usr/bin/chromium-browser',
  ];
  for (const candidate of candidates) {
    if (candidate && fs.existsSync(candidate)) return candidate;
  }
  throw new Error('Chrome not found. Pass --chrome <path> or set CHROME_EXECUTABLE.');
}

const MIME = {
  '.html': 'text/html',
  '.js': 'text/javascript',
  '.mjs': 'text/javascript',
  '.json': 'application/json',
  '.wasm': 'application/wasm',
  '.css': 'text/css',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.otf': 'font/otf',
  '.ttf': 'font/ttf',
  '.bin': 'application/octet-stream',
  '.symbols': 'text/plain',
};

function serve(root) {
  const server = http.createServer((request, response) => {
    let relative = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
    if (relative.endsWith('/')) relative += 'index.html';
    const file = path.join(root, path.normalize(relative));
    if (!file.startsWith(root) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      response.writeHead(404);
      response.end();
      return;
    }
    response.writeHead(200, {
      'Content-Type': MIME[path.extname(file)] || 'application/octet-stream',
      // Cross-origin isolation: lets the WebAssembly build of Flutter use its threaded renderer and gives the page
      // a finer clock.
      'Cross-Origin-Opener-Policy': 'same-origin',
      'Cross-Origin-Embedder-Policy': 'require-corp',
      'Cache-Control': 'no-store',
    });
    fs.createReadStream(file).pipe(response);
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

function launchChrome(executable, profileDir) {
  const chrome = spawn(
    executable,
    [
      '--headless=new',
      '--remote-debugging-port=0',
      `--user-data-dir=${profileDir}`,
      '--no-first-run',
      '--no-default-browser-check',
      '--disable-extensions',
      '--disable-background-timer-throttling',
      '--disable-renderer-backgrounding',
      '--disable-backgrounding-occluded-windows',
      '--window-size=1280,900',
      'about:blank',
    ],
    { stdio: ['ignore', 'ignore', 'pipe'] }
  );
  return new Promise((resolve, reject) => {
    let buffer = '';
    const timer = setTimeout(() => reject(new Error('Chrome did not report a DevTools address.')), 30000);
    chrome.stderr.on('data', (chunk) => {
      buffer += chunk.toString();
      const match = buffer.match(/DevTools listening on (ws:\/\/\S+)/);
      if (match) {
        clearTimeout(timer);
        resolve({ chrome, endpoint: match[1] });
      }
    });
    chrome.on('exit', () => reject(new Error('Chrome exited before it could be used.')));
  });
}

async function main() {
  const args = parseArgs(process.argv);
  const root = path.resolve(args.dir);
  const server = await serve(root);
  const url = `http://127.0.0.1:${server.address().port}/${args.query ? `?${args.query}` : ''}`;
  const profileDir = fs.mkdtempSync(path.join(os.tmpdir(), 'matter-dart-bench-chrome-'));
  const { chrome, endpoint } = await launchChrome(findChrome(args.chrome), profileDir);

  let exitCode = 1;
  const finish = (code) => {
    exitCode = code;
    chrome.kill();
    server.close();
    try {
      fs.rmSync(profileDir, { recursive: true, force: true });
    } catch (_) {
      // Chrome may still be letting go of its profile; the folder is in the system's temporary directory.
    }
    process.exit(exitCode);
  };
  const timeout = setTimeout(() => {
    console.error(`chrome_run: no BENCH-DONE after ${args.timeout} s`);
    finish(2);
  }, args.timeout * 1000);

  const socket = new WebSocket(endpoint);
  let nextId = 1;
  const pending = new Map();
  const send = (method, params = {}, sessionId) =>
    new Promise((resolve, reject) => {
      const id = nextId++;
      pending.set(id, { resolve, reject });
      socket.send(JSON.stringify({ id, method, params, sessionId }));
    });

  socket.addEventListener('message', (event) => {
    const message = JSON.parse(event.data);
    if (message.id && pending.has(message.id)) {
      const { resolve, reject } = pending.get(message.id);
      pending.delete(message.id);
      if (message.error) reject(new Error(message.error.message));
      else resolve(message.result);
      return;
    }
    if (message.method === 'Runtime.consoleAPICalled') {
      const text = message.params.args.map((arg) => (arg.value !== undefined ? String(arg.value) : arg.description || '')).join(' ');
      console.log(text);
      if (text.includes('BENCH-DONE')) {
        clearTimeout(timeout);
        finish(0);
      }
    } else if (message.method === 'Runtime.exceptionThrown') {
      const details = message.params.exceptionDetails;
      console.error(`chrome_run: page error: ${details.text} ${details.exception ? details.exception.description || '' : ''}`);
    }
  });

  socket.addEventListener('open', async () => {
    try {
      const version = await send('Browser.getVersion');
      console.log(`BROWSER ${version.product}`);
      const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
      const { sessionId } = await send('Target.attachToTarget', { targetId, flatten: true });
      await send('Runtime.enable', {}, sessionId);
      await send('Page.enable', {}, sessionId);
      await send('Page.navigate', { url }, sessionId);
    } catch (error) {
      console.error(`chrome_run: ${error.message}`);
      clearTimeout(timeout);
      finish(1);
    }
  });
  socket.addEventListener('error', () => {
    console.error('chrome_run: lost the connection to Chrome');
    clearTimeout(timeout);
    finish(1);
  });
}

main().catch((error) => {
  console.error(`chrome_run: ${error.message}`);
  process.exit(1);
});
