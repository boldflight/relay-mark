// bun run check:fixtures /absolute/web/assets
// Regenerates every fixture made with the web editor and compares it with the
// committed copy. Runs each script here that takes --check, so a new one is
// included without a list to maintain. Writes nothing.
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';

const assets = resolve(process.argv[2] ?? '');
if (!process.argv[2] || !existsSync(resolve(assets, 'node_modules/@tiptap/core'))) {
  console.error('Usage: bun run check:fixtures /absolute/web/assets (with its packages installed)');
  process.exit(2);
}
const self = 'check-web-fixtures.mjs';
const checks = readdirSync(import.meta.dir).filter(name => name.endsWith('.mjs') && name !== self).sort().flatMap(name => {
  const source = readFileSync(resolve(import.meta.dir, name), 'utf8');
  return [...new Set(source.match(/'--check[a-z-]*'/g))].map(mode => [name, mode.slice(1, -1)]);
});
if (!checks.length) throw new Error('Found no fixture checks to run');

let failed = 0;
const began = performance.now();
for (const [name, mode] of checks) {
  const started = performance.now();
  const run = Bun.spawnSync([process.execPath, resolve(import.meta.dir, name), assets, mode], { timeout: 60_000 });
  const seconds = ((performance.now() - started) / 1000).toFixed(1);
  if (run.success) { console.log(`ok    ${name} ${mode} (${seconds}s)`); continue; }
  failed += 1;
  const report = run.stderr.toString();
  const drift = report.match(/(?:^|\n)error: (Fixture drifted[^]*?)(?=\n\s+at |\n\n|$)/)?.[1].trimEnd();
  console.log(`${drift ? 'DRIFT' : 'ERROR'} ${name} ${mode} (${seconds}s)\n${drift ?? (report.trim() || 'Stopped after 60 seconds')}`);
}
console.log(`${checks.length - failed} of ${checks.length} fixture checks passed in ${((performance.now() - began) / 1000).toFixed(1)}s`);
process.exitCode = failed ? 1 : 0;
