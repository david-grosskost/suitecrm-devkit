// After the screens: deletes the records they created, so that running the
// test again and again leaves nothing in a developer's instance.
import { test as teardown } from '@playwright/test';
import { existsSync } from 'node:fs';
import { created, deleteRecord, ready, SESSION } from './suitecrm';

// No session when the sign-in failed: nothing was created then.
teardown.use({
  storageState: async ({}, use) => use(existsSync(SESSION) ? SESSION : undefined),
});

teardown('Suppression des fiches de test', async ({ page }) => {
  teardown.skip(created().length === 0, 'aucune fiche créée');
  await page.goto('/#/accounts');
  await ready(page, page.locator('nav.navbar').first());
  for (const record of created()) {
    await deleteRecord(page, record);
  }
});
