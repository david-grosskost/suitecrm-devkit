// What every regression test shares: when a SuiteCRM screen is ready, what
// makes it fail, and the few records the tests create and delete.
import { expect, test, type FrameLocator, type Locator, type Page } from '@playwright/test';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';

/** The administrator's session, opened once by session.setup.ts. */
export const SESSION = '/tmp/regression-session.json';

/** Records created by the tests, deleted at the end by cleanup.teardown.ts. */
const CREATED = '/tmp/regression-records.json';

export type Created = { module: string; id: string };

/**
 * The lead the setup creates: the demo data has none. With an apostrophe: the
 * list, the record and the global search (a legacy screen) must show it as is.
 */
export const LEAD = { first_name: 'Camille', last_name: "D'Essai-Régression" };

const RAW_LABEL = /\b(?:LBL|LNK|ERR|MSG|NTC)_[A-Z0-9_]{2,}\b/g;
const PHP_ERROR = /(?:Fatal error|Parse error|Warning|Notice|Deprecated):.{0,300}? on line \d+/g;
// HTML codes read by the user as they are, instead of the character: L&#039;Atelier.
const ENCODED = /\S*&(?:#0?39|quot|amp|lt|gt|apos|[aeiou](?:acute|grave|circ));\S*/g;

// Everything SuiteCRM 8 shows while it loads: the full page spinner (between
// two screens), the grey skeletons (lists, records, fields, history) and the
// spinners of the widgets.
const LOADING = [
  'app-full-page-spinner',
  'scrm-table-body-skeleton',
  'scrm-record-content-skeleton',
  'scrm-history-sidebar-skeleton-loading',
  'scrm-loading-spinner',
  'scrm-inline-loading-spinner',
  '.box-loading',
].join(', ');

// How long no indicator must show before the screen is said ready: between
// two requests, SuiteCRM has none for a moment.
const CALM = 500;

const READY_TIMEOUT = 25_000;

// Problems seen since watch(), by page.
const problems = new WeakMap<Page, string[]>();

// Where a JavaScript error comes from: the script of its first line, which
// names the extension (extensions/<slug>/…), or SuiteCRM's own.
function origin(error: Error): string {
  const script = /https?:\/\/[^/\s]+(\/[^\s?)]*)[^\s)]*?:(\d+):(\d+)/.exec(error.stack ?? '');
  return script ? ` (${script[1]}:${script[2]}:${script[3]})` : '';
}

/** Notes the JavaScript and server errors of a page, from now on. */
export function watch(page: Page): void {
  const found: string[] = [];
  problems.set(page, found);
  page.on('pageerror', (error) => found.push(`erreur JavaScript : ${error.message}${origin(error)}`));
  page.on('response', (response) => {
    if (response.status() >= 500) {
      found.push(`HTTP ${response.status()} : ${new URL(response.url()).pathname}`);
    }
  });
  page.on('console', (message) => {
    if (message.type() === 'error') {
      test.info().annotations.push({ type: 'console', description: message.text() });
    }
  });
}

/** The legacy screen (SuiteCRM 7) shown in the page, in its iframe. */
export function legacy(page: Page): FrameLocator {
  return page.frameLocator('.classic-view-container iframe');
}

/**
 * Waits until a screen is ready: what it must show is there, its legacy
 * iframe is loaded, and no loading indicator is left.
 *
 * Never the network (networkidle): one extension that keeps asking the server
 * is enough for it never to come, and each screen then waits out the timeout.
 */
export async function ready(page: Page, expected: Locator): Promise<void> {
  try {
    await expect(expected, 'l’écran n’affiche pas ce qu’il doit').toBeVisible({ timeout: READY_TIMEOUT });
  } catch (error) {
    // The cause first, when it was seen (HTTP 500…): what is missing only
    // follows from it.
    const causes = page.isClosed() ? [] : await found(page);
    if (error instanceof Error && causes.length > 0) {
      error.message = `${causes.join('\n')}\n${error.message}`;
    }
    throw error;
  }
  for (const frame of page.frames()) {
    if (frame !== page.mainFrame()) {
      await frame.waitForLoadState('load', { timeout: READY_TIMEOUT }).catch(() => undefined);
    }
  }

  const indicators = page.locator(LOADING).filter({ visible: true });
  const deadline = Date.now() + READY_TIMEOUT;
  let calmSince = Date.now();
  while (Date.now() - calmSince < CALM) {
    if ((await indicators.count()) > 0) {
      calmSince = Date.now();
    }
    if (Date.now() > deadline) {
      const names = await indicators.evaluateAll((all) => all.map((one) => one.tagName.toLowerCase()));
      throw new Error(`chargement sans fin : ${[...new Set(names)].join(', ')}`);
    }
    await page.waitForTimeout(100);
  }
}

// What is wrong on the page: JavaScript and server errors since watch(), then
// PHP errors, raw labels and HTML codes in its text and in its iframes'.
async function found(page: Page): Promise<string[]> {
  const all = [...(problems.get(page) ?? [])];
  for (const frame of page.frames()) {
    const text = await frame.locator('body').innerText({ timeout: 5_000 }).catch(() => '');
    for (const match of text.match(PHP_ERROR) ?? []) all.push(`erreur PHP : ${match}`);
    for (const match of text.match(RAW_LABEL) ?? []) all.push(`libellé non traduit : ${match}`);
    for (const match of text.match(ENCODED) ?? []) all.push(`code HTML affiché : ${match}`);
  }

  return [...new Set(all)];
}

/** Fails on anything wrong seen since the screen was opened (see found). */
export async function expectClean(page: Page, screen: string): Promise<void> {
  const all = await found(page);
  expect(all, `${screen} :\n  ${all.join('\n  ')}`).toEqual([]);
}

/** Opens a screen by its address, waits for it, and checks it. */
export async function openScreen(page: Page, route: string, expected: Locator, screen: string): Promise<void> {
  await page.goto(route);
  await ready(page, expected);
  await expectClean(page, screen);
}

// SuiteCRM's own API, called from the page as its screens do: the browser
// knows the address of the instance (HOST_RESOLVER_RULES), Node.js does not.
async function graphql(page: Page, query: string, input: object): Promise<any> {
  const token = (await page.context().cookies()).find((cookie) => cookie.name === 'XSRF-TOKEN')?.value ?? '';
  const { status, body } = await page.evaluate(
    async ([header, payload]) => {
      const answer = await fetch('/api/graphql', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'X-XSRF-TOKEN': header },
        body: payload,
      });
      return { status: answer.status, body: await answer.json().catch(() => ({})) };
    },
    [decodeURIComponent(token), JSON.stringify({ query, variables: { input } })],
  );
  if (status !== 200 || body.errors) {
    throw new Error(`API de SuiteCRM : HTTP ${status} ${JSON.stringify(body.errors ?? '')}`);
  }
  return body.data;
}

export function created(): Created[] {
  return existsSync(CREATED) ? JSON.parse(readFileSync(CREATED, 'utf8')) : [];
}

/** Remembers a record to delete at the end. */
export function remember(module: string, id: string): void {
  writeFileSync(CREATED, JSON.stringify([...created(), { module, id }]));
}

export async function createRecord(page: Page, module: string, attributes: object): Promise<void> {
  const data = await graphql(
    page,
    'mutation($input: saveRecordInput!) { saveRecord(input: $input) { record { _id } } }',
    { module, attributes },
  );
  remember(module, data.saveRecord.record._id);
}

export async function deleteRecord(page: Page, { module, id }: Created): Promise<void> {
  const data = await graphql(
    page,
    'mutation($input: createProcessInput!) { createProcess(input: $input) { process { status } } }',
    { type: 'bulk-delete', options: { module, action: 'bulk-delete', ids: [id] } },
  );
  expect(data.createProcess.process.status, `suppression de ${module} ${id}`).toBe('success');
}
