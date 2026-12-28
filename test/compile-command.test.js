import test from 'node:test'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
import {fileURLToPath} from 'node:url'

const path = relative => fileURLToPath(new URL(relative, import.meta.url))
const compile = file => spawnSync(process.execPath, [path('../bin/relaymark.mjs'), 'compile', file], {encoding: 'utf8'})

// Bug caught: a build stops at exit 1 with nothing that says what is wrong or where.
test('relaymark compile says why it failed', () => {
  const file = path('../spec/relaymark/examples/invalid-bodyless-block.relaymark')
  const {status, stdout, stderr} = compile(file)
  assert.equal(status, 1)
  assert.equal(JSON.parse(stdout).type, 'relaymark.document')
  assert.deepEqual(stderr.trimEnd().split('\n'), [2, 3].map(line =>
    `${file}:${line}:1: critical relaymark.syntax.invalid_directive: Directive 'UrlRef' has no body.`))
})
