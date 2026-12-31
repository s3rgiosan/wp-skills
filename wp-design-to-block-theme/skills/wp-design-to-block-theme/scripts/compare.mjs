#!/usr/bin/env node
/**
 * compare.mjs — parity gate between two captures: the design and the WordPress rebuild (two capture.mjs runs),
 * or, with --editor, the WordPress front end and its block editor (capture.mjs and capture-editor.mjs).
 *
 * Per route and breakpoint it checks:
 *   - structure: heading outline (h1–h3 text, in order) and section count — a dropped section fails here
 *     even when the pixel diff is small;
 *   - per-section styles: vertical padding, content column offset/width, row item/track count and gap,
 *     heading font metrics, form control height/background, background image presence;
 *   - pixels: full-page screenshot diff ratio, compared in slices so tall pages are read in full
 *     (writes diff-<w>.png, or diff-<w>-<n>.png per differing slice, next to the local capture).
 *     The pixel check also fails when the average colour of a 100px strip differs by more than 8 on a
 *     channel. This check has no flag.
 *   - network: failed requests and console errors on the local site (or in the editor). URLs are shown
 *     without their query string, and repeated lines are counted once, in sorted order. A request or
 *     console error that matches --ignore-request or --ignore-console is counted as ignored, not as a failure;
 *   - editor (--editor only): invalid blocks, block warnings, placeholders not accepted at capture,
 *     unsettled previews in the editor canvas, and a post type that opens without its template fail;
 *     blocks previewed with ServerSideRender are listed.
 *
 * Exit code: 0 all checks pass, 1 any check fails, 2 usage error. Checks without data report NOT RUN,
 * which never counts as a pass.
 *
 * Usage:
 *   node compare.mjs <design-capture-dir> <local-capture-dir> [--tolerance 2] [--pixel-threshold 1]
 *     [--map design-route=local-route ...] [--json FILE] [--table FILE]
 *     [--ignore-request REGEX ...] [--ignore-console REGEX ...]
 *   node compare.mjs <front-end-capture-dir> <editor-capture-dir> --editor
 *
 * Requires Playwright (used to decode and diff the screenshots), beside this script or in the current directory.
 */

import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { loadChromium } from './lib/browser.mjs';

const HELP = `compare.mjs — parity gate between a design capture and a WordPress capture, or (--editor) between
the WordPress front end and its block editor

Usage:
  node compare.mjs <design-capture-dir> <local-capture-dir> [--tolerance 2] [--pixel-threshold 1]
    [--map design-route=local-route ...] [--json FILE] [--table FILE]
    [--ignore-request REGEX ...] [--ignore-console REGEX ...]
  node compare.mjs <front-end-capture-dir> <editor-capture-dir> --editor

  --tolerance N        px difference allowed for geometry and font metrics (default 2).
  --pixel-threshold N  max % of differing pixels per screenshot (default 1). The pixel check also fails
                       when the average colour of a 100px strip differs by more than 8 on a channel.
                       This check has no flag.
  --map a=b            pair route folder a (design) with b (local) when their slugs differ.
  --json FILE          also write the full result as JSON.
  --table FILE         also write one tab-separated line per route and breakpoint: page heights, height
                       change, pixel difference, colour drift ranges and the status of each check.
  --ignore-request RE  a failed request whose URL matches the regular expression is not a failure
                       (a third party that the test network blocks). A console error that names a
                       matching URL is ignored too. Repeatable.
  --ignore-console RE  a console error whose text matches is not a failure. Repeatable.
  --editor             the second capture is capture-editor.mjs output: compare the editor canvas with the
                       front end, and check the editor's invalid blocks, warnings, placeholders
                       (accept a placeholder with capture-editor.mjs --allow-placeholder) and that each
                       post type opens with its template shown.

Exit 0 = pass, 1 = fail. NOT RUN is never a pass.`;

function parseArgs(argv) {
  const args = {
    dirs: [],
    tolerance: 2,
    pixelThreshold: 1,
    map: {},
    json: null,
    table: null,
    editor: false,
    ignoreRequest: [],
    ignoreConsole: [],
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    switch (a) {
      case '--help':
      case '-h':
        args.help = true;
        break;
      case '--tolerance':
        args.tolerance = Number(argv[++i]);
        break;
      case '--pixel-threshold':
        args.pixelThreshold = Number(argv[++i]);
        break;
      case '--map': {
        const [from, to] = String(argv[++i]).split('=');
        args.map[from] = to;
        break;
      }
      case '--json':
      case '--table': {
        const value = argv[++i];
        if (!value || value.startsWith('--')) {
          args.help = true;
          args.usageError = `${a} needs a file.`;
          break;
        }
        args[a.slice(2)] = value;
        break;
      }
      case '--ignore-request':
      case '--ignore-console': {
        const key = a === '--ignore-request' ? 'ignoreRequest' : 'ignoreConsole';
        const value = argv[++i];
        // An empty pattern matches every URL and would hide every failure.
        if (!value || value.startsWith('--')) {
          args.help = true;
          args.usageError = `${a} needs a regular expression.`;
          break;
        }
        try {
          args[key].push(new RegExp(value));
        } catch (err) {
          args.help = true;
          args.usageError = `${a}: ${err.message}`;
        }
        break;
      }
      case '--editor':
        args.editor = true;
        break;
      default:
        if (!a.startsWith('-')) {
          args.dirs.push(a);
        }
        break;
    }
  }
  return args;
}

const readJson = (file) => (existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : null);
const px = (value) => {
  const n = parseFloat(value);
  return Number.isFinite(n) ? n : null;
};
const trackCount = (template) =>
  !template || template === 'none' ? null : template.trim().split(/\s+(?![^(]*\))/).length;

/* ------------------------------------------------------------------ Checks */

/**
 * The front end runs titles and text through wptexturize (curly quotes, dashes, ellipses); the editor shows
 * the raw text. Editor comparisons fold both to plain ASCII.
 */
const untexturize = (value) =>
  value
    .replace(/[\u2018\u2019\u201A\u2032]/g, "'")
    .replace(/[\u201C\u201D\u201E\u2033]/g, '"')
    .replace(/[\u2013\u2014]/g, '-')
    .replace(/\u2026/g, '...')
    .replace(/\u00D7/g, 'x');

/** Fold every heading text and section label of a sections capture. */
function untexturizeSections(capture) {
  capture.outline = capture.outline.map(untexturize);
  for (const section of capture.sections) {
    section.label = untexturize(section.label);
    for (const heading of section.headings) {
      heading.text = untexturize(heading.text);
    }
  }
  return capture;
}

function compareStructure(design, local, ref) {
  const problems = [];
  const missing = design.outline.filter((h) => !local.outline.includes(h));
  const extra = local.outline.filter((h) => !design.outline.includes(h));
  if (missing.length) {
    problems.push(`headings missing ${ref === 'design' ? 'locally' : 'in the editor'}: ${missing.join(' | ')}`);
  }
  if (extra.length) {
    problems.push(`headings not in the ${ref}: ${extra.join(' | ')}`);
  }
  const shared = design.outline.filter((h) => local.outline.includes(h));
  const localOrder = local.outline.filter((h) => shared.includes(h));
  if (!missing.length && !extra.length && shared.join('\n') !== localOrder.join('\n')) {
    problems.push('heading order differs');
  }
  if (design.sections.length !== local.sections.length) {
    problems.push(`section count ${local.sections.length}, ${ref} has ${design.sections.length}`);
  }
  return problems;
}

/**
 * Pair sections by label. A section whose label changed falls back to the same position, but only when
 * the local section there matches no design label — so one dropped section doesn't shift every pairing.
 */
function pairSections(designSections, localSections) {
  const used = new Set();
  const designLabels = new Set(designSections.map((d) => d.label));
  return designSections.map((d, i) => {
    let match = localSections.findIndex((l, j) => !used.has(j) && l.label && l.label === d.label);
    const positional = localSections[i];
    // Two unlabelled sections at the same position pair too.
    const freeLabel = positional && (positional.label === d.label || !designLabels.has(positional.label));
    if (match === -1 && positional && !used.has(i) && freeLabel) {
      match = i;
    }
    if (match === -1) {
      return [d, null];
    }
    used.add(match);
    return [d, localSections[match]];
  });
}

/**
 * The boxes to compare as the content column. A column that is a wrapper without a limit of its own also has an
 * inner column. When the two pages have the wrapper, the two inner columns count. When one page has it, the
 * closest pair of boxes counts.
 */
function columnRects(d, l) {
  if (d.inner && l.inner) return [d.inner.rect, l.inner.rect];
  const boxes = (column) => [column, column.inner].filter(Boolean).map((c) => c.rect);
  const distance = ([a, b]) => Math.abs(a.left - b.left) + Math.abs(a.width - b.width);
  const pairs = boxes(d).flatMap((a) => boxes(l).map((b) => [a, b]));
  return pairs.reduce((best, pair) => (distance(pair) < distance(best) ? pair : best));
}

function compareSection(d, l, tol, ref) {
  const problems = [];
  const near = (name, a, b) => {
    const x = px(a);
    const y = px(b);
    if (x !== null && y !== null && Math.abs(x - y) > tol) {
      problems.push(`${name}: ${b} (${ref} ${a})`);
    }
  };

  near('padding-top', d.styles['padding-top'], l.styles['padding-top']);
  near('padding-bottom', d.styles['padding-bottom'], l.styles['padding-bottom']);
  near('height', d.rect.height, l.rect.height);

  const hasImage = (s) => s['background-image'] && s['background-image'] !== 'none';
  if (hasImage(d.styles) !== hasImage(l.styles)) {
    problems.push(`background-image ${hasImage(l.styles) ? 'present' : 'missing'} (${ref} differs)`);
  }

  if (d.column && l.column) {
    const [dr, lr] = columnRects(d.column, l.column);
    near('content column left', dr.left, lr.left);
    near('content column width', dr.width, lr.width);
  }

  if (d.row && l.row) {
    if (d.row.items !== l.row.items) {
      problems.push(`row items: ${l.row.items} (${ref} ${d.row.items})`);
    }
    const dt = trackCount(d.row['grid-template-columns']);
    const lt = trackCount(l.row['grid-template-columns']);
    if (dt !== null && lt !== null && dt !== lt) {
      problems.push(`grid tracks: ${lt} (${ref} ${dt})`);
    }
    near('row column-gap', d.row['column-gap'], l.row['column-gap']);
    near('row row-gap', d.row['row-gap'], l.row['row-gap']);
  }

  d.headings.forEach((dh, i) => {
    const lh = l.headings.find((h) => h.text === dh.text) || l.headings[i];
    if (!lh) {
      return;
    }
    near(`${dh.tag} "${dh.text.slice(0, 30)}" font-size`, dh['font-size'], lh['font-size']);
    near(`${dh.tag} "${dh.text.slice(0, 30)}" line-height`, dh['line-height'], lh['line-height']);
    if (dh['font-weight'] !== lh['font-weight']) {
      problems.push(`${dh.tag} "${dh.text.slice(0, 30)}" font-weight: ${lh['font-weight']} (${ref} ${dh['font-weight']})`);
    }
  });

  d.controls.forEach((dc, i) => {
    const lc = l.controls[i];
    if (!lc) {
      return;
    }
    near(`${dc.tag} height`, dc.height, lc.height);
    if (dc['background-color'] !== lc['background-color']) {
      problems.push(`${dc.tag} background: ${lc['background-color']} (${ref} ${dc['background-color']})`);
    }
    if (!lc.name && ref === 'design') {
      problems.push(`${lc.tag} has no name attribute; its value is not submitted`);
    }
  });

  return problems;
}

/**
 * Editor canvas problems: invalid blocks, block warnings, placeholders not accepted at capture, previews
 * still loading, and a post type that opens without its template fail. Accepted placeholders and blocks previewed with ServerSideRender are listed for review
 * against CONVERSION-NOTES.md.
 */
function checkEditor(flags) {
  const problems = [
    ...flags.invalidBlocks.map((name) => `${name}: invalid block ("unexpected or invalid content")`),
    ...flags.warnings.map((w) => `${w.block || 'unknown block'}: warning "${w.text}"`),
    ...flags.placeholders
      .filter((p) => !p.allowed)
      .map((p) => `${p.block || 'unknown block'}: shows a placeholder where the front end renders output`),
  ];
  if (!flags.previewsSettled) {
    problems.push('previews were still loading when the canvas was captured');
  }
  if (flags.defaultRenderingMode === 'post-only') {
    problems.push(
      `${flags.postType} opens without its template (post-only): declare ` +
        `add_post_type_support( '${flags.postType}', 'editor', [ 'default-mode' => 'template-locked' ] )`
    );
  }
  const info = [
    ...new Set(flags.placeholders.filter((p) => p.allowed).map((p) => `${p.block}: placeholder accepted`)),
    ...flags.serverSideRender.map((name) => `${name}: previewed with ServerSideRender`),
  ];
  return { status: problems.length ? 'FAIL' : 'PASS', problems, info };
}

/** A URL without its query string or fragment: cache-busting values change on every load. */
const bareUrl = (url) => String(url).replace(/[?#].*$/, '');

/** The same text with each URL in it cut at its query string. */
const bareUrls = (text) => String(text).replace(/(https?:\/\/[^\s'"?#]+)[?#][^\s'")]*/g, '$1');

/** The host of a URL. An editor capture shows dashboard URLs as "~/…", which have no host. */
function hostOf(url) {
  try {
    return new URL(url).host;
  } catch {
    return bareUrl(url);
  }
}

/** Sorted lines, each repeated line once, with its count. */
function countLines(lines) {
  const counts = new Map();
  for (const line of lines) {
    counts.set(line, (counts.get(line) || 0) + 1);
  }
  return [...counts.keys()].sort().map((line) => (counts.get(line) > 1 ? `${line} (${counts.get(line)}x)` : line));
}

/**
 * Failed requests and console errors. A request that matches --ignore-request, and a console error that
 * matches --ignore-console or names an ignored request's URL, is counted in the info line only.
 */
function checkNetwork(net, args) {
  const ignoredRequest = (url) => args.ignoreRequest.some((re) => re.test(url));
  const ignoredUrls = net.failed.filter((f) => ignoredRequest(f.url)).map((f) => bareUrl(f.url));
  const ignoredConsole = (text) =>
    args.ignoreConsole.some((re) => re.test(text)) ||
    args.ignoreRequest.some((re) => (text.match(/https?:\/\/[^\s'"]+/g) || []).some((url) => re.test(url))) ||
    ignoredUrls.some((url) => text.includes(url));
  const failed = net.failed.filter((f) => !ignoredRequest(f.url));
  const errors = net.consoleErrors.filter((e) => !ignoredConsole(e));
  const problems = countLines([
    ...failed.map((f) => `request failed: ${bareUrl(f.url)} (${f.status || f.error})`),
    ...errors.map((e) => `console error: ${bareUrls(e).split('\n')[0]}`),
  ]);
  // The ignored hosts, not a count: the number of blocked calls changes from load to load.
  const ignoredHosts = [
    ...new Set([
      ...net.failed.filter((f) => ignoredRequest(f.url)).map((f) => hostOf(f.url)),
      ...(net.consoleErrors.some((e) => args.ignoreConsole.some((re) => re.test(e))) ? ['console errors'] : []),
    ]),
  ].sort();
  return {
    status: problems.length ? 'FAIL' : 'PASS',
    problems,
    info: ignoredHosts.length ? [`ignored: ${ignoredHosts.join(', ')}`] : [],
  };
}

/* ------------------------------------------------------------------ Pixel diff */

// Chromium canvases stop reading pixels past ~65k px in one dimension, so tall pages are compared in slices.
// The slice height is a multiple of STRIP_HEIGHT, so strips line up with page rows in every slice.
const SLICE_HEIGHT = 8000;
// A light background change (white to a pale grey) stays under the per-pixel cut-off on every pixel.
// The average colour of each horizontal strip catches it.
const STRIP_HEIGHT = 100;
const STRIP_DRIFT = 8;

/**
 * Percentage of pixels whose max channel delta exceeds 32; rows past the shorter image count as different.
 * Writes the diff (differing pixels in red) as `<diffBase>.png`, or as `<diffBase>-<n>.png` per differing
 * slice when the page is taller than one slice.
 */
async function pixelDiff(page, designPng, localPng, diffBase) {
  const result = await page.evaluate(
    async ({ a, b, sliceHeight, stripHeight, stripDrift }) => {
      const load = (src) =>
        new Promise((res, rej) => {
          const img = new Image();
          img.onload = () => res(img);
          img.onerror = rej;
          img.src = `data:image/png;base64,${src}`;
        });
      const [ia, ib] = await Promise.all([load(a), load(b)]);
      const width = Math.min(ia.width, ib.width);
      const height = Math.max(ia.height, ib.height);
      const shared = Math.min(ia.height, ib.height);
      const slices = [];
      const drift = [];
      let different = 0;

      for (let top = 0; top < height; top += sliceHeight) {
        const h = Math.min(sliceHeight, height - top);
        const draw = (img) => {
          const c = document.createElement('canvas');
          c.width = width;
          c.height = h;
          const ctx = c.getContext('2d');
          ctx.drawImage(img, 0, top, width, h, 0, 0, width, h);
          return ctx.getImageData(0, 0, width, h).data;
        };
        const da = draw(ia);
        const db = draw(ib);
        const out = document.createElement('canvas');
        out.width = width;
        out.height = h;
        const octx = out.getContext('2d');
        const diff = octx.createImageData(width, h);
        let sliceDifferent = 0;
        const strips = Math.ceil(h / stripHeight);
        const sums = new Float64Array(strips * 6);
        for (let i = 0; i < da.length; i += 4) {
          const row = Math.floor(i / 4 / width);
          if (top + row < shared) {
            const s = Math.floor(row / stripHeight) * 6;
            for (let ch = 0; ch < 3; ch++) {
              sums[s + ch] += da[i + ch];
              sums[s + 3 + ch] += db[i + ch];
            }
          }
          const delta = Math.max(
            Math.abs(da[i] - db[i]),
            Math.abs(da[i + 1] - db[i + 1]),
            Math.abs(da[i + 2] - db[i + 2]),
            Math.abs(da[i + 3] - db[i + 3])
          );
          const off = delta > 32;
          if (off) {
            sliceDifferent++;
          }
          diff.data[i] = off ? 255 : da[i] * 0.3;
          diff.data[i + 1] = off ? 0 : da[i + 1] * 0.3;
          diff.data[i + 2] = off ? 0 : da[i + 2] * 0.3;
          diff.data[i + 3] = 255;
        }
        different += sliceDifferent;
        for (let n = 0; n < strips; n++) {
          const y = top + n * stripHeight;
          // Rows below the shorter screenshot count as different pixels; only the rows above it get the colour check.
          if (y >= shared) {
            break;
          }
          const rows = Math.min(stripHeight, h - n * stripHeight, shared - y);
          const pixels = rows * width;
          let delta = 0;
          for (let ch = 0; ch < 3; ch++) {
            delta = Math.max(delta, Math.abs(sums[n * 6 + ch] - sums[n * 6 + 3 + ch]) / pixels);
          }
          if (delta > stripDrift) {
            drift.push({ y, rows, delta });
          }
        }
        octx.putImageData(diff, 0, 0);
        slices.push({
          different: sliceDifferent,
          png: sliceDifferent ? out.toDataURL('image/png').split(',')[1] : null,
        });
      }

      return {
        percent: (different / (width * height)) * 100,
        heights: [ia.height, ib.height],
        slices,
        drift,
      };
    },
    {
      a: readFileSync(designPng).toString('base64'),
      b: readFileSync(localPng).toString('base64'),
      sliceHeight: SLICE_HEIGHT,
      stripHeight: STRIP_HEIGHT,
      stripDrift: STRIP_DRIFT,
    }
  );

  const single = result.slices.length === 1;
  result.slices.forEach((slice, n) => {
    if (slice.png) {
      const file = single ? `${diffBase}.png` : `${diffBase}-${n + 1}.png`;
      writeFileSync(file, Buffer.from(slice.png, 'base64'));
    }
  });
  return { percent: result.percent, heights: result.heights, drift: driftRanges(result.drift) };
}

/** Joins adjacent drifting strips into row ranges, each with its largest average colour difference. */
function driftRanges(strips) {
  const ranges = [];
  for (const { y, rows, delta } of strips) {
    const last = ranges[ranges.length - 1];
    if (last && last.to === y) {
      last.to = y + rows;
      last.delta = Math.max(last.delta, delta);
    } else {
      ranges.push({ from: y, to: y + rows, delta });
    }
  }
  return ranges;
}

/* ------------------------------------------------------------------ Main */

async function main() {
  const args = parseArgs(process.argv.slice(2));
  if (args.help) {
    if (args.usageError) {
      console.error(args.usageError);
    }
    console.log(HELP);
    process.exit(args.usageError ? 2 : 0);
  }
  if (args.dirs.length !== 2) {
    console.log(HELP);
    process.exit(2);
  }
  const [designDir, localDir] = args.dirs;
  const designManifest = readJson(join(designDir, 'capture.json'));
  const localManifest = readJson(join(localDir, 'capture.json'));
  if (!designManifest || !localManifest) {
    console.error('Both directories must be capture output (capture.json missing).');
    process.exit(2);
  }
  if (args.editor !== (localManifest.kind === 'editor')) {
    console.error(
      args.editor
        ? '--editor expects capture-editor.mjs output as the second directory.'
        : 'The second directory is an editor capture; add --editor.'
    );
    process.exit(2);
  }
  const ref = args.editor ? 'front end' : 'design';
  if (args.editor) {
    // capture-editor.mjs has no --mask: a masked front end has grey boxes and fewer headings than the canvas.
    if ((designManifest.mask || []).length) {
      console.error(
        'Warning: the front-end capture used --mask, and the editor capture has no masks; pixel and structure results are not comparable. Capture the front end without --mask for --editor.'
      );
    }
  } else {
    for (const key of ['mask', 'hide']) {
      const a = JSON.stringify(designManifest[key] || []);
      const b = JSON.stringify(localManifest[key] || []);
      if (a !== b) {
        console.error(`Warning: the two captures used different --${key} lists (${a} and ${b}); pixel results are not comparable.`);
      }
    }
  }

  const chromium = await loadChromium();
  const browser = chromium ? await chromium.launch() : null;
  const page = browser ? await browser.newPage() : null;
  const localRoutes = new Set(localManifest.routes.map((r) => r.dir));
  const skippedRoutes = new Map((localManifest.skipped || []).map((r) => [r.dir, r.reason]));
  const failedCaptures = (manifest, dir) => manifest.routes.find((r) => r.dir === dir)?.failed || {};
  const results = [];

  try {
    for (const route of designManifest.routes) {
      const localRoute = args.map[route.dir] || route.dir;
      for (const width of designManifest.breakpoints) {
        const entry = { route: route.dir, width, checks: {} };
        results.push(entry);
        if (skippedRoutes.has(localRoute)) {
          entry.checks.route = {
            status: 'NOT RUN',
            problems: [`"${localRoute}" was skipped at capture (${skippedRoutes.get(localRoute)}); remove it from the routes`],
          };
          continue;
        }
        const captureErrors = [
          failedCaptures(designManifest, route.dir)[width] && `${ref} capture failed: ${failedCaptures(designManifest, route.dir)[width]}`,
          failedCaptures(localManifest, localRoute)[width] && `local capture failed: ${failedCaptures(localManifest, localRoute)[width]}`,
        ].filter(Boolean);
        if (captureErrors.length) {
          entry.checks.route = { status: 'NOT RUN', problems: captureErrors };
          continue;
        }
        if (!localRoutes.has(localRoute)) {
          entry.checks.route = { status: 'FAIL', problems: [`no capture for route "${localRoute}" in ${localDir}`] };
          continue;
        }
        const dPath = (f) => join(designDir, route.dir, `${f}-${width}`);
        const lPath = (f) => join(localDir, localRoute, `${f}-${width}`);

        let ds = readJson(`${dPath('sections')}.json`);
        let ls = readJson(`${lPath('sections')}.json`);
        if (ds && ls && args.editor) {
          ds = untexturizeSections(ds);
          ls = untexturizeSections(ls);
        }
        if (ds && ls) {
          const structure = compareStructure(ds, ls, ref);
          entry.checks.structure = { status: structure.length ? 'FAIL' : 'PASS', problems: structure };

          const sectionProblems = [];
          for (const [d, l] of pairSections(ds.sections, ls.sections)) {
            const name = `#${d.index} ${d.tag} "${d.label.slice(0, 40)}"`;
            if (!l) {
              sectionProblems.push(`${name}: no matching section`);
              continue;
            }
            for (const p of compareSection(d, l, args.tolerance, ref)) {
              sectionProblems.push(`${name}: ${p}`);
            }
          }
          // Sorted by section index, then text: live content can change the order of lines within a section.
          sectionProblems.sort((a, b) => a.localeCompare(b, 'en', { numeric: true }));
          entry.checks.sections = { status: sectionProblems.length ? 'FAIL' : 'PASS', problems: sectionProblems };
        } else {
          entry.checks.structure = { status: 'NOT RUN', problems: ['sections JSON missing'] };
          entry.checks.sections = { status: 'NOT RUN', problems: ['sections JSON missing'] };
        }

        const dShot = `${dPath('shot')}.png`;
        const lShot = `${lPath('shot')}.png`;
        if (page && existsSync(dShot) && existsSync(lShot)) {
          const { percent, heights, drift } = await pixelDiff(page, dShot, lShot, lPath('diff'));
          const problems = [`${percent.toFixed(2)}% pixels differ (${ref} ${heights[0]}px tall, compared ${heights[1]}px)`];
          for (const r of drift.slice(0, 5)) {
            problems.push(`average colour differs by ${Math.round(r.delta)} at rows ${r.from}-${r.to}px`);
          }
          if (drift.length > 5) {
            problems.push(`average colour differs in ${drift.length - 5} more row ranges`);
          }
          const failed = percent > args.pixelThreshold || drift.length > 0;
          entry.checks.pixels = { status: failed ? 'FAIL' : 'PASS', problems };
          entry.measures = { heights, percent, driftRanges: drift.length };
        } else {
          entry.checks.pixels = {
            status: 'NOT RUN',
            problems: [page ? 'screenshot missing' : 'Playwright not installed'],
          };
        }

        const net = readJson(`${lPath('network')}.json`);
        if (net) {
          entry.checks.network = checkNetwork(net, args);
        } else {
          entry.checks.network = { status: 'NOT RUN', problems: ['network JSON missing'] };
        }

        if (args.editor) {
          const flags = readJson(`${lPath('editor')}.json`);
          entry.checks.editor = flags
            ? checkEditor(flags)
            : { status: 'NOT RUN', problems: ['editor JSON missing'] };
        }
      }
    }
  } finally {
    if (browser) {
      await browser.close();
    }
  }

  let failed = false;
  for (const entry of results) {
    console.log(`\n## ${entry.route} @ ${entry.width}px`);
    for (const [name, check] of Object.entries(entry.checks)) {
      if (check.status !== 'PASS') {
        failed = true;
      }
      console.log(`- ${name}: ${check.status}`);
      const shown = check.status === 'PASS' && name !== 'pixels' ? [] : check.problems;
      for (const p of [...shown, ...(check.info || [])]) {
        console.log(`  - ${p}`);
      }
    }
  }
  console.log(`\nVerdict: ${failed ? 'FAIL' : 'PASS'}`);

  if (args.json) {
    writeFileSync(args.json, JSON.stringify({ verdict: failed ? 'FAIL' : 'PASS', results }, null, 2));
  }
  if (args.table) {
    writeFileSync(args.table, tableLines(results).join('\n') + '\n');
  }
  process.exit(failed ? 1 : 0);
}

/** One tab-separated line per route and breakpoint, for a gap list or a diff between two runs. */
function tableLines(results) {
  const names = ['route', 'structure', 'sections', 'pixels', 'network', 'editor'];
  const lines = [
    ['route', 'width', 'ref_height', 'height', 'height_change', 'pixels_differ', 'drift_ranges', ...names.map((n) => `${n}_status`), 'problems'].join('\t'),
  ];
  for (const entry of results) {
    const m = entry.measures;
    const change = m && m.heights[0] ? `${(((m.heights[1] - m.heights[0]) / m.heights[0]) * 100).toFixed(1)}%` : '';
    const problems = Object.entries(entry.checks)
      .filter(([, check]) => check.status !== 'PASS')
      .reduce((n, [name, check]) => n + (name === 'pixels' ? 1 : check.problems.length), 0);
    lines.push(
      [
        entry.route,
        entry.width,
        m ? m.heights[0] : '',
        m ? m.heights[1] : '',
        change,
        m ? `${m.percent.toFixed(2)}%` : '',
        m ? m.driftRanges : '',
        ...names.map((n) => entry.checks[n]?.status || ''),
        problems,
      ].join('\t')
    );
  }
  return lines;
}

main().catch((err) => {
  console.error(err.message || err);
  process.exit(2);
});
