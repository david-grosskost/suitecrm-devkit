// Before the screens: signs the administrator in once, for all of them, and
// creates the lead they look at. The first page after a repair rebuilds
// SuiteCRM's caches: that slow one is here, not in the time of a screen.
import { expect, test as setup } from '@playwright/test';
import { createRecord, LEAD, ready, SESSION } from './suitecrm';

const user = process.env.ADMIN_USER ?? '';
const password = process.env.ADMIN_PASSWORD ?? '';

setup('Connexion', async ({ page }) => {
  setup.setTimeout(120_000);
  expect(user && password, 'ADMIN_USER ou ADMIN_PASSWORD absent').toBeTruthy();

  await page.goto('/');
  await page.locator('input:not([type="password"]):not([type="hidden"])').first().fill(user);
  // Playwright quotes the typed text in its error messages: never this one.
  await page.locator('input[type="password"]').fill(password).catch(() => {
    throw new Error('le champ du mot de passe ne se remplit pas');
  });
  await page.getByRole('button', { name: /se connecter|log in/i }).click();
  await expect(page).toHaveURL(/#\/home/, { timeout: 60_000 });
  await ready(page, page.locator('nav.navbar').first());

  await createRecord(page, 'leads', LEAD);
  await page.context().storageState({ path: SESSION });
});
