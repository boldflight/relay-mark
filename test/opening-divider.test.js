import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {parseDocument, projectDocumentMarkdown} from '../src/document-source.js'

const {cases, refused} = JSON.parse(readFileSync(new URL('../spec/relaymark/collaboration/fixtures/opening-divider.json', import.meta.url)))

// Bug caught: an agent reads a paper that opens with a divider, changes a word
// and writes it back; the text up to the next divider is refused as frontmatter.
for (const {name, markdown, frontmatter, blocks, projected = markdown} of cases) test(`Opening divider: ${name}`, () => {
  const ast = parseDocument(markdown, {namespace: 'opening-divider'})
  assert.deepEqual(ast.blocks.map(block => block.type), blocks)
  assert.deepEqual(ast.frontmatter, frontmatter)
  assert.equal(projectDocumentMarkdown(ast), projected)
})

test('Opening divider: frontmatter with a line that is no field is refused', () => {
  assert.throws(() => parseDocument(refused, {namespace: 'opening-divider'}), /Invalid frontmatter/)
})
