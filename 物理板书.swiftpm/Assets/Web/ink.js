'use strict';
let previousCells = new Map();
let paintedGeneration=0;
const privateHan={family:'RequestedInk',face:null,revision:0};
const privateLatin={family:'RequestedLatin',face:null,revision:0};
async function replacePrivateType(slot,src) {
  // Revisions belong to one language: a late English load may not cancel
  // an unrelated Chinese choice or replace a newer English selection.
  const revision=++slot.revision;
  const mime=src && src.startsWith('T1RUTw') ? 'otf':'ttf';
  const face=src ? await new FontFace(slot.family,
    'url("data:font/'+mime+';base64,'+src+'")').load() : null;
  if (revision!==slot.revision) return false;
  ++generation;
  previousCells.clear();
  if (slot.face) document.fonts.delete(slot.face);
  if (face) document.fonts.add(face);
  slot.face=face;
  return true;
}
function registerType(src) {return replacePrivateType(privateHan,src)}
function registerEnglishType(src) {return replacePrivateType(privateLatin,src)}
function makeSpan(txt,style) {
  const v=document.createElement('span');v.className=style;v.textContent=txt;return v
}
// A large reference em improves precision of thin rules, scripts and nested
// positions in WebKit. The resulting PDF retains real fonts and vector paths.
let generation = 0;
let operatorFonts;
const chineseFaces=new Map();
const englishFaces = new Map();
// Bind measurements to the same document and FontFaceSet as the PDF.
const measuringCanvas = document.createElement('canvas');
measuringCanvas.hidden=true;
document.body.appendChild(measuringCanvas);
const canvas = measuringCanvas.getContext('2d');
const han = /^[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]/u;
const parts = /[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]+|[^\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]+/gu;
const blanks = /[\s\u200b-\u200f\u2060\ufeff]/gu;

// Treat a combining mark and its base as a single upright glyph. IDs and
// orientation come from the source geometry, never from a TeX aspect ratio.
const grapheme = typeof Intl.Segmenter === 'function'
  ? new Intl.Segmenter('zh-Hans',{granularity:'grapheme'}) : null;
function buildColumn(el, value) {
  const text = value.replace(blanks,'');
  const characters = grapheme ? Array.from(grapheme.segment(text),p=>p.segment) : Array.from(text);
  if (!characters.length || characters.length > 240) throw new Error('Invalid column');
  el.classList.add('ink-column');
  for (const ch of characters) {
    const cell = makeSpan('', 'ink-letter');
    cell.append(makeSpan(ch,han.test(ch)?'zh':'latin'),makeSpan('', 'ink-baseline'));
    el.append(cell);
  }
}

// Build the same display fractions as the vector insert catalogue. Temporary
// per-token paint lets KaTeX do the spacing, centering and script placement
// while still giving us a target for each original, independently locked cell.
// No HTML commands or trusted input. Restore actual pen colours before paint.
function fractionInput(v) {
  if (![2,4].includes(v.lanes) || !Number.isFinite(v.em) || v.em<=0 ||
      !Array.isArray(v.parts) || !v.parts.length) throw Error('Invalid fraction');
  const rows=Array(v.lanes+1).fill(''), indices=new Map(), test=document.createElement('span');
  for (const [i,p] of v.parts.entries()) {
    if (!Number.isInteger(p.row) || p.row< -1 || p.row>=v.lanes || !p.value ||
        !['base','lower','upper'].includes(p.slot)) throw Error('Invalid lane');
    const key='#'+(0x780000+i).toString(16);
    test.style.color=key;
    indices.set(test.style.color,i);
    const token='\\textcolor{'+key+'}{'+p.value+'}';
    if (p.slot==='base') rows[p.row+1]+=token;
    else rows[p.row+1]+=(p.slot==='upper'?'^':'_')+'{'+token+'}';
  }
  const lead=rows.shift();
  if (lead && !(v.axis>0 && v.axis<1)) throw Error('Invalid equation axis');
  if (rows.some(v=>!v)) throw Error('Incomplete fraction');
  const frac=(a,b)=>'\\dfrac{'+a+'}{'+b+'}';
  const top=frac(rows[0],rows[1]);
  return {tex:lead+(rows.length===2 ? top:frac(top,frac(rows[2],rows[3]))),indices};
}

// Match the plate generator's 48 px design size. CSS snaps rule borders
// to device pixels before the outer transform, so matching the final em
// alone would leave handwritten rules visibly heavier.
const plateEm=48;
function fractionNodes(el,v,trace) {
  const parts=v.parts.map(()=>[]);
  for (const node of el.querySelectorAll('[style*="color"]')) {
    const index=trace.indices.get(node.style.color);
    if (index===undefined) continue;
    const ink=v.parts[index].color;
    node.style.color=/^#[0-9a-f]{6}$/i.test(ink || '') ? ink:'#14202B';
    // Include the actual ink height, not the em box. An exponent and a
    // subscript can occupy the same column without sharing a hit target.
    const baseline=node.childNodes.length===1 && node.firstChild.nodeType===3 ?
      makeSpan('','ink-baseline'):null;
    if (baseline) node.append(baseline);
    parts[index].push({node,baseline});
  }
  const bars=Array.from(el.querySelectorAll('.frac-line'));
  const axis=bars.find(line=>!line.closest('.mfrac')?.parentElement?.closest('.mfrac'));
  if (!axis || parts.some(p=>!p.length)) throw Error('Unmapped operand');
  return {parts,bars,axis,em:v.em,anchor:v.axis};
}

function fractionFit(run,w,h) {
  const {parts,bars,axis,em,anchor}=run.fraction;
  const base=run.el.getBoundingClientRect();
  function rect(node) {
    const b=node.getBoundingClientRect();
    return {left:b.left-base.left,top:b.top-base.top,right:b.right-base.left,bottom:b.bottom-base.top};
  }
  function union(list) {
    return {left:Math.min(...list.map(r=>r.left)),top:Math.min(...list.map(r=>r.top)),
            right:Math.max(...list.map(r=>r.right)),bottom:Math.max(...list.map(r=>r.bottom))};
  }
  const hits=parts.map(marks=>union(marks.map(({node,baseline})=>{
    const box=rect(node);
    if (!baseline) return box;
    const m=glyphs(node), y=rect(baseline).top;
    if (m.actualBoundingBoxAscent+m.actualBoundingBoxDescent>0) {
      // Italic f, j and Greek descenders can reach beyond the advance.
      // The parent clips to the template, so include these pixels in the fit.
      box.right=Math.max(box.right,box.left+m.actualBoundingBoxRight);
      box.left-=Math.max(0,m.actualBoundingBoxLeft);
      box.top=y-m.actualBoundingBoxAscent;
      box.bottom=y+m.actualBoundingBoxDescent;
    }
    return box;
  })));
  const line=rect(axis);
  const cx=(line.left+line.right)*.5, cy=(line.top+line.bottom)*.5;
  // WebKit may clamp the negative descent of an equals sign to zero.
  // Use the actual outer rule to centre its correction target too.
  for (const [i,marks] of parts.entries()) {
    if (marks.length===1 && marks[0].node.textContent==='=' && marks[0].node.closest('.mfrac')==null) {
      const half=Math.max(plateEm*.06,cy-hits[i].top);
      hits[i].top=cy-half; hits[i].bottom=cy+half;
    }
  }
  const rules=bars.map(rect).sort((a,b)=>a.top-b.top);
  const boxes=hits.concat(rules);
  if (boxes.some(r=>!(r.right>r.left && r.bottom>r.top))) return null;
  const b=union(boxes);
  const pad=Math.min(2,w*.047,h*.047);
  // Preserve the right-hand guide's centre when there is space. Move
  // the complete run only enough to keep the original TeX spacing intact.
  const widthFit=anchor ? (w-2*pad)/(b.right-b.left) : (w*.5-pad)/Math.max(cx-b.left,b.right-cx);
  const k=Math.min(em/plateEm,widthFit,(h*.5-pad)/Math.max(cy-b.top,b.bottom-cy));
  if (!(k>0 && Number.isFinite(k))) return null;
  const dx=anchor ? Math.max(pad-b.left*k,Math.min(w-pad-b.right*k,w*anchor-cx*k)) : w*.5-cx*k;
  const dy=h*.5-cy*k;
  const geometry=[b,...boxes].flatMap(a=>[dx+a.left*k,dy+a.top*k,(a.right-a.left)*k,(a.bottom-a.top)*k]);
  return {run,b,k,dx,dy,geometry,score:k,tight:false};
}

function buildRun(v, inline) {
  const el = document.createElement('div');
  el.className = 'run';
  if (v.math) {
    let value=v.role==='summation' && v.project ? v.value.replace(/^\\sum(?=[_^])/,'\\sum\\limits'):v.value;
    // A complete freehand ratio can arrive as a single TeX fragment.
    // Use the same full-sized inner quotients as the Young-modulus plate.
    if (!v.slot && /\\d?frac\b[\s\S]*\{\s*\\d?frac\b/.test(value))
      value=value.replace(/\\frac(?![A-Za-z])/g,'\\dfrac');
    katex.render((inline ? '\\textstyle ' : '\\displaystyle ') + value, el, {
      displayMode:false, output:'html', throwOnError:true, trust:false, strict:'ignore',
      minRuleThickness:0.05, maxSize:6, maxExpand:180
    });
    if (v.parts || (!v.slot && /\\d?frac(?![A-Za-z])/.test(value))) {
      el.style.fontSize=plateEm+'px';
      el.querySelector('.katex').style.lineHeight='normal';
    }
    if (/^[±∓=+−×÷∼∝≤≥]$/u.test(el.textContent)) el.append(makeSpan('', 'ink-baseline'));
    // When space is tight we may reduce only automatic relation and binary
    // operator spacing. Keep explicit thin spaces in numbers and SI units.
    for (const s of el.querySelectorAll('.katex-base > .mspace, .base > .mspace')) {
      if (s.style.marginRight === '0.2778em') s.classList.add('ink-rel-gap');
      if (s.style.marginRight === '0.2222em') s.classList.add('ink-bin-gap');
    }
  } else if (v.vertical === true) {
    buildColumn(el,v.value);
  } else {
    for (const s of v.value.match(parts) || []) el.append(makeSpan(s,han.test(s)?'zh':'latin'));
    el.append(makeSpan('', 'ink-baseline'));
  }
  // Stroke the existing glyph outline without changing advances or baselines.
  // Math layout owns its own rules, limits and script sizes.
  if (!v.math && Number.isFinite(v.strokeEm) && v.strokeEm>0)
    el.style.webkitTextStrokeWidth=Math.min(0.035,v.strokeEm)+'em';
  if (!el.textContent.replace(blanks,'') || el.querySelector('.katex-error')) throw new Error('Empty ink');
  return el;
}

function glyphs(run) {
  const css = getComputedStyle(run);
  canvas.font = [css.fontStyle,css.fontWeight,css.fontSize,css.fontFamily].join(' ');
  return canvas.measureText(run.textContent);
}

function textBox(el, origin) {
  const baseline = el.lastElementChild.getBoundingClientRect().top - origin.top;
  let top = Infinity, bottom = -Infinity, left = Infinity, right = -Infinity;
  for (const run of el.querySelectorAll('.zh, .latin')) {
    if (!run.textContent.trim()) continue;
    const m = glyphs(run);
    const x = run.getBoundingClientRect().left - origin.left;
    top = Math.min(top,baseline - m.actualBoundingBoxAscent);
    bottom = Math.max(bottom,baseline + m.actualBoundingBoxDescent);
    left = Math.min(left,x - m.actualBoundingBoxLeft);
    right = Math.max(right,x + m.actualBoundingBoxRight);
  }
  if (right > left && bottom > top) return {top,bottom,left,right,baseline};
  return null;
}

function measure(el,math) {
  const rect = el.getBoundingClientRect();
  if (!rect.width || !rect.height) return null;
  if (!math) return textBox(el,rect);
  // A freestanding operator is aligned by its own ink, not by its position
  // above/below a missing equation baseline.
  if (el.lastElementChild.matches('.ink-baseline')) {
    const symbol=el.querySelector('.mord, .mrel, .mbin');
    if (symbol) {
      const m=glyphs(symbol);
      const base=el.lastElementChild.getBoundingClientRect().top-rect.top;
      const x=symbol.getBoundingClientRect().left-rect.left;
      // For =, − and ∼ both strokes sit above the baseline; some WebKit
      // versions clamp their negative descent to zero. TeX's axis is 0.25em.
      if (/^[=−∼]$/u.test(symbol.textContent)) {
        const em=parseFloat(getComputedStyle(symbol).fontSize);
        const axis=base-.25*em;
        const half=Math.max(.03*em,m.actualBoundingBoxAscent-.25*em);
        return {top:axis-half,bottom:axis+half,left:x-m.actualBoundingBoxLeft,right:x+m.actualBoundingBoxRight};
      }
      if (m.actualBoundingBoxAscent+m.actualBoundingBoxDescent>0) {
        return {top:base-m.actualBoundingBoxAscent,bottom:base+m.actualBoundingBoxDescent,
                left:x-m.actualBoundingBoxLeft,right:x+m.actualBoundingBoxRight};
      }
    }
  }
  // KaTeX 0.19 uses prefixed class names. Each outer strut encodes the
  // ascent/depth of one TeX box. Including nested struts double-counts scripts.
  const struts = el.querySelectorAll('.katex-html > .katex-base > .katex-strut, .katex-html > .base > .strut');
  let top = Infinity,bottom = -Infinity;
  for (const s of struts) {
    const b = s.getBoundingClientRect();
    top = Math.min(top, b.top-rect.top);
    bottom = Math.max(bottom, b.bottom-rect.top);
  }
  if (!(bottom > top)) return null;
  // The descenders of italic p, j, f and Greek letters can extend left of
  // their advance box. Allow the ink, not just the glyph origin, to fit.
  const first = el.querySelector('.mathnormal');
  let left = 0;
  if (first) {
    const x = first.getBoundingClientRect().left - rect.left;
    if (x < 12) left = Math.min(0,x - (glyphs(first).actualBoundingBoxLeft || 0));
  }
  return {top,bottom,left,right:rect.width};
}

// WebKit can resolve a downloaded calligraphy face differently on a detached
// canvas and clamp glyph descents to zero. Measure its actual alpha on a
// hidden, document-bound probe. Only metrics are retained for this layout.
// The final layer still uses the font's own vector outlines.
let columnProbe;
function columnBounds(cell, cache, free=false) {
  try {
    if (!columnProbe) {
      const source=document.createElement('canvas');
      source.width=256; source.height=240; source.hidden=true;
      document.body.appendChild(source);
      columnProbe=source.getContext('2d',{willReadFrequently:true});
    }
    const mark=cell.firstElementChild, css=getComputedStyle(mark);
    const font=[css.fontStyle,css.fontWeight,css.fontSize,css.fontFamily].join(' ');
    const key=font+'|'+mark.textContent;
    let bounds=cache.get(key);
    if (!bounds) {
      const ctx=columnProbe;
      ctx.clearRect(0,0,256,240);
      ctx.font=font;
      // A short word can exceed this glyph probe. Reduce only the width of
      // the measurement canvas, then restore bounds in reference pixels.
      const sx=free ? Math.min(1,150/Math.max(1,ctx.measureText(mark.textContent).width)) : 1;
      ctx.save();
      try {ctx.scale(sx,1);ctx.fillText(mark.textContent,64/sx,152)}
      finally {ctx.restore()}
      const pixels=ctx.getImageData(0,0,256,240).data;
      let l=256,t=240,r=0,b=0;
      for (let i=3;i<pixels.length;i+=4) if (pixels[i]>16) {
        const x=(i>>2)&255,y=i>>10;
        l=Math.min(l,x); t=Math.min(t,y); r=Math.max(r,x+1); b=Math.max(b,y+1);
      }
      ctx.clearRect(0,0,256,240);
      if (r>l && b>t && l>0 && r<256 && t>0 && b<240) {
        bounds={left:(l-64)/sx,right:(r-64)/sx,top:t-152,bottom:b-152};
        cache.set(key,bounds);
      }
    }
    if (bounds) {
      const base=cell.lastElementChild.getBoundingClientRect().top-cell.getBoundingClientRect().top;
      return {left:bounds.left,right:bounds.right,top:base+bounds.top,bottom:base+bounds.bottom};
    }
  } catch {}
  return textBox(cell,cell.getBoundingClientRect());
}

// Give all letters the same em scale. Align the actual glyphs, including
// slanted overhangs, not their unequal line boxes. First and last ink stay
// anchored to the column ends even when the narrowest axis limits the scale.
function fitColumn(run,w,h) {
  const cells = Array.from(run.el.children);
  const ink = cells.map(cell=>columnBounds(cell,run.columnCache));
  if (!cells.length || ink.some(b=>!b)) return null;
  const heights=ink.map(b=>b.bottom-b.top);
  const maxWidth=Math.max(...ink.map(b=>b.right-b.left));
  const n=cells.length;
  let step=0;
  for (let i=1;i<n;i++) step=Math.max(step,(heights[i-1]+heights[i])/2+10);
  const extent=(heights[0]+heights[n-1])/2+step*(n-1);
  const pad=Math.min(1.3,Math.max(.8,Math.min(w,h/n)*.038),w*.10,h*.08);
  const k=Math.min((w-2*pad)/maxWidth,(h-2*pad)/extent);
  if (!(k>0 && Number.isFinite(k)) || Math.max(...heights)*k < 2.5) return null;
  const first=n===1 ? h/2 : pad+heights[0]*k/2;
  const gap=n===1 ? 0 : (h-pad-heights[n-1]*k/2-first)/(n-1);
  const placements=ink.map((b,i)=>({
    cell:cells[i], x:w/2-(b.left+b.right)*k/2, y:first+i*gap-(b.top+b.bottom)*k/2
  }));
  return {run,k,placements,score:k,tight:false};
}

// Measure simple TeX runs by visible outlines and the baseline of each
// strut. Nested layouts retain KaTeX's complete box for rules and scripts.
function penMathBox(el) {
  if (el.lastElementChild.matches('.ink-baseline')) return null;
  const origin=el.getBoundingClientRect();
  let top=Infinity,bottom=-Infinity,left=Infinity,right=-Infinity;
  for (const base of el.querySelectorAll('.katex-html > .katex-base, .katex-html > .base')) {
    const strut=base.firstElementChild;
    if (!strut?.matches('.katex-strut, .strut')) return null;
    const y=strut.getBoundingClientRect().bottom-origin.top+(parseFloat(getComputedStyle(strut).verticalAlign) || 0);
    for (const node of base.children) {
      if (node===strut || node.matches('.mspace')) continue;
      if (node.children.length || !node.matches('.mord,.mrel,.mbin,.mopen,.mclose,.mpunct')) return null;
      const m=glyphs(node), x=node.getBoundingClientRect().left-origin.left;
      left=Math.min(left,x-m.actualBoundingBoxLeft);
      right=Math.max(right,x+m.actualBoundingBoxRight);
      top=Math.min(top,y-m.actualBoundingBoxAscent);
      bottom=Math.max(bottom,y+m.actualBoundingBoxDescent);
    }
  }
  return right>left && bottom>top ? {left,right,top,bottom}:null;
}
// A free fragment's rectangle comes from the user's actual pen marks.
// Keep its centre and height, allowing bounded width changes within it.
function penFit(run,w,h,b) {
  const direct=run.math && penMathBox(run.el);
  if (direct) b=direct;
  if (!run.math && run.el.children.length===2 && run.el.textContent.length<=24)
    b=columnBounds(run.el,run.columnCache,true) || b;
  const stroke=parseFloat(run.el.style.webkitTextStrokeWidth) || 0;
  const extra=stroke*55; // half a stroke in the 100/108 px reference faces
  const width=b.right-b.left+2*extra, height=b.bottom-b.top+2*extra;
  const px=Math.min(.5,w*.035);
  const py=direct ? Math.min(.55,h*.022) : run.math ? Math.min(2,h*.045) : Math.min(.42,h*.024);
  const across=(w-2*px)/width, down=(h-2*py)/height;
  // A very narrow handwritten i needs a narrower face than a whole
  // formula. Limit distortion when a correction changes the aspect ratio.
  const narrow=/^[iIjlf1]$/.test(run.el.textContent);
  const minRatio=narrow ? Math.max(.19,Math.min(.32,1.30*w/h)) : .60;
  const k=Math.min(down,across/minRatio);
  const kx=Math.min(across,k*(run.math ? 1.10:1.18));
  if (!(kx>0 && Number.isFinite(kx) && k>0 && Number.isFinite(k))) return null;
  const dx=w/2-(b.left+b.right)*kx/2, dy=h/2-(b.top+b.bottom)*k/2;
  return {run,b,k,kx,dx,dy,score:Math.min(k,kx)*(run.inline ? .88:1),tight:across < down*.97};
}

function fit(run,w,h) {
  if (run.fraction) return fractionFit(run,w,h);
  if (run.el.classList.contains('ink-column')) return fitColumn(run,w,h);
  const b = measure(run.el,run.math);
  if (!b) return null;
  if (run.slot==='' && !run.role) return penFit(run,w,h,b);
  const single = run.math && run.el.textContent.replace(blanks,'').length <= 2;
  const pad = run.math ? Math.min(3.2,Math.max(1.1,h*(single ? .076 : .058))) : 1.2;
  const optical = run.slot==='group' && run.role!=='structure' ? .86:1;
  const vertical = optical*(h - Math.min(pad, h*.079)) / (b.bottom-b.top);
  const horizontal = (w - Math.min(run.math ? 1.3 : 3.2, w*.094)) / (b.right-b.left);
  // Bound the optical size of punctuation and single-letter symbols in
  // a cell. A dot or minus must not grow to fill an entire square.
  const sizeLimit = run.role === 'element' ? h/99 : (run.role==='fraction' || run.role==='fractionPart') ? h/90 : (run.slot ? h/75 : Infinity);
  let k = Math.min(horizontal,vertical,sizeLimit);
  let baseline;
  if (!run.math && (run.slot==='whole' || run.slot==='word') && /^[A-Za-z ]+$/.test(run.value)) {
    // Keep the relative x-height of small letters and the descenders of g,
    // p, q and y. A common baseline is local to a cell, independent of the
    // neighbours, so even a word written one letter at a time stays steady.
    const latin=run.el.querySelector('.latin');
    if (latin && Number.isFinite(b.baseline)) {
      glyphs(latin);
      const ref=canvas.measureText('Hgjpqy');
      const above=ref.actualBoundingBoxAscent,below=Math.max(0,ref.actualBoundingBoxDescent);
      if (above>0) {
        const refScale=h*.90/(above+below);
        baseline=h*.05+above*refScale;
        const ascent=Math.max(1,b.baseline-b.top),descent=Math.max(1,b.bottom-b.baseline);
        k=Math.min(horizontal,refScale,(baseline-h*.035)/ascent,(h*.97-baseline)/descent);
      }
    }
  }
  if (!(k>0 && Number.isFinite(k))) return null;
  // Prefer full-size numerators unless an inline fraction gives its body
  // substantially more room. Never stretch one axis independently.
  const score = k * (run.inline ? (run.el.querySelector('.mfrac') ? .745 : .88) : 1);
  return {run,b,k,baseline,score,tight:horizontal < vertical*.97};
}

// Geometry in a reusable cell remains local to the cell, even after moving
// it with the lasso. Use DOM text ranges after shaping to find tap targets.
function localProjection(g,run,b,k,dx,dy) {
  const ink=[dx+b.left*k,dy+b.top*k,(b.right-b.left)*k,(b.bottom-b.top)*k];
  if (run.role!=='naturalWord') return ink;
  const text=run.el.querySelector('.latin')?.firstChild;
  if (!text || text.nodeType!==3 || text.length!==run.value.length) return [];
  const left=g.box.getBoundingClientRect().left, range=document.createRange();
  const bounds=[];
  for (let i=0;i<text.length;i++) {
    range.setStart(text,i);
    range.setEnd(text,i+1);
    const a=range.getBoundingClientRect();
    bounds.push([a.left-left,a.right-left]);
  }
  // Ligatures can share an advance. Interpolate the caret positions of
  // multi-letter glyphs while keeping the glyph connected for printing.
  const edges=[Math.max(0,Math.min(ink[0],bounds[0][0]))];
  for (let i=1;i<bounds.length;i++) edges.push((bounds[i-1][1]+bounds[i][0])/2);
  edges.push(Math.min(g.w,Math.max(ink[0]+ink[2],bounds[bounds.length-1][1])));
  const first=edges[0], width=edges[edges.length-1]-first;
  if (!(width>0)) return [];
  for (let i=1;i<edges.length-1;i++) {
    const proposed=edges[i]*.92+(first+width*i/text.length)*.08;
    edges[i]=Math.max(edges[i-1]+.05,Math.min(edges[edges.length-1]-.05*(text.length-i),proposed));
  }
  for (let i=0;i<text.length;i++) if (text.data[i]!==' ') ink.push(edges[i],edges[i+1]);
  return ink;
}
async function layoutInk(items,W,H,face='A',hanChoice='Z',personal=false,project=false,personalEnglish=false) {
  const ticket=++generation;
  if ((personal && !privateHan.face) || (personalEnglish && !privateLatin.face))
    throw Error('Selected font is not loaded');
  const main=document.querySelector('main');
  const fallback='Note'+(/^[A-L]$/.test(face) ? face : 'A');
  const family=personalEnglish ? privateLatin.family+', '+fallback:fallback;
  main.style.setProperty('--english-note',family);
  const chinese='InkChinese'+(/^[LMCQSD]$/.test(hanChoice)?hanChoice:'');
  main.style.setProperty('--han-note',chinese);
  main.style.setProperty('--han-front',personal ? privateHan.family:chinese);
  const cells=new Map();
  // Keep unchanged neighbours in the live tree. Reattaching hundreds of
  // identical glyphs causes WebKit to shape and lay out the whole page again.
  // Reconcile in document order, so PDF text extraction order stays stable.
  const patch=paintedGeneration===ticket-1 && previousCells.size>0 &&
    previousCells.size===main.childElementCount && items.every(v=>!!v.slot);
  if (patch) {
    const kept=new Set(items.map(v=>v.id));
    for (const [id,cell] of previousCells) if (!kept.has(id)) cell.box.remove();
  } else main.replaceChildren();
  let cursor=main.firstElementChild;
  function appendBox(node) {
    if (!patch) main.appendChild(node);
    else if (node===cursor) cursor=cursor.nextElementSibling;
    else main.insertBefore(node,cursor);
  }
  main.style.width=W+'px';main.style.height=H+'px';
  const failed=[],groups=[],columnCache=new Map(),projections={};
  const locations=new Map();
  function remember(id,box,fraction) {
    if(!project || !box?.length) return;
    const p=locations.get(id);
    if(!p)return;
    projections[id]=box.map((n,i)=> fraction ?
      (i%2===0 ? (n+(i%4===0?p.x:0))/W:(n+(i%4===1?p.y:0))/H) : i<4 ? (i%2===0 ? (n+(i===0?p.x:0))/W:(n+(i===1?p.y:0))/H) : (n+p.x)/W);
  }
  for (const v of items) {
    const x=v.x*W,y=v.y*H,w=v.w*W,h=v.h*H;
    // Reuse only an already measured, identical cell from the previous
    // frame. A correction, color change or font change always builds anew.
    if (v.project) locations.set(v.id,{x,y});
    const previous=v.slot && previousCells.get(v.id);
    const key=v.slot && JSON.stringify([v.value,v.math,v.vertical,v.slot,v.role,!!v.project,v.color,w,h,v.math?0:v.strokeEm,
      v.math?'':family,v.math?'':chinese,!!personal,v.parts?.map(p=>[p.row,p.slot,p.value,p.color]),v.lanes,v.em,v.axis]);
    if (previous && previous.key===key && Number.isFinite(x) && Number.isFinite(y)) {
      if (previous.box.style.left!==x+'px') previous.box.style.left=x+'px';
      if (previous.box.style.top!==y+'px') previous.box.style.top=y+'px';
      appendBox(previous.box);
      cells.set(v.id,previous);
      remember(v.id,previous.geometry,v.parts);
      continue;
    }
    if (patch && previous) {
      if (cursor===previous.box) cursor=cursor.nextElementSibling;
      previous.box.remove();
    }
    const box=document.createElement('div');
    box.className='ink-box';
    if (/^#[0-9a-f]{6}$/i.test(v.color || '')) box.style.color=v.color;
    if (![x,y,w,h].every(Number.isFinite) || w<1 || h<1 || typeof v.value!=='string' ||
        /[\ufffd\ufffc]/u.test(v.value) || (v.math && (
          /^[□▢☐◻]+$/u.test(v.value.trim()) ||
          /\\(?:color|textcolor|colorbox|phantom|vphantom|hphantom)\b/.test(v.value) ||
          /\\(?:sqrt|boxed|fbox|[dt]?frac)\s*\{\s*\}/.test(v.value)))) {
      failed.push(v.id);continue;
    }
    Object.assign(box.style,{left:x+'px',top:y+'px',width:w+'px',height:h+'px'});
    const choices=[];
    const displayFraction=v.parts || /\\d?frac(?![A-Za-z])/.test(v.value);
    const styles=v.math && !displayFraction && v.role!=='summation' && v.role!=='limit' &&
      /\\(?:sum|prod|int|lim|sqrt|binom)(?![A-Za-z])/.test(v.value) ? [false,true] : [false];
    for (const inline of styles) {
      try {
        const trace=v.parts ? fractionInput(v):null;
        const el=buildRun(trace ? {...v,value:trace.tex}:v,inline);
        const fraction=trace ? fractionNodes(el,v,trace):null;
        box.append(el);choices.push({el,math:v.math,inline,columnCache,slot:v.slot,role:v.role,value:v.value,fraction});
      } catch {}
    }
    if (!choices.length) {failed.push(v.id);continue}
    appendBox(box);
    groups.push({id:v.id,w,h,box,choices,key});
  }
  // Flush once before waiting. WebKit starts loading a font only after it has
  // determined that some glyph in the current layout uses it.
  void main.offsetHeight;
  // Both display sizes take part in fitting a standalone ∫. WebKit can
  // otherwise measure one variant while its local font is still loading.
  if (main.querySelector('.op-symbol')) {
    if (!operatorFonts) operatorFonts=Promise.allSettled([
      document.fonts.load('100px KaTeX_Size1','∫'),
      document.fonts.load('100px KaTeX_Size2','∫')
    ]);
    await operatorFonts;
  }
  // fonts.ready can be fulfilled before a newly inserted Chinese run has
  // requested its font. This matters just as much for a single Han cell as
  // it does for a vertical column. Keep only completed face-load promises.
  if (main.querySelector('.cjk_fallback')) await document.fonts.load('100px InkChineseM','加热');
  if (!chineseFaces.has(chinese) && main.querySelector('.zh'))
    chineseFaces.set(chinese,document.fonts.load('108px '+chinese,'物理'));
  if (!englishFaces.has(fallback) && main.querySelector('.latin')) {
    englishFaces.set(fallback,document.fonts.load('100px '+fallback,'Physics').catch(()=>null));
  }
  if (chineseFaces.has(chinese) || englishFaces.has(fallback)) await Promise.all([chineseFaces.get(chinese),englishFaces.get(fallback)]);
  await document.fonts.ready;
  if (ticket!==generation) return items.map(v=>v.id);
  const compress=[];
  for (const group of groups) {
    const {w,h}=group;
    const options=group.choices.map(run=>fit(run,w,h)).filter(Boolean);
    group.best=options.sort((a,b)=>b.score-a.score)[0];
    if (group.best?.tight && !/\\d?frac(?![A-Za-z])/.test(group.best.run.value) &&
        group.best.run.el.querySelector('.ink-rel-gap, .ink-bin-gap')) compress.push(group);
  }
  for (const g of compress) g.best.run.el.classList.add('compact');
  for (const g of compress) g.best=fit(g.best.run,g.w,g.h);
  for (const g of groups) {
    if (!g.best) {g.box.remove();failed.push(g.id);continue}
    if (g.key) cells.set(g.id,{key:g.key,box:g.box});
    const {run,b,k}=g.best;
    for (const opt of g.choices) if (opt!==run) opt.el.remove();
    if (g.best.placements) {
      for (const {cell,x,y} of g.best.placements) {
        cell.style.transform='translate('+x+'px,'+y+'px) scale('+k+')';
      }
      continue;
    }
    if (g.best.kx) {
      const {dx,dy,kx}=g.best;
      run.el.style.transform='translate('+dx+'px,'+dy+'px) scale('+kx+','+k+')';
      continue;
    }
    const dx=run.fraction ? g.best.dx : run.role === 'naturalWord' ? Math.min(1.6,g.w*.02)-b.left*k :
      run.role === 'numbers' ? g.w - Math.min(.64,g.w*.03) - b.right*k :
      run.role === 'element' ? Math.min(1,g.w*.05)-b.left*k :
      run.slot ? g.w/2-(b.left+b.right)*k/2 : Math.min(run.math ? .64:1.6,g.w*.047)-b.left*k;
    const letter=run.role && run.slot==='base' && /^[aceimnorsuvwxz]$/.test(run.value);
    const dy=run.fraction ? g.best.dy : Number.isFinite(g.best.baseline) ? g.best.baseline-b.baseline*k :
      letter ? g.h*.89-b.bottom*k : g.h/2 - (b.bottom+b.top)*k/2;
    run.el.style.transform='translate('+dx+'px,'+dy+'px) scale('+k+')';
    if (locations.has(g.id)) g.offset={dx,dy};
  }
  void main.offsetHeight;
  await document.fonts.ready;
  if (ticket===generation) {
    for (const g of groups) if(g.offset && g.best) {
      const {run,b,k}=g.best;
      const geometry=g.best.geometry || localProjection(g,run,b,k,g.offset.dx,g.offset.dy);
      if (cells.has(g.id)) cells.get(g.id).geometry=geometry;
      remember(g.id,geometry,run.fraction);
    }
    previousCells=cells;paintedGeneration=ticket;
  }
  return project ? {failed,projections}:failed;
}
