import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {importDocumentSource, projectDocumentMarkdown} from '../src/document-source.js'
import {relayMarkToProseMirror, proseMirrorToRelayMark} from '../src/document-adapter.js'

const fixture = JSON.parse(readFileSync(new URL('../spec/relaymark/collaboration/fixtures/markdown-mark-runs.json', import.meta.url)))
const read = markdown => importDocumentSource(markdown, {namespace: 'mark-runs'}).document
const runs = ast => relayMarkToProseMirror(ast).content[0].content
const paragraph = content => proseMirrorToRelayMark({type: 'doc', content: [{type: 'paragraph', attrs: {relaymarkId: 'b9712027d18db448e8514cea7c215d6f7'}, content}]})

// Bug caught: an agent reads a note, edits another paragraph and writes the
// body back; a bold phrase with code, italic or a reference in it comes back
// with its markers moved, then as literal asterisks.
for (const {name, markdown, content} of fixture.cases) test(`Markdown round trip: ${name}`, () => {
  const ast = read(markdown)
  assert.deepEqual(runs(ast), content)
  assert.equal(projectDocumentMarkdown(ast), markdown + '\n')
})

// Bug caught: an agent reads a table and writes it back; the chip in a cell
// comes back as literal brackets, one of them lost.
for (const {name, markdown, cell: [row, column], content} of fixture.reference_cells) test(`Markdown round trip: ${name}`, () => {
  const ast = read(markdown)
  assert.deepEqual(relayMarkToProseMirror(ast).content[0].content[row].content[column].content[0].content, content)
  assert.equal(projectDocumentMarkdown(ast), markdown + '\n')
})

for (const {name, content, projected} of fixture.edge_whitespace) test(`Markdown projection: ${name}`, () => {
  const once = projectDocumentMarkdown(paragraph(content))
  assert.equal(once, projected + '\n')
  assert.equal(projectDocumentMarkdown(read(once)), once)
})

// Bug caught: an agent reads a chip's title as escape codes; or a title written
// plain comes back as emphasis, literal brackets or another title.
const {longest_plain: longest, plain, escaped} = fixture.reference_labels
const long = `*字*${'字'.repeat(longest - 3)}`
const plainSource = label => `[[Task: 9712027d-18db-448e-8514-cea7c215d6f7 | ${label}]]`
const escapedSource = label => plainSource(`"${label.split('').map(unit => `\\u${unit.charCodeAt(0).toString(16).padStart(4, '0')}`).join('')}"`)
const labels = [...[...plain, long].map(label => [label, plainSource(label)]), ...[...escaped, `${long}字`].map(label => [label, escapedSource(label)])]
for (const [label, written] of labels) test(`Markdown reference label: ${JSON.stringify(label.slice(0, 30))}, ${label.length} units`, () => {
  const italic = text => ({type: 'text', marks: [{type: 'italic'}], text})
  const chip = {type: 'relayReference', attrs: {entityType: 'Task', entityId: '9712027d-18db-448e-8514-cea7c215d6f7', label, source: escapedSource(label)}}
  // Two in one emphasized line, where a stray delimiter would find a partner.
  const content = [italic('see '), chip, italic(' and '), chip, italic(' today')]
  const markdown = projectDocumentMarkdown(paragraph(content))
  assert.equal(markdown, `*see ${written} and ${written} today*\n`)
  assert.deepEqual(runs(read(markdown)), content)
})

// Bug caught: an underlined word an agent reads and writes back becomes the
// words "<u>" and "</u>"; or half a pair swallows the text after it.
const words = content => content.map(run => [run.text, (run.marks ?? []).map(mark => mark.type)])
const joined = pairs => pairs.reduce((out, [text, marks]) => {
  const last = out.at(-1)
  if (last && String(last[1]) === String(marks)) last[0] += text
  else out.push([text, marks])
  return out
}, [])
for (const {name, markdown, content} of fixture.literal_tags) test(`Markdown import keeps literal tags: ${name}`, () => {
  const ast = read(markdown)
  assert.deepEqual(joined(words(runs(ast))), joined(words(content)))
  const once = projectDocumentMarkdown(ast)
  assert.equal(projectDocumentMarkdown(read(once)), once)
})
