// Regression tests shared by every SuiteCRM project (make test@regression).
// Run inside the Playwright image. The report of the run goes to REPORT_DIR
// (/report, a folder of the project: .tools/regression/).
import { defineConfig } from '@playwright/test';
import { SESSION } from './suitecrm';

// Set by test@regression when Traefik runs on this machine: Chromium sends
// the site's name straight to it (it would resolve *.localhost to itself).
const hostResolverRules = process.env.HOST_RESOLVER_RULES;

const reportDir = process.env.REPORT_DIR ?? '/tmp/report';

export default defineConfig({
  testDir: '.',
  outputDir: `${reportDir}/essais`,
  reporter: [['list'], ['./report.ts', { file: `${reportDir}/resume.md` }]],
  // One screen after the other, as one administrator.
  workers: 1,
  timeout: 60_000,
  // A test that only passes the second time is a problem to see, not to hide.
  retries: 0,
  use: {
    baseURL: process.env.BASE_URL,
    ignoreHTTPSErrors: process.env.IGNORE_HTTPS_ERRORS === '1',
    locale: 'fr-FR',
    viewport: { width: 1440, height: 900 },
    actionTimeout: 15_000,
    launchOptions: hostResolverRules
      ? { args: [`--host-resolver-rules=${hostResolverRules}`] }
      : {},
  },
  projects: [
    {
      name: 'préparation',
      testMatch: 'session.setup.ts',
      teardown: 'nettoyage',
      // No trace here: it would hold the password typed.
      use: { browserName: 'chromium', trace: 'off', screenshot: 'only-on-failure' },
    },
    {
      name: 'écrans',
      testMatch: '*.spec.ts',
      dependencies: ['préparation'],
      use: {
        browserName: 'chromium',
        storageState: SESSION,
        // The one of the extension pwa. With it and the trace, Chromium itself
        // crashes (SIGTRAP) about once in 65 screens: 14 crashes in some 925
        // screens, none in 622 without it, none in 660 without the trace.
        serviceWorkers: 'block',
        trace: 'retain-on-failure',
        screenshot: 'only-on-failure',
      },
    },
    { name: 'nettoyage', testMatch: 'cleanup.teardown.ts', use: { browserName: 'chromium' } },
  ],
});
