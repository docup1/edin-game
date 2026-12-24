import { chromium, firefox, webkit } from '@playwright/test';

export function launchGameBrowser() {
  const engine = process.env.PLAYWRIGHT_ENGINE ?? 'chromium';
  if (engine === 'webkit') return webkit.launch();
  if (engine === 'firefox') return firefox.launch();
  if (engine !== 'chromium') throw new Error('Unsupported Playwright engine: ' + engine);
  return chromium.launch({ channel: process.env.PLAYWRIGHT_CHROME_CHANNEL || undefined });
}
