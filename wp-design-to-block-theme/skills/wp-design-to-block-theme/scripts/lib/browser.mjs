/**
 * Browser helpers shared by capture.mjs, capture-editor.mjs and compare.mjs. scrollThrough(), settle()
 * and waitForImages() take a Playwright page or frame, so they work on a page and on the block editor's canvas iframe alike.
 */

import { createRequire } from 'node:module';

export const PLAYWRIGHT_MISSING =
  'Playwright is not installed. Install it in the current directory first:\n  npm i -D playwright && npx playwright install chromium';

/** Playwright from beside this script, or else from the current working directory. */
async function importPlaywright() {
  try {
    return await import('playwright');
  } catch {
    return createRequire(`${process.cwd()}/`)('playwright');
  }
}

/** Playwright's chromium, or null when Playwright is not installed. */
export async function loadChromium() {
  try {
    const mod = await importPlaywright();
    return mod.chromium;
  } catch {
    return null;
  }
}

/** True when the URL points at this machine: localhost, a loopback address, or a .test / .localhost name. */
export function isLocalHost(url) {
  let host;
  try {
    host = new URL(url).hostname.toLowerCase().replace(/^\[|\]$/g, '');
  } catch {
    return false;
  }
  return host === 'localhost' || host === '127.0.0.1' || host === '::1' || host.endsWith('.test') || host.endsWith('.localhost');
}

/** Scroll through the page so in-view animations and lazy images fire, then return to the top. */
export async function scrollThrough(page) {
  await page.evaluate(async () => {
    const pause = (ms) => new Promise((r) => setTimeout(r, ms));
    const step = Math.max(200, Math.floor(window.innerHeight * 0.8));
    for (let y = 0; y < document.documentElement.scrollHeight; y += step) {
      window.scrollTo(0, y);
      await pause(150);
    }
    window.scrollTo(0, document.documentElement.scrollHeight);
    await pause(300);
    window.scrollTo(0, 0);
    await pause(150);
  });
}

/** Wait until fonts are loaded and every finite animation has finished (infinite ones, e.g. marquees, are ignored). */
export async function settle(page) {
  await page.evaluate(() => document.fonts.ready);
  await page
    .waitForFunction(
      () =>
        document.getAnimations().every((a) => {
          const end = a.effect ? a.effect.getComputedTiming().endTime : 0;
          return a.playState !== 'running' || end === Infinity;
        }),
      null,
      { timeout: 10000 }
    )
    .catch(() => {});
  await page.waitForTimeout(200);
}

/**
 * Wait until every laid-out image has loaded or failed, and return the URLs of those that did not load.
 * Lazy images load eagerly during the wait, because scrolling the page does not reach the ones clipped by a
 * carousel or another scroll container. A loaded SVG can have no natural width, so only `complete` counts for it.
 */
export async function waitForImages(page, timeout = 15000) {
  return page.evaluate(async (limit) => {
    const pause = (ms) => new Promise((r) => setTimeout(r, ms));
    const laidOut = () =>
      Array.from(document.images).filter((img) => (img.currentSrc || img.src) && img.getClientRects().length > 0);
    const isSvg = (url) => /^data:image\/svg/i.test(url) || /\.svg$/i.test(url.replace(/[?#].*$/, ''));

    const lazy = new Set();
    const end = Date.now() + limit;
    for (;;) {
      const images = laidOut();
      for (const img of images) {
        if (img.getAttribute('loading') === 'lazy') {
          lazy.add(img);
          img.setAttribute('loading', 'eager');
        }
      }
      if (images.every((img) => img.complete) || Date.now() >= end) {
        break;
      }
      await pause(100);
    }
    const missing = laidOut()
      .filter((img) => !img.complete || (img.naturalWidth === 0 && !isSvg(img.currentSrc || img.src)))
      .map((img) => img.currentSrc || img.src);
    lazy.forEach((img) => img.setAttribute('loading', 'lazy'));
    return [...new Set(missing)];
  }, timeout);
}
