/** Readable Markdown for a line of inline nodes. As in prosemirror-markdown, a
 * mark stays open across the runs that share it, code is written innermost and
 * edge whitespace leaves emphasis. As in mdast-util-to-markdown, a letter that
 * would stop a delimiter from opening or closing is a character reference. */
const delimiters={strong:'**',emphasis:'*',strikethrough:'~~',underline:'<u>',highlight:'<mark>',superscript:'<sup>',subscript:'<sub>'};
const emphasis=new Set(['strong','emphasis','strikethrough']);
const unwritten=new Set(['small_caps','red_letter','ai_authored']);
const order=['link','strong','emphasis','strikethrough','underline','highlight','superscript','subscript'];
// CommonMark's Unicode whitespace; `\s` also takes characters it does not.
const space='[\\t\\n\\v\\f\\r\\p{Zs}]';
const edges=new RegExp('^('+space+'*)([^]*?)('+space+'*)$','u');
const isSpace=new RegExp('^'+space+'$','u');
const isPunctuation=/^[\p{P}\p{S}]$/u;
const has=(marks,mark)=>marks.some(m=>m.key===mark.key);
// A literal tag that would read as a mark is escaped.
const escape=text=>text.replace(/([\\`*_[\]{}]|<(?=\/?(?:u|mark|sup|sub)>))/g,'\\$1');

function codeSpan(text){
 const fence='`'.repeat(Math.max(0,...(text.match(/`+/g)??[]).map(run=>run.length))+1);
 // CommonMark strips one space from each side, so an edge it would misread gains one.
 const pad=/^`|`$/.test(text)||(/^ [^]* $/.test(text)&&/[^ ]/.test(text))?' ':'';
 return fence+pad+text+pad+fence;
}

/** A reference with its label as it reads. Both readers take a reference as one
 * piece, so `*`, `_` or `<` in its label is no syntax. A label they would cut,
 * trim or decode keeps the stored source, which escapes it whole. So does one
 * comrak reads as text: with a `|`, or over 1000 bytes, which 333 UTF-16 units
 * and a space never reach. */
const escapedLabel=/^"|[\r\n[\]\\`|]/;
const longestPlainLabel=333;
function reference({id,label,props}){
 return label.length>longestPlainLabel||label!==label.trim()||escapedLabel.test(label)?props.source:`[[${props.entityType}: ${id} | ${label}]]`;
}

/** One inline node as its written marks and its leaf. */
function run(node){
 if(node.type==='hard_break')return {marks:[],leaf:'  \n',soft:true};
 if(node.type==='relay.entity_ref')return {marks:[],leaf:reference(node),soft:true};
 if(node.type==='relay.tag_ref')return {marks:[],leaf:node.props.source,soft:true};
 const marks=[];let code=false,cursor=node;
 while(cursor.type!=='text'){
  if(cursor.type==='code_span')code=true;
  else if(cursor.type==='link'){
   const title=cursor.props?.title,close=']('+cursor.href+(title!==undefined&&title!==null?' '+JSON.stringify(title):'')+')';
   marks.push({type:'link',key:'link'+close,open:'[',close});
  }else if(delimiters[cursor.type]){const open=delimiters[cursor.type];marks.push({type:cursor.type,key:cursor.type,open,close:open.replace('<','</')});}
  else if(!unwritten.has(cursor.type))throw new TypeError('Unsupported inline projection');
  cursor=cursor.content[0];
 }
 return {marks,text:cursor.text,code};
}

/** Text joined where it is written alike, with edge whitespace as its own soft run. */
function segments(nodes){
 const joined=[];
 for(const next of nodes.map(run)){
  const last=joined.at(-1);
  if(last?.text!==undefined&&next.text!==undefined&&last.code===next.code&&last.marks.length===next.marks.length&&last.marks.every(mark=>has(next.marks,mark)))last.text+=next.text;
  else joined.push(next);
 }
 return joined.flatMap(part=>{
  if(part.soft||part.code)return [part];
  const [,lead,core,trail]=part.text.match(edges);
  return [lead&&{marks:part.marks,text:lead,soft:true},core&&{marks:part.marks,text:core},trail&&{marks:part.marks,text:trail,soft:true}].filter(Boolean);
 });
}

/** A mark covers a reference or a break, and emphasis covers whitespace, only between two runs that have it. */
function settle(parts){
 for(let start=0;start<parts.length;start++){
  if(!parts[start].soft)continue;
  let end=start;while(parts[end+1]?.soft)end++;
  const stretch=parts.slice(start,end+1),before=parts[start-1]?.marks??[],after=parts[end+1]?.marks??[];
  const kept=before.filter(mark=>mark.type!=='link'&&has(after,mark)&&stretch.every(part=>part.text===undefined||has(part.marks,mark)));
  let open=after;
  for(const part of stretch.reverse()){part.marks=[...part.marks.filter(mark=>!emphasis.has(mark.type)&&!has(kept,mark)),...kept];part.next=open;open=open.filter(mark=>has(part.marks,mark));}
  start=end;
 }
 return parts;
}

/** Give every delimiter run neighbors that let CommonMark open and close it. */
function flank(pieces){
 const reference=char=>'&#x'+char.codePointAt(0).toString(16)+';';
 for(let changed=true;changed;){
  changed=false;
  for(let start=0;start<pieces.length;start++){
   const mark=pieces[start].delimiter;if(!mark)continue;
   let end=start;while(pieces[end+1]?.delimiter===mark)end++;
   const group=pieces.slice(start,end+1),plain=char=>char!==undefined&&!isSpace.test(char)&&!isPunctuation.test(char);
   // cmark-gfm looks past `~` for the neighbors of `*`, and markdown-it does not; satisfy both.
   for(const past of mark==='*'?[undefined,'~']:[undefined]){
    let from=start-1,to=end+1;
    while(past&&pieces[from]?.delimiter===past)from--;
    while(past&&pieces[to]?.delimiter===past)to++;
    const left=pieces[from],right=pieces[to],before=left&&[...left.value].at(-1),after=right&&[...right.value][0];
    if(group.some(piece=>piece.opens)&&plain(before)&&isPunctuation.test(after)){left.value=left.value.slice(0,-before.length)+reference(before);changed=true;}
    else if(group.some(piece=>!piece.opens)&&plain(after)&&isPunctuation.test(before)){right.value=reference(after)+right.value.slice(after.length);changed=true;}
   }
   start=end;
  }
 }
 return pieces.map(piece=>piece.value).join('');
}

export function inlineMarkdown(nodes){
 const parts=settle(segments(nodes)),pieces=[],active=[];
 const delimiter=(mark,opens)=>pieces.push({value:opens?mark.open:mark.close,opens,delimiter:emphasis.has(mark.type)?mark.open[0]:undefined});
 const lasts=(mark,index)=>{let end=index;while(parts[end+1]&&has(parts[end+1].marks,mark))end++;return end;};
 parts.forEach((part,index)=>{
  // Emphasis around a mark that ends here ends before this whitespace, not after it.
  let keep=0,ending=false;
  for(;keep<active.length&&has(part.marks,active[keep]);keep++){
   if(ending&&emphasis.has(active[keep].type))break;
   if(part.soft&&!has(part.next,active[keep]))ending=true;
  }
  while(active.length>keep)delimiter(active.pop(),false);
  const opening=part.marks.filter(mark=>!has(active,mark)&&!(part.soft&&emphasis.has(mark.type)));
  opening.sort((a,b)=>lasts(b,index)-lasts(a,index)||order.indexOf(a.type)-order.indexOf(b.type));
  for(const mark of opening){delimiter(mark,true);active.push(mark);}
  pieces.push({value:part.leaf??(part.code?codeSpan(part.text):escape(part.text))});
 });
 while(active.length)delimiter(active.pop(),false);
 return flank(pieces);
}
