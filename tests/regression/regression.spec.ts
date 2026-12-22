// The main screens of SuiteCRM still work with every installed extension, all
// together. Each screen fails on: an uncaught JavaScript error, a server
// error (HTTP 5xx), a PHP error printed in the page, a raw label key (LBL_…,
// LNK_…), the sign of a broken translation, or an HTML code read as it is
// (&#039;). The legacy screens
// (iframe) are checked too. Console errors that are not uncaught are noted,
// not failed: SuiteCRM logs some on its own.
//
// 15 screens at most: this runs on every pull request.
import { expect, test, type Page } from '@playwright/test';
import { expectClean, LEAD, legacy, openScreen, ready, remember, watch } from './suitecrm';

const ACCOUNT = "L'Atelier de test";

// Address of the account saved by the tests, for the ones that open it again.
let accountUrl = '';

const SAVE = /sauvegarder|enregistrer|save/i;

test.beforeEach(({ page }) => watch(page));

async function openFirstRecord(page: Page, module: string, name: string): Promise<void> {
  // In the list only: the menu holds links to the records seen last, hidden.
  const link = page.locator(`table.list-view-table a[href*="/${module}/record/"]`).first();
  await page.goto(`/#/${module}`);
  await ready(page, page.locator('table.list-view-table').first());
  test.skip((await link.count()) === 0, `aucun enregistrement dans ${name} : lancer « make db@seed »`);

  const title = (await link.innerText()).trim();
  await link.click();
  await expect(page).toHaveURL(new RegExp(`/${module}/record/`));
  await ready(page, page.locator('.record-view-name-label').filter({ hasText: title }));
  await expectClean(page, `fiche ${name}`);
}

test('Accueil', async ({ page }) => {
  await openScreen(page, '/#/home', legacy(page).locator('#pageContainer'), 'Accueil');
});

for (const [module, name] of [
  ['accounts', 'Comptes'],
  ['contacts', 'Contacts'],
  ['opportunities', 'Affaires'],
  ['leads', 'Prospects'],
] as const) {
  test(`${name} : liste`, async ({ page }) => {
    await openScreen(page, `/#/${module}`, page.locator('table.list-view-table').first(), `liste des ${name}`);
  });

  test(`${name} : fiche`, async ({ page }) => {
    await openFirstRecord(page, module, name);
  });
}

// A real save, through the form.
test('Comptes : création et enregistrement', async ({ page }) => {
  const save = page.getByRole('button', { name: SAVE }).first();
  await openScreen(page, '/#/accounts/edit', save, 'création Comptes');

  await page.locator('.dynamic-field-name-name input').first().fill(ACCOUNT);
  await save.click();
  await expect(page).toHaveURL(/\/accounts\/record\/[0-9a-f-]{36}/, { timeout: 20_000 });
  accountUrl = page.url();
  remember('accounts', /record\/([0-9a-f-]{36})/.exec(accountUrl)![1]);
  await ready(page, page.locator('.record-view-name-label'));
  await expectClean(page, 'enregistrement du Compte');
});

// Same record, opened again: its name as it was typed, not L&#039;Atelier, in
// the record, in its form and in the list. SuiteCRM stores it encoded.
test('Comptes : apostrophe dans le nom', async ({ page }) => {
  test.skip(accountUrl === '', 'le Compte de test n’a pas été enregistré');
  await page.goto(accountUrl);
  const name = page.locator('.record-view-name-label');
  await ready(page, name);
  expect((await name.innerText()).trim(), 'nom affiché dans la fiche').toBe(ACCOUNT);
  await expectClean(page, 'fiche du Compte de test');

  await page.goto(accountUrl.replace('/record/', '/edit/'));
  const field = page.locator('.dynamic-field-name-name input').first();
  await ready(page, field);
  expect(await field.inputValue(), 'nom dans le formulaire').toBe(ACCOUNT);

  await page.goto('/#/accounts');
  await ready(page, page.locator('table.list-view-table').getByText(ACCOUNT, { exact: true }).first());
  await expectClean(page, 'liste avec le Compte de test');
});

test('Affaires : création', async ({ page }) => {
  await openScreen(page, '/#/opportunities/edit', page.getByRole('button', { name: SAVE }).first(), 'création Affaires');
});

test('Agenda', async ({ page }) => {
  await openScreen(page, '/#/calendar', legacy(page).locator('.fc-view-container, .fc-view').first(), 'Agenda');
});

test('Recherche globale', async ({ page }) => {
  await page.goto('/#/accounts');
  const box = page.locator('.search-bar-global input').filter({ visible: true }).first();
  await ready(page, box);
  await box.fill(LEAD.first_name);
  await box.press('Enter');
  await ready(page, legacy(page).getByRole('link', { name: /Essai-Régression/ }).first());
  await expectClean(page, 'recherche globale');
});

test('Administration', async ({ page }) => {
  await openScreen(
    page,
    '/#/administration',
    page.getByText(/paramètres système|system settings/i).filter({ visible: true }).first(),
    'Administration',
  );
});

test('Chargeur de module', async ({ page }) => {
  // The route is case-sensitive: the legacy action is UpgradeWizard.
  await openScreen(
    page,
    '/#/administration/UpgradeWizard?view=module',
    legacy(page).getByText(/chargeur de module|module loader/i).first(),
    'Chargeur de module',
  );
});
