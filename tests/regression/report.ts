// The result in one French table (screen, result, time, problem), written in
// Markdown: shown in the summary of the GitHub job.
import type { FullResult, Reporter, TestCase, TestResult } from '@playwright/test/reporter';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';

/** Beyond this, a screen is pointed out as slow (seconds). */
const SLOW = 10;

const plain = (text: string): string => text.replace(/\u001b\[[0-9;]*m/g, '');
const cell = (text: string): string => text.replace(/\|/g, '\\|').replace(/</g, '&lt;').replace(/\s*\n\s*/g, '<br>');

/** The lines that say what is wrong, without Playwright's code excerpt. */
const problem = (result: TestResult): string => {
  const message = plain(result.error?.message ?? '').replace(/^Error: /, '');
  const lines = message.split('\n').map((line) => line.trim()).filter(Boolean);
  const end = lines.findIndex((line) => /^(expect\(|Call log|- Expected|Expected|Locator:)/.test(line));
  const said = (end > 0 ? lines.slice(0, end) : lines.slice(0, 5)).slice(0, 12);
  // What was looked for on the screen, when it is the only clue.
  const locator = lines.find((line) => line.startsWith('Locator:'));
  if (locator !== undefined && !said.includes(locator)) {
    said.push(locator.replace(/^Locator:\s*/, 'attendu : '));
  }

  return said.join('\n').slice(0, 900);
};

export default class FrenchReport implements Reporter {
  private rows: string[] = [];
  private failed = 0;

  constructor(private options: { file: string }) {}

  onTestEnd(test: TestCase, result: TestResult): void {
    const seconds = result.duration / 1000;
    const known = test.expectedStatus === 'failed';
    const reason = test.annotations.find((one) => one.type === 'fail' || one.type === 'skip')?.description ?? '';
    let outcome = '✅';
    let detail = '';
    if (result.status === 'skipped') {
      outcome = '➖ ignoré';
      detail = reason;
    } else if (known && result.status === 'failed') {
      outcome = '⚠️ défaut connu';
      detail = reason;
    } else if (known && result.status === 'passed') {
      outcome = '❌';
      detail = 'le défaut connu est corrigé : retirer test.fail() de ce test';
      this.failed++;
    } else if (result.status !== 'passed') {
      outcome = '❌';
      detail = problem(result);
      this.failed++;
    }
    if (seconds > SLOW && outcome === '✅') {
      detail = `lent (plus de ${SLOW} s)`;
    }
    this.rows.push(`| ${cell(test.title)} | ${outcome} | ${seconds.toFixed(1).replace('.', ',')} s | ${cell(detail)} |`);
  }

  onEnd(result: FullResult): void {
    const minutes = (result.duration / 60_000).toFixed(1).replace('.', ',');
    const title = this.failed > 0 ? `❌ ${this.failed} écran(s) en échec` : '✅ tous les écrans fonctionnent';
    mkdirSync(dirname(this.options.file), { recursive: true });
    writeFileSync(this.options.file, [
      `### Test de régression : ${title}`,
      '',
      '| Écran | Résultat | Temps | Problème |',
      '|---|---|---|---|',
      ...this.rows,
      '',
      `Durée des écrans : ${minutes} min.`,
      '',
    ].join('\n'));
  }
}
