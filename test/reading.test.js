import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {relayMarkToProseMirror, proseMirrorToRelayMark} from '../src/document-adapter.js'
import {importDocumentSource, parseDocument, renderDocument, projectDocumentMarkdown, serializeDocument} from '../src/document-source.js'
import {importDocumentHTML} from '../src/document-html.js'
import {documentToSnapshot, snapshotToDocument} from '../src/document-snapshot.js'
import {validateJSONSchema} from '../src/json-schema.js'

const read = path => JSON.parse(readFileSync(new URL(`../spec/relaymark/${path}`, import.meta.url)))
const marks = read('collaboration/fixtures/reading-marks.json')
const longForm = read('reading/long-form-v1.json').cases

test('small capitals and red letters map between AST and ProseMirror, render marked and leave only the words in Markdown', () => {
  assert.deepEqual(relayMarkToProseMirror(marks.ast), marks.prosemirror)
  assert.deepEqual(proseMirrorToRelayMark(marks.prosemirror), marks.ast)
  assert.equal(renderDocument(marks.ast), marks.html)
  assert.equal(projectDocumentMarkdown(marks.ast), marks.markdown)
  assert.deepEqual(snapshotToDocument(documentToSnapshot(marks.ast)).blocks, marks.ast.blocks)
  const pasted = importDocumentHTML({html: marks.html, namespace: 'reading'}).document
  assert.deepEqual(pasted.blocks[0].content, marks.ast.blocks[0].content)
})

test('long-form documents are valid and keep the em spaces that set a poetic line', () => {
  const schemaURL = new URL('../spec/relaymark/schemas/relaymark-document.schema.json', import.meta.url)
  for (const {input} of longForm) {
    assert.deepEqual(validateJSONSchema(input, JSON.parse(readFileSync(schemaURL)), fileURLToPath(schemaURL)), [])
    assert.deepEqual(snapshotToDocument(documentToSnapshot(input)).blocks, input.blocks)
  }
  const words = value => JSON.stringify(value).match(/"\u2003+/gu)
  const psalm = longForm[0].input
  assert.deepEqual(words(parseDocument(serializeDocument(psalm), {namespace: 'reading'}).blocks), words(psalm.blocks))
  const verse = {type: 'relaymark.document', blocks: psalm.blocks.slice(0, 4)}
  assert.deepEqual(words(importDocumentSource(projectDocumentMarkdown(verse), {namespace: '9b3f4c1a-7d52-4e08-8a6b-1c2d3e4f5a6b'})), words(verse.blocks))
})
