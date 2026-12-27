'use strict';
/* Fórmulas, marcação de trechos, navegação e busca. O texto é gerado por site/build.py. */
(function(){
const $=s=>document.querySelector(s),B=document.body,slug=B.dataset.slug,base=B.dataset.base,art=$('#texto');
const marcavel=B.dataset.marca==='1',KM='marcas:'+slug;
const CORES=[['amarelo','Amarelo'],['azul','Azul'],['verde','Verde'],['rosa','Rosa']];
const guarda={ler:(k,s=sessionStorage)=>{try{return s.getItem(k)}catch(e){return null}},por:(k,v,s=sessionStorage)=>{try{s.setItem(k,v)}catch(e){}},tirar:(k,s=sessionStorage)=>{try{s.removeItem(k)}catch(e){}}};
const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));

/* ---------- fórmulas ---------- */
function formula(e){e.contentEditable='false';try{katex.render(e.dataset.tex||'',e,{displayMode:!!e.dataset.d,throwOnError:true,strict:false})}catch(x){e.textContent=e.dataset.tex;e.title='Fórmula com erro de sintaxe'}}
function prepara(){art.querySelectorAll('.m').forEach(formula);art.querySelectorAll('.chart,.wid').forEach(e=>e.contentEditable='false');desenha(art)}
/* texto limpo, sem o que é desenhado pelo navegador */
function limpo(){const c=art.cloneNode(true);c.querySelectorAll('.m,.chart,.wid').forEach(e=>{e.innerHTML='';e.removeAttribute('contenteditable');e.removeAttribute('title')});c.querySelectorAll('[style]').forEach(e=>e.removeAttribute('style'));c.querySelectorAll('details').forEach(d=>d.removeAttribute('open'));return c.innerHTML}
const seguro=h=>DOMPurify.sanitize(h,{ADD_ATTR:['target'],FORBID_TAGS:['style','form','input','button','textarea','iframe'],FORBID_ATTR:['style']});
function poe(h){art.innerHTML=seguro(h);prepara()}
document.querySelectorAll('h1 .m,.migalha .m').forEach(formula);
if(marcavel)art.innerHTML=seguro(art.innerHTML);
prepara();
/* as marcações ficam no navegador e valem enquanto o texto da página não mudar */
const original=limpo();
function registra(){const h=limpo();if(h===original)guarda.tirar(KM,localStorage);else guarda.por(KM,JSON.stringify({base,html:h}),localStorage)}
if(marcavel){try{const m=JSON.parse(guarda.ler(KM,localStorage)||'null');if(m){if(m.base===base)poe(m.html);else guarda.tirar(KM,localStorage)}}catch(e){}}

/* ---------- diálogos ---------- */
const dlg=$('#dlg');
function dialogo(h,pronto){dlg.innerHTML=h;dlg.querySelectorAll('[data-fecha]').forEach(b=>b.onclick=()=>dlg.close());pronto&&pronto(dlg);dlg.showModal()}
dlg.addEventListener('click',e=>{if(e.target===dlg)dlg.close()});

/* ---------- marcações ---------- */
const fl=$('#flutua');let faixa=null;
fl.innerHTML=CORES.map(([k,n])=>`<button class="c ${k}" data-cor="${k}" aria-label="Marcar em ${n.toLowerCase()}" title="${n}"></button>`).join('')+'<button data-cor="nota">Nota</button><button data-cor="tira">Remover</button>';
function selecao(){if(!marcavel)return;const s=getSelection();if(!s.rangeCount||s.isCollapsed||!art.contains(s.getRangeAt(0).commonAncestorContainer)||!s.toString().trim()){fl.hidden=true;return}faixa=s.getRangeAt(0).cloneRange();const r=s.getRangeAt(0).getBoundingClientRect();fl.hidden=false;const w=fl.offsetWidth,toque=matchMedia('(pointer:coarse)').matches;fl.style.left=Math.max(8,Math.min(innerWidth-w-8,r.left+r.width/2-w/2))+scrollX+'px';fl.style.top=(toque||r.top<180?r.bottom+12:r.top-54)+scrollY+'px'}
let st;document.addEventListener('selectionchange',()=>{clearTimeout(st);st=setTimeout(selecao,160)});
fl.addEventListener('mousedown',e=>e.preventDefault());
function nos(r){const w=document.createTreeWalker(art,NodeFilter.SHOW_TEXT,{acceptNode:n=>r.intersectsNode(n)&&n.data.trim()&&!n.parentElement.closest('.chart,.wid,.eqn')?1:2}),l=[],f=new Set;let n;while(n=w.nextNode()){const m=n.parentElement.closest('.m');if(m){f.add(m);continue}const a=n===r.startContainer?r.startOffset:0,b=n===r.endContainer?r.endOffset:n.length;if(b>a)l.push([n,a,b])}return[l,[...f]]}
function desmarca(m){const p=m.parentNode;while(m.firstChild)p.insertBefore(m.firstChild,m);m.remove();p.normalize()}
function marca(r,cor,nota){let[l,f]=nos(r);
 f.forEach(m=>{CORES.forEach(c=>m.classList.remove(c[0]));if(cor!=='tira')m.classList.add(cor)});
 l.forEach(([n,a,b])=>{let t=n;if(b<t.length)t.splitText(b);if(a>0)t=t.splitText(a);
  const v=t.parentElement.closest('mark');
  if(v){/* parte de uma marcação já existente: separa o trecho antes de trocar a cor */
   const antes=document.createRange(),dep=document.createRange();antes.setStart(v,0);antes.setEndBefore(t);dep.setStartAfter(t);dep.setEnd(v,v.childNodes.length);
   const A=antes.extractContents(),C=dep.cloneContents();dep.deleteContents();const k=()=>v.cloneNode(false);
   if(A.textContent){const x=k();x.append(A);v.before(x)}if(C.textContent){const x=k();x.append(C);v.after(x)}
   if(cor==='tira'){desmarca(v);return}v.className=cor;if(nota!==undefined)v.dataset.nota=nota;else delete v.dataset.nota;return}
  if(cor==='tira')return;const m=document.createElement('mark');m.className=cor;if(nota!==undefined)m.dataset.nota=nota;t.before(m);m.append(t)});
 getSelection().removeAllRanges();fl.hidden=true;registra()}
fl.addEventListener('click',e=>{const k=e.target.closest('button')?.dataset.cor;if(!k||!faixa)return;const r=faixa;if(k!=='nota')return marca(r,k);
 const v=r.startContainer.parentElement?.closest('mark[data-nota]');
 dialogo(`<h2>Nota</h2><textarea id="n-t" rows="4" aria-label="Texto da nota">${esc(v?.dataset.nota||'')}</textarea><div class="acoes"><button class="b" data-fecha>Cancelar</button><button class="b pri" id="n-ok">Anotar</button></div>`,d=>{d.querySelector('#n-ok').onclick=()=>{const t=d.querySelector('#n-t').value.trim();d.close();if(t)marca(r,'amarelo',t)}})});
/* dicas das notas e dos gráficos */
const dica=$('#dica');function mostra(e){const a=e.target.closest?.('[data-nota],[data-dica]');if(!a){dica.hidden=true;return}dica.textContent=a.dataset.nota||a.dataset.dica;dica.hidden=false;dica.style.left=Math.min(e.pageX+14,scrollX+innerWidth-dica.offsetWidth-10)+'px';dica.style.top=e.pageY+18+'px'}
art.addEventListener('mousemove',mostra);art.addEventListener('mouseleave',()=>dica.hidden=true);art.addEventListener('click',mostra);

/* ---------- endereço com âncora ---------- */
if(location.hash){const a=document.getElementById(decodeURIComponent(location.hash.slice(1)));if(a){const x=a.closest('details');if(x)x.open=true;a.scrollIntoView()}}

/* ---------- navegação, busca e tema ---------- */
$('#b-tema').onclick=()=>{const t=document.documentElement.dataset.tema==='escuro'?'claro':'escuro';document.documentElement.dataset.tema=t;guarda.por('tema',t,localStorage)};
const menu=v=>{B.classList.toggle('aberto',v);$('#b-menu').setAttribute('aria-expanded',v);if(v)$('#lateral').querySelector('.on')?.scrollIntoView({block:'center'})};
$('#b-menu').onclick=()=>menu(!B.classList.contains('aberto'));$('#veu').onclick=()=>menu(false);addEventListener('keydown',e=>{if(e.key==='Escape'){menu(false);ach.hidden=true;fl.hidden=true}});
{const l=$('#lateral'),o=l.querySelector('.on');if(o){const r=o.offsetTop-l.clientHeight/2;if(r>0)l.scrollTop=r}}
const bus=$('#busca'),ach=$('#achados');let ind;const nz=s=>s.normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase();
bus.addEventListener('input',async()=>{const q=nz(bus.value.trim());if(q.length<2){ach.hidden=true;return}ind=ind||fetch('assets/busca.json').then(r=>r.json()).then(l=>l.map(p=>({...p,n:nz(p.x),m:nz(p.t)})));const l=await ind,ps=q.split(/\s+/);const r=l.map(p=>{if(!ps.every(w=>p.m.includes(w)||p.n.includes(w)))return null;return{p,v:ps.filter(w=>p.m.includes(w)).length*20+(p.n.includes(q)?8:0)+Math.min(6,p.n.split(ps[0]).length)}}).filter(Boolean).sort((a,b)=>b.v-a.v).slice(0,14);
 ach.innerHTML=r.map(({p})=>{let i=p.n.indexOf(q);if(i<0)i=p.n.indexOf(ps[0]);const t=i<0?p.x.slice(0,110):(i>45?'…':'')+p.x.slice(Math.max(0,i-45),i+75)+'…';return`<a href="${p.s}"><b>${esc(p.t)}</b>${esc(p.g)}. ${esc(t)}</a>`}).join('')||'<p>Nenhuma página encontrada.</p>';ach.hidden=false});
bus.addEventListener('keydown',e=>{const l=[...ach.querySelectorAll('a')];let i=l.findIndex(a=>a.matches('.on'));if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();l[i]?.classList.remove('on');i=(i+(e.key==='ArrowDown'?1:-1)+l.length)%l.length;l[i]?.classList.add('on');l[i]?.scrollIntoView({block:'nearest'})}else if(e.key==='Enter'&&l.length)location.href=(l[i]||l[0]).href});
document.addEventListener('click',e=>{if(!e.target.closest('.busca'))ach.hidden=true});
/* ---------- monografia: site ou PDF e sumário que acompanha a leitura ---------- */
if(B.dataset.aba==='mono'){
 const v=$('#visor'),modo=m=>{const p=m==='pdf';B.classList.toggle('pdf',p);v.hidden=!p;if(p&&!v.src)v.src='pdf/monografia.pdf';document.querySelectorAll('[data-modo]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.modo===m));dispatchEvent(new Event('scroll'))};
 document.querySelectorAll('[data-modo]').forEach(b=>b.onclick=()=>{modo(b.dataset.modo);history.replaceState(null,'',b.dataset.modo==='pdf'?'#pdf':location.pathname)});
 const h=()=>{if(location.hash==='#pdf')modo('pdf');else if(location.hash)modo('site')};h();addEventListener('hashchange',h);
 const L=[...$('#lateral').querySelectorAll('a[href^="#"]')];L.forEach(l=>l.addEventListener('click',()=>{modo('site');menu(false)}));
 let q=0;const segue=()=>{q=0;if(B.classList.contains('pdf')){L.forEach(l=>l.classList.remove('on'));return}let at=L[0];for(const l of L){const e=document.getElementById(l.hash.slice(1));if(e&&e.getBoundingClientRect().top<190)at=l}if(!at.classList.contains('on')){L.forEach(l=>l.classList.toggle('on',l===at));const c=$('#lateral'),t=at.offsetTop;if(t<c.scrollTop+60||t>c.scrollTop+c.clientHeight-80)c.scrollTop=t-c.clientHeight/2}};
 addEventListener('scroll',()=>{if(!q)q=requestAnimationFrame(segue)},{passive:true});segue()}
if(B.dataset.aba==='ini'){const r=()=>B.classList.toggle('rolou',scrollY>40);addEventListener('scroll',r,{passive:true});r()}
/* ---------- dados e códigos ---------- */
document.querySelectorAll('[data-aba].b').forEach(b=>b.onclick=()=>{document.querySelectorAll('[data-aba].b').forEach(x=>x.setAttribute('aria-pressed',x===b));document.querySelectorAll('[data-painel]').forEach(p=>p.hidden=p.dataset.painel!==b.dataset.aba)});
const fv=$('#f-var');if(fv){const T=[...document.querySelectorAll('#t-var tbody tr')].map(t=>[t,nz(t.textContent)]);fv.oninput=()=>{const q=nz(fv.value.trim()).split(/\s+/);T.forEach(([t,x])=>t.hidden=!q.every(w=>x.includes(w)))}}
document.querySelectorAll('[data-codigo]').forEach(b=>b.onclick=async()=>{const u=b.dataset.codigo;try{const r=await fetch(u);if(!r.ok)throw 0;let t=await r.text();if(u.endsWith('.ipynb'))t=JSON.parse(t).cells.map(c=>{const s=[].concat(c.source).join('');return c.cell_type==='code'?s:s.split('\n').map(l=>'# '+l).join('\n')}).filter(s=>s.trim()).join('\n\n');
 dlg.classList.add('cod');dialogo(`<h2>${esc(u.split('/').pop())}</h2><pre tabindex="0"><code>${esc(t)}</code></pre><div class="acoes"><button class="b" id="c-cp">Copiar</button><a class="b" href="${u}" download>Baixar</a><button class="b pri" data-fecha>Fechar</button></div>`,d=>{const c=d.querySelector('#c-cp');c.onclick=async()=>{try{await navigator.clipboard.writeText(t);c.textContent='Copiado'}catch(e){c.textContent='Não foi possível copiar'}}})}catch(e){location.href=u}});
dlg.addEventListener('close',()=>dlg.classList.remove('cod'));
let lg=innerWidth;addEventListener('resize',()=>{if((lg<700)!==(innerWidth<700)){lg=innerWidth;desenha(art)}});
})();
