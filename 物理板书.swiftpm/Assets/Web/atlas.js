'use strict';
(() => {
  const atlas = document.getElementById('atlas');
  const element = (tag, cls, value) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (value !== undefined) e.textContent = value;
    return e;
  };
  let generation = -1;
  const fit = () => {
    const slots = Array.from(atlas.querySelectorAll('.eq:not(.plain)'));
    slots.forEach(slot => { slot.style.fontSize = ''; });
    const sizes = slots.map(slot => [slot.clientWidth, slot.firstElementChild.getBoundingClientRect().width]);
    sizes.forEach(([available, width], i) => {
      if (width > available && available > 0) {
        // Keep small indices legible. Very long formulae can pan within their card.
        slots[i].style.fontSize = Math.max(14, Math.floor(20 * (available - 3) / width)) + 'px';
      }
    });
  };
  window.addEventListener('resize', () => requestAnimationFrame(fit));
  window.paintAtlas = (rows, replacing, token) => {
    if (token < generation) return;
    if (!window.katex) throw new Error('未能载入本机公式字体');
    generation = token;
    const tree = document.createDocumentFragment();
    const groups = new Map();
    const action = replacing ? '替换此处' : '复制 LaTeX';
    for (const r of rows) {
      if (!groups.has(r.unit)) {
        const section = element('section');
        const head = element('h2');
        const count = element('span','count');
        head.append(element('span','unit',r.unit),element('span','name',r.label),count);
        const cards = element('div','grid');
        section.append(head,cards);
        tree.append(section);
        groups.set(r.unit,{cards,count});
      }
      const {cards} = groups.get(r.unit);
      const card = element('button','card');
      card.type = 'button';
      const title = element('span','title',r.zh);
      const english = element('span','english',r.en);
      english.lang = 'en';
      const equation = element('span','eq');
      const typeset = element('span');
      try {
        katex.render(r.tex,typeset,{
          displayMode:true,output:'htmlAndMathml',trust:false,
          throwOnError:true,strict:'ignore',maxSize:8,maxExpand:300
        });
        equation.append(typeset);
      } catch {
        equation.classList.add('plain');
        equation.textContent = r.tex;
      }
      const footer = element('span','meta');
      footer.append(element('span','topic',r.topic),element('span','action',action));
      card.append(title,english,equation,footer);
      card.addEventListener('click', () => {
        if (generation === token) window.webkit.messageHandlers.equationTap.postMessage({token,id:r.id});
      });
      cards.append(card);
    }
    for (const {cards,count} of groups.values()) count.textContent = cards.childElementCount + ' 项';
    atlas.replaceChildren(tree);
    window.scrollTo(0,0);
    fit();
    document.fonts.ready.then(() => { if (generation === token) fit(); });
  };
})();
