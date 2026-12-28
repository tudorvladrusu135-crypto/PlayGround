#!/usr/bin/env bash
set -euo pipefail

cd "$(/usr/bin/dirname "$0")"

if [[ -z "${CAPTURE_URL:-}" || -z "${CAPTURE_DIR:-}" ]]; then
  echo "Set CAPTURE_URL and CAPTURE_DIR." >&2
  exit 1
fi

/usr/bin/time -p mkdir -p "$CAPTURE_DIR"

CAPTURE_URL="$CAPTURE_URL" CAPTURE_DIR="$CAPTURE_DIR" \
/usr/bin/time -p node <<'JS'
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { mkdirSync, readFileSync } from 'node:fs';

const url = process.env.CAPTURE_URL;
const output = process.env.CAPTURE_DIR;
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright');
const require = createRequire(join(runtime, 'package.json'));
const { chromium } = require('playwright');

let browser;
const transient = (error) => Object.assign(error, { exitCode: 75 });

try {
  mkdirSync(output, { recursive: true });

  const configPath = join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json');
  const config = JSON.parse(readFileSync(configPath, 'utf8'));
  if (process.platform === 'linux') {
    process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim();
  }

  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }).catch(error => { throw transient(error); });

  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height } }).catch(error => { throw transient(error); });
    page.setDefaultTimeout(30000);

    const failures = [];
    page.on('pageerror', error => { console.error(error.message); failures.push(error.message); });
    page.on('response', response => {
      if (response.status() >= 400) {
        try {
          if (new URL(response.url()).origin === new URL(url).origin) {
            failures.push(`HTTP ${response.status()}: ${response.url()}`);
          }
        } catch {}
      }
    });

    let response;
    try {
      response = await page.goto(url, { waitUntil: 'load', timeout: 45000 });
    } catch (error) {
      throw transient(error);
    }

    if (!response?.ok()) {
      const status = response?.status();
      throw Object.assign(new Error(`HTTP ${status ?? 'no response'} loading preview`), {
        exitCode: !response || [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1
      });
    }

    await page.locator('#menuScreen').waitFor({ state: 'visible', timeout: 30000 }).catch(async error => {
      await page.locator('canvas').waitFor({ state: 'attached', timeout: 30000 }).catch(() => { throw transient(error); });
    });
    await page.waitForFunction(() => document.fonts.status === 'loaded');
    await page.waitForFunction(() => {
      const play = document.querySelector('#playButton');
      return play && getComputedStyle(play).visibility !== 'hidden' && play.getBoundingClientRect().width > 0;
    }, null, { timeout: 30000 });

    const playButton = page.locator('#playButton');
    await playButton.click({ timeout: 30000 }).catch(error => { throw transient(error); });
    await page.waitForFunction(() => {
      const hud = document.querySelector('#hud');
      const menu = document.querySelector('#menuScreen');
      return hud && menu && getComputedStyle(hud).display !== 'none' && menu.classList.contains('hidden');
    }, null, { timeout: 30000 }).catch(error => { throw transient(error); });

    await page.waitForTimeout(1200);
    await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 }).catch(error => {
      if (error.name === 'TimeoutError' || !browser.isConnected()) throw transient(error);
      throw error;
    });

    if (process.env.CAPTURE_STRICT === '1' && failures.length) {
      throw new Error(`Published build failed: ${failures.join('; ')}`);
    }

    await page.close();
  }
} catch (error) {
  console.error(error.message || error);
  process.exitCode = error.exitCode || 1;
} finally {
  await browser?.close().catch(error => {
    console.error(error.message || error);
    process.exitCode ||= 75;
  });
}
JS
