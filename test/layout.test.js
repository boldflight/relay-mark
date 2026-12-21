import assert from 'node:assert/strict';
import test from 'node:test';
import {canonicalEditorSchema} from '../src/editor-schema.js';
import {parseDocument,serializeDocument} from '../src/document-source.js';
import {validateDocument} from '../src/validator.js';
import {validateQuestionProps} from '../src/document-adapter.js';

const node=name=>canonicalEditorSchema.nodes.find(item=>item.name===name);

// Every ordinary block may sit in a layout, as in a callout. A new block type
// fails here until someone decides whether that is still right for it.
test('a layout holds every ordinary block',()=>{
 assert.equal(node('relayLayout').content,'block+');
 assert.deepEqual(canonicalEditorSchema.nodes.filter(item=>(item.group||'').split(' ').includes('block')).map(item=>item.name).sort(),[
  'agentSuggestion','blockquote','bulletList','callout','codeBlock','heading','horizontalRule','image','orderedList','paragraph','questionBlock',
  'relayAction','relayAnchor','relayButton','relayClaim','relayComparison','relayConnection','relayDataView','relayEntityReference','relayEvidence','relayFile',
  'relayLayout','relayNote','relayPropertySheet','relaySourceBundle','relayTranscript','relayUrl','table','taskList','videoEmbed'
 ]);
});

test('a layout says how many columns and which look, and nothing else',()=>{
 assert.deepEqual(Object.keys(node('relayLayout').attrs),['relaymarkId','columns','style','label']);
 const [layout]=parseDocument('@Layout(columns: 2, style: "cards") {\n@FormQuestion(id: "care", type: "short_text") {\nHow are you?\n}\n}',{namespace:'n'}).blocks;
 assert.deepEqual([layout.props.columns,layout.props.style,layout.content[0].type],[2,'cards','relay.form_question']);
 for(const style of ['plain','lead','steps','cards','highlight']){
  const ast=parseDocument(`@Layout(style: "${style}") {\nText\n}`,{namespace:'n'});
  assert.equal(ast.blocks[0].props.style,style);
  assert.deepEqual(parseDocument(serializeDocument(ast)),ast);
 }
 for(const retired of ['hero','story','card','comparison','pricing','cta','editorial'])
  assert.throws(()=>parseDocument(`@Layout(style: "${retired}") {\nText\n}`,{namespace:'n'}),new RegExp('style'),retired);
 assert.throws(()=>parseDocument('@Layout(mode: "adaptive_columns", columns: 2) {\nText\n}',{namespace:'n'}));
 const wide=parseDocument('@Layout(columns: 5) {\nText\n}',{namespace:'n'});
 assert.ok(validateDocument(wide).some(item=>item.code==='relaymark.layout.columns'));
});

test('a page break is not a question',()=>{
 assert.throws(()=>validateQuestionProps({id:'p',type:'page_break',required:false,points:null,min:null,max:null,settings:{}}),/Invalid form type/);
});
