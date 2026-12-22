// After the screens: deletes the records they created, so that running the
// test again and again leaves nothing in a developer's instance.
import { test as teardown } from '@playwright/test';
import { created, deleteRecord, SESSION } from './suitecrm';

teardown.use({ storageState: SESSION });

teardown('Suppression des fiches de test', async ({ page }) => {
  teardown.skip(created().length === 0, 'aucune fiche créée');
  await page.goto('/');
  for (const record of created()) {
    await deleteRecord(page, record);
  }
});
