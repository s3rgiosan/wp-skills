#!/usr/bin/env node
/**
 * capture.mjs — capture a rendered page (a deployed design preview, a local dev server, a local HTML file,
 * or the WordPress rebuild) for translation to, and comparison with, a block theme.
 *
 * Each page is scrolled top to bottom first, so reveal-on-scroll content and lazy images render, then
 * fonts, finite animations and images are awaited. For each route and breakpoint it writes, into <out>/<route>/:
 *   - shot-<w>.png        full-page screenshot
 *   - dom-<w>.html        rendered outerHTML (post-hydration)
 *   - computed-<w>.json   computed styles for a curated selector set
 *   - sections-<w>.json   per-section geometry and styles, heading outline, header state before/after scroll
 *   - styles-<w>.json     page-wide style tallies and custom properties, read by css-tokens.mjs
 *   - network-<w>.json    failed requests, images that did not load, and console errors
 *   - masks-<w>.json      (--mask) the boxes painted over in the screenshot
 *   - behaviors-<w>.json  (--behaviors) state changes caused by clicking each control
 * plus <out>/capture.json listing the routes and breakpoints.
 *
 * Usage:
 *   node capture.mjs <url|file> [<url|file> ...] [--routes FILE] [--base URL|DIR] [--out DIR]
 *     [--breakpoints 390,768,1280] [--selectors "body,h1,..."] [--timeout 60000] [--behaviors] [--max-triggers 40]
 *     [--insecure] [--header LIST] [--main LIST] [--mask LIST] [--hide LIST]
 *
 * HTTPS certificate errors are ignored only for a local page (localhost, 127.0.0.1, ::1, *.test, *.localhost),
 * where sites use a local CA; pass --insecure to ignore them for another host.
 *
 * Requires Playwright, installed beside this script or in the current working directory:
 *   npm i -D playwright && npx playwright install chromium
 */

import { mkdirSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { isLocalHost, loadChromium, PLAYWRIGHT_MISSING, scrollThrough, settle, waitForImages } from './lib/browser.mjs';
import {
  CAPTURED_PROPS,
  DEFAULT_SELECTORS,
  collectComputed,
  collectHeaderState,
  collectSections,
  collectStyleStats,
} from './lib/collectors.mjs';
import { baseUrl, isInside, resolveRoutes, uniqueSlugs } from './lib/routes.mjs';

const DEFAULT_BREAKPOINTS = [390, 768, 1280];

const HELP = `capture.mjs — capture pages for block-theme translation and parity checks

Usage:
  node capture.mjs <url|file> [<url|file> ...] [--routes FILE] [--base URL|DIR] [--out DIR]
    [--breakpoints 390,768,1280] [--selectors "body,h1,..."] [--timeout 60000] [--behaviors] [--max-triggers 40] [--insecure]
    [--header LIST] [--main LIST] [--mask LIST] [--hide LIST]

  --routes FILE     one path or URL per line (# comments allowed); paths resolve against --base
                    or the first URL's origin. A capture-editor.mjs routes file works as it is:
                    the "=> editor-url" part is ignored.
  --base URL|DIR    origin for route paths, or a folder of local HTML files.
                    A local file's route folder is its name without .html (index.html → home).
  --behaviors       click each visible control and record the state changes it causes.
  --max-triggers N  cap on controls clicked per breakpoint (default 40).
  --insecure        ignore HTTPS certificate errors. Applies by default only to a local page
                    (localhost, 127.0.0.1, ::1, *.test, *.localhost).
  --header LIST     elements that form one header section, for a header built from several elements
                    (e.g. "#top-header, #main-header"). Default: each <header> is a section.
  --main LIST       elements that hold the content sections, for a page without <main> (e.g. "#main-content").
  --mask LIST       elements whose content changes between loads (calendars, random products, feeds,
                    embeds): the screenshot paints a solid box over each visible match, so the pixel
                    check compares only their position and size, and their headings and form controls
                    are left out of the section data. Repeatable; the lists add up.
  --hide LIST       overlays that are not part of the page (cookie banners, chat buttons): they get
                    visibility: hidden before any measurement. Repeatable; the lists add up.

Writes <out>/<route>/{shot,dom,computed,sections,styles,network}-<w>.* per breakpoint, plus masks-<w>.json
with --mask (default out ./design-capture).
Capture the design and the WordPress rebuild with the same routes, then diff them with compare.mjs.
Requires Playwright in the current directory: npm i -D playwright && npx playwright install chromium`;

function parseArgs(argv) {
  const args = {
    urls: [],
    routesFile: null,
    base: null,
    out: 'design-capture',
    breakpoints: DEFAULT_BREAKPOINTS,
    selectors: DEFAULT_SELECTORS,
    timeout: 60000,
    behaviors: false,
    maxTriggers: 40,
    insecure: false,
    header: '',
    main: 'main',
    mask: [],
    hide: [],
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    switch (a) {
      case '--help':
      case '-h':
        args.help = true;
        break;
      case '--out':
        args.out = argv[++i];
        break;
      case '--routes':
        args.routesFile = argv[++i];
        break;
      case '--base':
        args.base = argv[++i];
        break;
      case '--breakpoints':
        args.breakpoints = argv[++i]
          .split(',')
          .map((n) => parseInt(n.trim(), 10))
          .filter((n) => Number.isFinite(n) && n > 0);
        break;
      case '--selectors':
        args.selectors = argv[++i].split(',').map((s) => s.trim()).filter(Boolean);
        break;
      case '--timeout': {
        const t = parseInt(argv[++i], 10);
        args.timeout = Number.isFinite(t) && t > 0 ? t : 60000;
        break;
      }
      case '--insecure':
        args.insecure = true;
        break;
      case '--mask':
      case '--hide': {
        const value = argv[++i];
        if (!value || value.startsWith('--')) {
          args.help = true;
          args.usageError = `${a} needs a selector.`;
          break;
        }
        args[a.slice(2)].push(value);
        break;
      }
      case '--header':
      case '--main': {
        const value = argv[++i];
        if (!value || value.startsWith('--')) {
          args.help = true;
          args.usageError = `${a} needs a selector.`;
          break;
        }
        args[a.slice(2)] = value;
        break;
      }
      case '--behaviors':
        args.behaviors = true;
        break;
      case '--max-triggers': {
        const n = parseInt(argv[++i], 10);
        args.maxTriggers = Number.isFinite(n) && n > 0 ? n : 40;
        break;
      }
      default:
        if (!a.startsWith('-')) {
          args.urls.push(a);
        }
        break;
    }
  }
  return args;
}

/* ------------------------------------------------------------------ Page loading */

async function openPage(context, url, timeout) {
  const page = await context.newPage();
  const network = { failed: [], consoleErrors: [] };
  const pending = new Set();
  page.on('request', (req) => pending.add(req));
  page.on('requestfinished', (req) => pending.delete(req));
  page.on('requestfailed', (req) => {
    pending.delete(req);
    const error = req.failure()?.errorText || 'failed';
    const resourceType = req.resourceType();
    // The browser aborts an image request when it picks another source. waitForImages() finds images left unloaded.
    if (resourceType === 'image' && error === 'net::ERR_ABORTED') {
      return;
    }
    network.failed.push({ url: req.url(), error, resourceType });
  });
  page.on('response', (res) => {
    if (res.status() >= 400) {
      network.failed.push({ url: res.url(), status: res.status(), resourceType: res.request().resourceType() });
    }
  });
  page.on('console', (msg) => {
    if (msg.type() === 'error') {
      // "Failed to load resource" does not name the resource; its location does.
      const text = msg.text();
      const at = msg.location()?.url;
      network.consoleErrors.push(/^Failed to load resource/.test(text) && at && !text.includes(at) ? `${text} (${at})` : text);
    }
  });
  page.on('pageerror', (err) => network.consoleErrors.push(String(err.message || err)));

  await page.goto(url, { waitUntil: 'load', timeout });
  // Third-party widgets (bot challenges, chat, beacons) can keep a request open for good: wait for the
  // network to settle, but go on without it.
  await page.waitForLoadState('networkidle', { timeout: Math.min(timeout, 15000) }).catch(() => {});
  // Smooth scrolling makes scripted scroll positions lag behind; force instant jumps.
  await page.addStyleTag({ content: 'html, body { scroll-behavior: auto !important; }' });
  return { page, network, pending };
}

/**
 * Wait until no request has been in flight for 500 ms, or until the timeout. Playwright's networkidle state is
 * reached once per page load, so it does not cover the requests that scrolling starts.
 */
async function waitForRequests(page, pending, timeout) {
  const end = Date.now() + timeout;
  let quietSince = Date.now();
  while (Date.now() < end && Date.now() - quietSince < 500) {
    await page.waitForTimeout(100);
    if (pending.size) {
      quietSince = Date.now();
    }
  }
}

/* ------------------------------------------------------------------ Behaviors */

// Controls whose wording suggests a side effect (cart, account, submission) are never clicked.
const UNSAFE_WORDING =
  /\b(add to (cart|bag|basket)|buy|checkout|pay|subscribe|sign ?(up|in|out)|log ?(in|out)|delete|remove|submit|send|order|book now)/i;
const TRIGGER_SELECTOR = 'button, [role="button"], [role="tab"], summary';

/** Indices (within TRIGGER_SELECTOR matches) of visible, enabled controls that are safe to click. */
function listTriggers({ selector, unsafe, max }) {
  const unsafeRe = new RegExp(unsafe, 'i');
  const regions = Array.from(document.querySelectorAll('section, header, footer, nav, aside, main, [role="dialog"]'));
  const eligible = [];
  Array.from(document.querySelectorAll(selector)).forEach((el, index) => {
    const r = el.getBoundingClientRect();
    const label = (el.getAttribute('aria-label') || el.textContent || '').replace(/\s+/g, ' ').trim();
    const type = el.getAttribute('type');
    if (
      r.width === 0 ||
      r.height === 0 ||
      el.disabled ||
      el.closest('form') ||
      type === 'submit' ||
      unsafeRe.test(label)
    ) {
      return;
    }
    // The nearest landmark or section groups controls that belong to the same widget area.
    const region = el.closest('section, header, footer, nav, aside, main, [role="dialog"]');
    eligible.push({
      index,
      label: label.slice(0, 60),
      expanded: el.getAttribute('aria-expanded'),
      region: region ? regions.indexOf(region) : -1,
    });
  });
  return eligible.slice(0, max);
}

/** Snapshot of stateful attributes across the page, keyed by a structural path. */
function snapshotState() {
  const path = (el) => {
    const parts = [];
    for (let n = el; n && n !== document.body; n = n.parentElement) {
      if (n.id) {
        parts.unshift(`#${n.id}`);
        break;
      }
      const same = Array.from(n.parentElement?.children || []).filter((s) => s.tagName === n.tagName);
      parts.unshift(`${n.tagName.toLowerCase()}:nth-of-type(${same.indexOf(n) + 1})`);
    }
    return parts.join(' > ');
  };
  const state = {};
  // Tracked elements are tagged so an element that loses `hidden` (or similar) stays in the next snapshot.
  const nodes = document.querySelectorAll(
    '[aria-expanded],[aria-selected],[aria-hidden],[data-state],[hidden],[open],[role="dialog"],[role="tabpanel"],[role="menu"],[data-capture-track]'
  );
  for (const el of nodes) {
    el.setAttribute('data-capture-track', '');
    const r = el.getBoundingClientRect();
    state[path(el)] = {
      role: el.getAttribute('role'),
      'aria-expanded': el.getAttribute('aria-expanded'),
      'aria-selected': el.getAttribute('aria-selected'),
      'data-state': el.getAttribute('data-state'),
      hidden: el.hasAttribute('hidden'),
      open: el.hasAttribute('open'),
      visible: r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== 'hidden',
    };
  }
  state['<body>'] = { overflow: getComputedStyle(document.body).overflow, className: document.body.className };
  return state;
}

function diffState(before, after) {
  const changes = [];
  for (const key of new Set([...Object.keys(before), ...Object.keys(after)])) {
    const a = before[key] || {};
    const b = after[key] || {};
    for (const attr of new Set([...Object.keys(a), ...Object.keys(b)])) {
      const was = a[attr] ?? null;
      const now = b[attr] ?? null;
      if (JSON.stringify(was) !== JSON.stringify(now)) {
        changes.push({ element: key, attr, before: was, after: now });
      }
    }
  }
  return changes;
}

/** A URL without its fragment: a click that only changes the hash stays on the page. */
const withoutHash = (value) => value.replace(/#.*$/, '');

async function clickAndDiff(page, trigger) {
  const locator = page.locator(TRIGGER_SELECTOR).nth(trigger.index);
  const loadedUrl = page.url();
  const before = await page.evaluate(snapshotState);
  await locator.click({ timeout: 3000 });
  await page.waitForTimeout(400);
  const currentUrl = page.url();
  if (withoutHash(currentUrl) !== withoutHash(loadedUrl)) {
    return { navigatedTo: currentUrl, changes: [] };
  }
  return { changes: diffState(before, await page.evaluate(snapshotState)) };
}

/**
 * Click each control on a freshly loaded page and record what changed. Then, for consecutive
 * disclosure pairs in the same region, open A then B and record whether A closed (single-open accordion).
 */
async function captureBehaviors(context, url, args) {
  const fresh = async () => {
    const { page } = await openPage(context, url, args.timeout);
    await settle(page);
    return page;
  };
  let page = await fresh();
  const triggers = await page.evaluate(listTriggers, {
    selector: TRIGGER_SELECTOR,
    unsafe: UNSAFE_WORDING.source,
    max: args.maxTriggers,
  });
  await page.close();

  const results = [];
  for (const trigger of triggers) {
    page = await fresh();
    try {
      results.push({ label: trigger.label, ...(await clickAndDiff(page, trigger)) });
    } catch (err) {
      results.push({ label: trigger.label, error: err.message.split('\n')[0] });
    }
    await page.close();
  }

  const disclosures = triggers.filter((t) => t.expanded === 'false');
  const pairs = [];
  for (let i = 0; i + 1 < disclosures.length && pairs.length < 10; i++) {
    const [a, b] = [disclosures[i], disclosures[i + 1]];
    if (a.region !== b.region) {
      continue;
    }
    page = await fresh();
    try {
      const first = page.locator(TRIGGER_SELECTOR).nth(a.index);
      await first.click({ timeout: 3000 });
      await page.locator(TRIGGER_SELECTOR).nth(b.index).click({ timeout: 3000 });
      await page.waitForTimeout(400);
      const aExpanded = await first.getAttribute('aria-expanded');
      pairs.push({ a: a.label, b: b.label, closesPrevious: aExpanded === 'false' });
    } catch (err) {
      pairs.push({ a: a.label, b: b.label, error: err.message.split('\n')[0] });
    }
    await page.close();
  }

  return { triggers: results, disclosurePairs: pairs };
}

/* ------------------------------------------------------------------ Main */

async function captureRoute(browser, url, width, dir, args) {
  const context = await browser.newContext({
    viewport: { width, height: 900 },
    deviceScaleFactor: 1,
    ignoreHTTPSErrors: args.insecure || isLocalHost(url),
  });
  try {
    const { page, network, pending } = await openPage(context, url, args.timeout);

    if (args.hide.length) {
      await page.addStyleTag({ content: `${args.hide.join(', ')} { visibility: hidden !important; }` });
    }
    await scrollThrough(page);
    await settle(page);
    const missingImages = await waitForImages(page);
    await waitForRequests(page, pending, 5000);
    for (const src of missingImages) {
      if (!network.failed.some((f) => f.url === src)) {
        network.failed.push({ url: src, error: 'image not loaded', resourceType: 'image' });
      }
    }

    if (args.header) {
      const visibleParts = await page.evaluate(
        (selectors) =>
          Array.from(document.querySelectorAll(selectors)).filter((el) => el.getBoundingClientRect().height > 0).length,
        args.header
      );
      if (!visibleParts) {
        console.error(`  ! ${url} @ ${width}px: --header matched no visible element; each <header> is a section.`);
      }
    }

    const headerOptions = { header: args.header };
    const headerAtTop = await page.evaluate(collectHeaderState, headerOptions);
    await page.evaluate(() => window.scrollTo(0, 600));
    await page.waitForTimeout(400);
    const headerScrolled = await page.evaluate(collectHeaderState, headerOptions);
    await page.evaluate(() => window.scrollTo(0, 0));
    await page.waitForTimeout(300);

    if (args.mask.length) {
      const masked = page.locator(args.mask.join(', ')).filter({ visible: true });
      const boxes = (await masked.evaluateAll((els) =>
        els.map((el) => {
          const r = el.getBoundingClientRect();
          return { x: Math.round(r.left + scrollX), y: Math.round(r.top + scrollY), width: Math.round(r.width), height: Math.round(r.height) };
        })
      )).sort((a, b) => a.y - b.y || a.x - b.x);
      writeFileSync(`${dir}/masks-${width}.json`, JSON.stringify(boxes, null, 2));
      await page.screenshot({ path: `${dir}/shot-${width}.png`, fullPage: true, mask: [masked], maskColor: '#808080' });
    } else {
      await page.screenshot({ path: `${dir}/shot-${width}.png`, fullPage: true });
    }
    writeFileSync(`${dir}/dom-${width}.html`, await page.content());

    const computed = await page.evaluate(collectComputed, { selectors: args.selectors, props: CAPTURED_PROPS });
    writeFileSync(`${dir}/computed-${width}.json`, JSON.stringify(computed, null, 2));

    const sections = await page.evaluate(collectSections, {
      header: args.header,
      main: args.main,
      exclude: args.mask.join(', '),
    });
    sections.header = { atTop: headerAtTop, scrolled: headerScrolled };
    writeFileSync(`${dir}/sections-${width}.json`, JSON.stringify(sections, null, 2));
    writeFileSync(`${dir}/styles-${width}.json`, JSON.stringify(await page.evaluate(collectStyleStats), null, 2));
    writeFileSync(`${dir}/network-${width}.json`, JSON.stringify(network, null, 2));

    if (args.behaviors) {
      // The page loaded and the other files are written, so a behavior failure does not fail the breakpoint.
      try {
        const behaviors = await captureBehaviors(context, url, args);
        writeFileSync(`${dir}/behaviors-${width}.json`, JSON.stringify(behaviors, null, 2));
      } catch (err) {
        const message = String((err && err.message) || err).split('\n')[0];
        console.error(`  ! ${url} @ ${width}px: behaviors not captured: ${message}`);
      }
    }

    return { failed: network.failed.length, consoleErrors: network.consoleErrors.length };
  } finally {
    // A route that fails mid-capture still closes its context.
    await context.close();
  }
}

/** Stop before the first capture when --header or --main is not a valid selector list. */
async function checkSelectors(browser, args) {
  const page = await browser.newPage();
  const selectors = [args.header, `:is(${args.main}) > *`, ...args.mask, ...args.hide].filter(Boolean);
  const invalid = await page.evaluate((list) => {
    for (const selector of list) {
      try {
        document.querySelector(selector);
      } catch {
        return selector;
      }
    }
    return null;
  }, selectors);
  await page.close();
  if (invalid) {
    throw new Error(`Invalid selector for --header, --main, --mask or --hide: ${invalid}`);
  }
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (args.help) {
    if (args.usageError) {
      console.error(args.usageError);
    }
    console.log(HELP);
    process.exit(args.usageError ? 2 : 0);
  }
  const routes = resolveRoutes(args);
  if (!routes.length) {
    console.log(HELP);
    process.exit(1);
  }
  if (!args.breakpoints.length) {
    console.error('No valid breakpoints; expected e.g. --breakpoints 390,768,1280');
    process.exit(1);
  }

  const outDir = resolve(args.out);
  const baseFolder = args.base ? baseUrl(args.base) : null;
  if (baseFolder?.startsWith('file:') && isInside(outDir, fileURLToPath(baseFolder))) {
    console.error('--out must be outside the --base folder: the capture never writes into the design files.');
    process.exit(2);
  }

  const chromium = await loadChromium();
  if (!chromium) {
    console.error(PLAYWRIGHT_MISSING);
    process.exit(1);
  }
  mkdirSync(outDir, { recursive: true });

  const manifest = {
    breakpoints: args.breakpoints,
    routes: [],
    mask: args.mask,
    hide: args.hide,
    capturedAt: new Date().toISOString(),
  };
  const browser = await chromium.launch();
  let problems = 0;
  try {
    await checkSelectors(browser, args);
    const slugs = uniqueSlugs(routes);
    for (const [n, url] of routes.entries()) {
      const slug = slugs[n];
      const dir = `${outDir}/${slug}`;
      mkdirSync(dir, { recursive: true });
      const entry = { url, dir: slug };
      manifest.routes.push(entry);
      for (const width of args.breakpoints) {
        try {
          const { failed, consoleErrors } = await captureRoute(browser, url, width, dir, args);
          const issues = failed || consoleErrors ? ` (${failed} failed requests, ${consoleErrors} console errors)` : '';
          console.error(`  ✓ ${slug} @ ${width}px${issues}`);
        } catch (err) {
          // One route that fails to load leaves the other routes and capture.json intact.
          const message = String(err.message || err).split('\n')[0];
          entry.failed = { ...entry.failed, [width]: message };
          problems++;
          console.error(`  ✗ ${slug} @ ${width}px: ${message}`);
        }
      }
    }
  } finally {
    await browser.close();
  }

  writeFileSync(`${outDir}/capture.json`, JSON.stringify(manifest, null, 2));
  console.error(`\nDone. Capture in ${outDir}${problems ? ` (${problems} failed captures)` : ''}`);
  process.exit(problems ? 1 : 0);
}

main().catch((err) => {
  console.error(err.message || err);
  process.exit(1);
});
