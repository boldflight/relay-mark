// Writes a generated fixture to every committed copy, or compares it with each
// one and names the fields that differ. A check never writes.
import { readFile, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { relative } from 'node:path';

const root = fileURLToPath(new URL('..', import.meta.url));
const show = value => {
  const text = JSON.stringify(value) ?? 'absent';
  return text.length > 100 ? `${text.slice(0, 100)}… (${text.length} characters)` : text;
};
const isContainer = value => value !== null && typeof value === 'object';

function differences(committed, generated, path = '') {
  if (JSON.stringify(committed) === JSON.stringify(generated)) return [];
  if (!isContainer(committed) || !isContainer(generated) || Array.isArray(committed) !== Array.isArray(generated)) {
    return [`${path || '(whole file)'}: committed ${show(committed)}, web now ${show(generated)}`];
  }
  const keys = new Set([...Object.keys(committed), ...Object.keys(generated)]);
  const found = [...keys].flatMap(key => differences(committed[key], generated[key], path ? `${path}.${key}` : key));
  return found.length ? found : [`${path || '(whole file)'}: same fields in a different order`];
}

export async function writeOrCheckFixture(writing, paths, fixture) {
  const output = `${JSON.stringify(fixture, null, 2)}\n`;
  if (writing) {
    for (const path of paths) await writeFile(path, output);
    return;
  }
  const drifted = [];
  for (const path of paths) {
    const committed = await readFile(path, 'utf8');
    if (committed === output) continue;
    const fields = differences(JSON.parse(committed), JSON.parse(output));
    drifted.push([relative(root, fileURLToPath(path)), ...(fields.length ? fields : ['formatting only'])].join('\n    '));
  }
  if (drifted.length) throw new Error(`Fixture drifted from the web editor:\n  ${drifted.join('\n  ')}`);
}
