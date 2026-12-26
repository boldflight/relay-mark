import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { pathToFileURL } from 'node:url';
import { writeOrCheckFixture } from '../scripts/fixture-files.mjs';

// A fixture check that passes on a stale copy, or repairs it, hides that the web and RelayMark disagree.
test('a fixture check names the drifted field in every copy and leaves the files alone', async () => {
  const folder = await mkdtemp(join(tmpdir(), 'relaymark-fixture-'));
  try {
    const [first, second] = ['first.json', 'second.json'].map(name => pathToFileURL(join(folder, name)));
    await writeOrCheckFixture(true, [first, second], { update: 'AQ==', after: { type: 'doc' } });
    await writeOrCheckFixture(false, [first, second], { update: 'AQ==', after: { type: 'doc' } });
    const stale = '{\n  "update": "AQ==",\n  "after": {\n    "type": "old"\n  }\n}\n';
    await writeFile(second, stale);
    await assert.rejects(writeOrCheckFixture(false, [first, second], { update: 'AQ==', after: { type: 'doc' } }),
      error => /second\.json\n\s+after\.type: committed "old", web now "doc"$/.test(error.message) && !error.message.includes('first.json'));
    assert.equal(await readFile(second, 'utf8'), stale);
  } finally {
    await rm(folder, { recursive: true, force: true });
  }
});
