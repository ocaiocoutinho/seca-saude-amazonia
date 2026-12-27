'use strict';
/* Leitura, marcação, edição, exportação e gravação das páginas.
   O texto original fica no HTML gerado por site/build.py. Uma versão alterada é um arquivo
   docs/edicoes/<página>.json, gravado no repositório por quem possui um token. */
(function(){
const REPO='ocaiocoutinho/seca-saude-amazonia',RAMO='main';
const $=s=>document.querySelector(s),B=document.body,slug=B.dataset.slug,base=B.dataset.base,art=$('#texto');
const editavel=B.dataset.edita==='1',KD='rascunho:'+slug,TK='token-seca';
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
if(editavel)art.innerHTML=seguro(art.innerHTML);
prepara();
const original=limpo();let publicado=original,sha=null,hist=[original],pos=0,mudou=false,edita=false;

/* ---------- barra ---------- */
const barra=$('#barra');
barra.innerHTML=editavel?`<button class="b" id="b-ed" aria-pressed="false">Editar</button>
<button class="b ed" data-c="bold" aria-label="Negrito"><b>N</b></button><button class="b ed" data-c="italic" aria-label="Itálico"><i>I</i></button><button class="b ed" data-c="h3">Título</button><button class="b ed" data-c="insertUnorderedList">Lista</button><button class="b ed" data-c="link">Link</button><button class="b ed" data-c="tex">Fórmula</button>
<button class="b" id="b-des" disabled aria-label="Desfazer" title="Desfazer">↶</button><button class="b" id="b-ref" disabled aria-label="Refazer" title="Refazer">↷</button><span class="esp"></span><button class="b" id="b-exp">Exportar</button><button class="b" id="b-sal">Salvar</button>`:'';
if(!editavel)barra.hidden=true,barra.style.display='none';
function estado(){if(!editavel)return;$('#b-des').disabled=pos===0;$('#b-ref').disabled=pos>=hist.length-1;const a=limpo();mudou=a!==publicado;$('#b-sal').classList.toggle('pri',mudou);if(mudou)guarda.por(KD,JSON.stringify({base,html:a,titulo:document.title}));else guarda.tirar(KD)}
let rel;function registra(){clearTimeout(rel);const a=limpo();if(a!==hist[pos]){hist=hist.slice(0,pos+1);hist.push(a);if(hist.length>80)hist.shift();pos=hist.length-1}estado()}
function vai(d){registra();const n=pos+d;if(n<0||n>=hist.length)return;pos=n;poe(hist[pos]);estado()}
art.addEventListener('input',()=>{clearTimeout(rel);rel=setTimeout(registra,450)});
art.addEventListener('paste',e=>{e.preventDefault();document.execCommand('insertText',false,(e.clipboardData||window.clipboardData).getData('text/plain'))});
addEventListener('beforeunload',()=>{if(edita)registra()});

/* ---------- avisos e diálogos ---------- */
const av=$('#aviso');let avt;
function aviso(t,bots=[],some=0){clearTimeout(avt);av.innerHTML='';av.append(document.createTextNode(t));if(bots.length)av.append(document.createElement('br'));bots.forEach(([r,f])=>{const b=document.createElement('button');b.className='b';b.textContent=r;b.onclick=f;av.append(b)});av.hidden=false;av.setAttribute('role','status');if(some)avt=setTimeout(()=>av.hidden=true,some)}
const dlg=$('#dlg');
function dialogo(h,pronto){dlg.innerHTML=h;dlg.querySelectorAll('[data-fecha]').forEach(b=>b.onclick=()=>dlg.close());pronto&&pronto(dlg);dlg.showModal()}
dlg.addEventListener('click',e=>{if(e.target===dlg)dlg.close()});

/* ---------- marcações ---------- */
const fl=$('#flutua');let faixa=null;
fl.innerHTML=CORES.map(([k,n])=>`<button class="c ${k}" data-cor="${k}" aria-label="Marcar em ${n.toLowerCase()}" title="${n}"></button>`).join('')+'<button data-cor="nota">Nota</button><button data-cor="tira">Remover</button>';
function selecao(){if(!editavel)return;const s=getSelection();if(!s.rangeCount||s.isCollapsed||!art.contains(s.getRangeAt(0).commonAncestorContainer)||!s.toString().trim()){fl.hidden=true;return}faixa=s.getRangeAt(0).cloneRange();const r=s.getRangeAt(0).getBoundingClientRect();fl.hidden=false;const w=fl.offsetWidth,toque=matchMedia('(pointer:coarse)').matches;fl.style.left=Math.max(8,Math.min(innerWidth-w-8,r.left+r.width/2-w/2))+scrollX+'px';fl.style.top=(toque||r.top<180?r.bottom+12:r.top-54)+scrollY+'px'}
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

/* ---------- edição ---------- */
if(editavel){
$('#b-ed').onclick=()=>{edita=!edita;if(!edita)registra();B.classList.toggle('editando',edita);art.contentEditable=edita?'true':'false';art.setAttribute('role',edita?'textbox':'article');edita?art.setAttribute('aria-multiline','true'):art.removeAttribute('aria-multiline');art.querySelectorAll('.m,.chart,.wid').forEach(e=>e.contentEditable='false');$('#b-ed').setAttribute('aria-pressed',edita);$('#b-ed').textContent=edita?'Concluir':'Editar';if(edita){art.querySelectorAll('details').forEach(d=>d.open=true);aviso('O texto pode ser alterado diretamente. As fórmulas abrem com um clique. As alterações ficam nesta aba até que ela seja fechada e podem ser exportadas a qualquer momento.',[],9000)}};
barra.addEventListener('mousedown',e=>{if(e.target.closest('.ed'))e.preventDefault()});
barra.addEventListener('click',e=>{const c=e.target.closest('[data-c]')?.dataset.c;if(!c)return;
 if(c==='h3'){const n=getSelection().anchorNode,h=(n?.nodeType===3?n.parentElement:n)?.closest?.('h3');document.execCommand('formatBlock',false,h?'p':'h3')}
 else if(c==='link'){const s=getSelection();if(s.isCollapsed)return aviso('Selecione o trecho que receberá o link.',[],4000);const r=s.getRangeAt(0).cloneRange();dialogo('<h2>Link</h2><label for="l-u">Endereço</label><input id="l-u" type="url" placeholder="https://"><div class="acoes"><button class="b" data-fecha>Cancelar</button><button class="b pri" id="l-ok">Aplicar</button></div>',d=>{d.querySelector('#l-ok').onclick=()=>{const u=d.querySelector('#l-u').value.trim();d.close();if(!/^(https?:\/\/|[\w-]+\.html)/.test(u))return aviso('O endereço precisa começar por https://.',[],5000);const x=getSelection();x.removeAllRanges();x.addRange(r);document.execCommand('createLink',false,u);registra()}})}
 else if(c==='tex'){const s=getSelection(),r=s.rangeCount&&art.contains(s.anchorNode)?s.getRangeAt(0).cloneRange():null;if(!r)return aviso('Posicione o cursor no ponto do texto em que a fórmula deve entrar.',[],5000);const m=document.createElement('span');m.className='m';m.dataset.tex='';editaTex(m,()=>{r.collapse(false);r.insertNode(m)})}
 else document.execCommand(c,false);registra()});
$('#b-des').onclick=()=>vai(-1);$('#b-ref').onclick=()=>vai(1);
addEventListener('keydown',e=>{if(!(e.ctrlKey||e.metaKey)||dlg.open||e.target.matches?.('input,textarea'))return;const k=e.key.toLowerCase();if(k==='z'){e.preventDefault();vai(e.shiftKey?1:-1)}else if(k==='y'){e.preventDefault();vai(1)}else if(k==='s'){e.preventDefault();salvar()}});
art.addEventListener('click',e=>{if(!edita)return;const m=e.target.closest('.m');if(m){e.preventDefault();editaTex(m)}else if(e.target.closest('a'))e.preventDefault()});
}
function editaTex(m,novo){dialogo(`<h2>Fórmula</h2><label for="t-t">Código em LaTeX</label><textarea id="t-t" rows="4" spellcheck="false">${esc(m.dataset.tex)}</textarea><div class="pre" id="t-p" aria-live="polite"></div><div class="acoes">${novo?'':'<button class="b" id="t-x">Excluir</button>'}<button class="b" data-fecha>Cancelar</button><button class="b pri" id="t-ok">Aplicar</button></div>`,d=>{const t=d.querySelector('#t-t'),p=d.querySelector('#t-p'),ok=d.querySelector('#t-ok');const v=()=>{try{katex.render(t.value,p,{displayMode:!!m.dataset.d,throwOnError:true,strict:false});ok.disabled=!t.value.trim()}catch(x){p.innerHTML='<span class="erro">'+esc(x.message.replace('KaTeX parse error: ',''))+'</span>';ok.disabled=true}};t.oninput=v;v();ok.onclick=()=>{m.dataset.tex=t.value.trim();if(novo)novo();formula(m);d.close();registra()};const x=d.querySelector('#t-x');if(x)x.onclick=()=>{(m.closest('.eq')||m).remove();d.close();registra()}})}

/* ---------- exportação ---------- */
function baixa(nome,txt,tipo){const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([txt],{type:tipo+';charset=utf-8'}));a.download=nome;document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(a.href),2000)}
const titulo=()=>{const h=$('h1').cloneNode(true);h.querySelectorAll('.m').forEach(m=>m.textContent=m.dataset.tex);return h.textContent.trim()};
async function exportaHTML(){const c=art.cloneNode(true);
 c.querySelectorAll('.m').forEach(m=>{m.innerHTML=katex.renderToString(m.dataset.tex,{displayMode:!!m.dataset.d,output:'mathml',throwOnError:false,strict:false})});
 c.querySelectorAll('.wid').forEach(e=>e.remove());
 for(const i of c.querySelectorAll('img')){try{const b=await(await fetch(i.getAttribute('src'))).blob();i.src=await new Promise(r=>{const f=new FileReader;f.onload=()=>r(f.result);f.readAsDataURL(b)});i.removeAttribute('loading')}catch(e){i.src=new URL(i.getAttribute('src'),location.href)}}
 c.querySelectorAll('a.zoom').forEach(a=>a.replaceWith(...a.childNodes));c.querySelectorAll('a[href]').forEach(a=>{const h=a.getAttribute('href');if(!h.startsWith('#'))a.href=new URL(h,location.href).href});
 const css=(await(await fetch(document.querySelector('link[href*="style.css"]').href)).text()).replace(/@font-face\{[^}]*\}/,'');
 baixa(slug+'.html',`<!doctype html><html lang="pt-BR" data-tema="${document.documentElement.dataset.tema}"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(titulo())}</title><style>${css}math{font-size:1.08em}</style><body><main><h1>${esc(titulo())}</h1><article id="texto">${c.innerHTML}</article></main></body></html>`,'text/html')}
function md(n,q=''){if(n.nodeType===3)return n.data.replace(/\s+/g,' ');if(n.nodeType!==1)return'';const f=()=>[...n.childNodes].map(x=>md(x,q)).join(''),t=n.tagName;
 if(n.matches('.m'))return n.dataset.d?`\n\n$$${n.dataset.tex}$$\n\n`:`$${n.dataset.tex}$`;if(n.matches('.chart,.wid,.eqn'))return'';
 switch(t){case'H2':case'H3':case'H4':return`\n\n${'#'.repeat(+t[1])} ${f().trim()}\n\n`;case'P':return`\n\n${f().trim()}\n\n`;case'STRONG':case'B':return`**${f().trim()}**`;case'EM':case'I':return`*${f().trim()}*`;case'CODE':return n.parentElement.tagName==='PRE'?n.textContent:'`'+n.textContent+'`';case'PRE':return`\n\n\`\`\`\n${n.textContent}\n\`\`\`\n\n`;case'BR':return' ';
 case'MARK':return`==${f()}==`+(n.dataset.nota?` [nota: ${n.dataset.nota}]`:'');case'A':{const h=n.getAttribute('href')||'';if(n.matches('.zoom'))return f();return h.startsWith('#')?f():`[${f().trim()}](${new URL(h,location.href)})`}
 case'IMG':return`\n\n![${n.alt}](${new URL(n.getAttribute('src'),location.href)})\n\n`;case'LI':return`\n${n.parentElement.tagName==='OL'?[...n.parentElement.children].indexOf(n)+1+'.':'-'} ${f().trim().replace(/\n+/g,' ')}`;case'UL':case'OL':return`\n${f()}\n\n`;case'BLOCKQUOTE':return'\n\n'+f().trim().split(/\n+/).map(l=>'> '+l).join('\n>\n')+'\n\n';
 case'TABLE':{const L=[...n.rows].map(r=>[...r.cells].flatMap(c=>[md(c).trim().replace(/\|/g,'\\|').replace(/\n+/g,' '),...Array(c.colSpan-1).fill('')])),w=Math.max(...L.map(l=>l.length));L.forEach(l=>{while(l.length<w)l.push('')});return`\n\n| ${L[0].join(' | ')} |\n|${' --- |'.repeat(w)}\n${L.slice(1).map(l=>'| '+l.join(' | ')+' |').join('\n')}\n\n`}
 case'TD':case'TH':return f();case'SUMMARY':return`\n\n**${f().trim()}**\n\n`;case'FIGCAPTION':return'\n\n'+[...n.children].map(x=>md(x).trim()).join('\n\n')+'\n\n';default:return f()}}
const rasc=()=>{const o=[];try{for(let i=0;i<sessionStorage.length;i++){const k=sessionStorage.key(i);if(k.startsWith('rascunho:'))o.push([k.slice(9),JSON.parse(sessionStorage.getItem(k))])}}catch(e){}return o};
function exportar(){registra();const r=rasc();dialogo(`<h2>Exportar</h2><p>O arquivo traz a página como está na tela, com as marcações e as alterações.</p><div class="lst"><button class="b" data-x="pdf">PDF, pela impressão do navegador</button><button class="b" data-x="html">Página em HTML, com figuras e fórmulas</button><button class="b" data-x="md">Texto em Markdown, com fórmulas em LaTeX</button>${r.length?`<button class="b" data-x="tudo">Alterações de todas as páginas abertas nesta aba (${r.length})</button>`:''}</div><div class="acoes"><button class="b" id="x-imp">Importar alterações</button><button class="b" data-fecha>Fechar</button></div><input type="file" id="x-f" accept=".json" hidden>`,d=>{
 d.querySelector('.lst').onclick=async e=>{const x=e.target.closest('[data-x]')?.dataset.x;if(!x)return;d.close();if(x==='pdf'){dica.hidden=true;setTimeout(()=>print(),80)}else if(x==='html')await exportaHTML();else if(x==='md')baixa(slug+'.md','# '+titulo()+'\n\n'+md(art).replace(/[ \t]+\n/g,'\n').replace(/\n{3,}/g,'\n\n').trim()+'\n','text/markdown');else baixa('alteracoes.json',JSON.stringify({site:REPO,paginas:Object.fromEntries(r)},null,1),'application/json')};
 const f=d.querySelector('#x-f');d.querySelector('#x-imp').onclick=()=>f.click();f.onchange=async()=>{try{const j=JSON.parse(await f.files[0].text());if(j.site!==REPO)throw 0;const ps=Object.entries(j.paginas).filter(([k,v])=>/^[\w-]+$/.test(k)&&typeof v.html==='string');ps.forEach(([k,v])=>guarda.por('rascunho:'+k,JSON.stringify(v)));d.close();const a=j.paginas[slug];if(a){poe(a.html);registra()}aviso(`Foram importadas alterações de ${ps.length} ${ps.length===1?'página':'páginas'}.`,[],7000)}catch(e){d.close();aviso('O arquivo não corresponde a uma exportação deste site.',[],7000)}}})}

/* ---------- gravação no repositório ---------- */
const token=()=>guarda.ler(TK)||guarda.ler(TK,localStorage);
const b64=s=>{const u=new TextEncoder().encode(s);let r='';for(let i=0;i<u.length;i+=8192)r+=String.fromCharCode(...u.subarray(i,i+8192));return btoa(r)};
const de64=s=>new TextDecoder().decode(Uint8Array.from(atob(s.replace(/\s/g,'')),c=>c.charCodeAt(0)));
async function api(c,o={}){const r=await fetch('https://api.github.com/repos/'+REPO+c,{...o,cache:'no-store',headers:{Accept:'application/vnd.github+json',Authorization:'Bearer '+(o.tk||token()),'X-GitHub-Api-Version':'2022-11-28'}});if(r.status===404&&!o.exige)return null;if(!r.ok){const e=new Error('GitHub '+r.status);e.st=r.status;throw e}return r.json()}
const ARQ='/contents/docs/edicoes/'+slug+'.json';
function pedeToken(depois,erro=''){dialogo(`<h2>Salvar no site</h2><p>A gravação altera a página para todos os visitantes e é restrita a quem administra o repositório. Sem o token, as alterações continuam disponíveis em Exportar.</p><label for="k-t">Token de acesso do GitHub</label><input id="k-t" type="password" autocomplete="off" spellcheck="false"><label class="lin"><input type="checkbox" id="k-l"> <span>Manter neste navegador. Sem essa opção, o token é esquecido ao fechar a aba.</span></label><p class="erro" id="k-e" role="alert">${esc(erro)}</p><p><a href="https://github.com/settings/personal-access-tokens/new" target="_blank" rel="noopener">Criar um token</a> do tipo fine-grained, apenas para o repositório ${REPO}, com a permissão Contents em Read and write.</p><div class="acoes"><button class="b" data-fecha>Cancelar</button><button class="b pri" id="k-ok">Continuar</button></div>`,d=>{const go=async()=>{const t=d.querySelector('#k-t').value.trim(),e=d.querySelector('#k-e');if(!t)return;e.textContent='Verificando o token.';try{const r=await api('',{tk:t,exige:1});if(!r.permissions?.push)throw{st:403};guarda.por(TK,t);if(d.querySelector('#k-l').checked)guarda.por(TK,t,localStorage);d.close();depois()}catch(x){e.textContent=x.st?'O token não tem permissão de escrita neste repositório.':'Não foi possível falar com o GitHub.'}};d.querySelector('#k-ok').onclick=go;d.querySelector('#k-t').onkeydown=e=>{if(e.key==='Enter')go()}})}
async function salvar(){if(!editavel)return;registra();if(!token())return pedeToken(salvar);
 if(!mudou){return aviso('A versão publicada já é igual à que está na tela.',[['Voltar ao texto original',restaura],['Esquecer o token',esquece]],0)}
 const bt=$('#b-sal');bt.disabled=true;bt.textContent='Salvando';
 try{const h=limpo(),at=await api(ARQ+'?ref='+RAMO);if(at&&sha&&at.sha!==sha){aviso('A página foi alterada em outro navegador depois de aberta aqui. Salvar agora substituiria aquela versão.',[['Substituir',()=>{sha=at.sha;av.hidden=true;salvar()}],['Exportar primeiro',exportar]]);return}
  const corpo=h===original?{message:'Restaura '+slug,sha:at?.sha,branch:RAMO}:{message:'Edita '+slug,content:b64(JSON.stringify({base,html:h,quando:new Date().toISOString()})),branch:RAMO,...(at?{sha:at.sha}:{})};
  if(h===original){if(at)await api(ARQ,{method:'DELETE',body:JSON.stringify(corpo),exige:1});sha=null}else{const r=await api(ARQ,{method:'PUT',body:JSON.stringify(corpo),exige:1});sha=r.content.sha}
  publicado=h;estado();aviso('Página salva. A atualização leva cerca de um minuto para aparecer aos demais visitantes.',[],9000)}
 catch(e){if(e.st===401||e.st===403){esquece(1);pedeToken(salvar,'O token expirou ou não tem permissão de escrita.')}else aviso(e.st===409?'O repositório recebeu outra alteração no mesmo instante. Tente salvar de novo.':'Não foi possível salvar. As alterações continuam nesta aba e podem ser exportadas.',[['Tentar de novo',salvar],['Exportar',exportar]])}
 finally{bt.disabled=false;bt.textContent='Salvar'}}
function esquece(q){guarda.tirar(TK);guarda.tirar(TK,localStorage);if(q!==1)aviso('O token foi removido deste navegador.',[],5000)}
function restaura(){poe(original);registra();aviso('O texto original está na tela. Para publicá-lo, use Salvar.',[],8000)}
if(editavel){$('#b-exp').onclick=exportar;$('#b-sal').onclick=salvar}

/* ---------- versão salva e rascunho ---------- */
async function carrega(){if(!editavel)return;let v=null;
 try{if(token()){const r=await api(ARQ+'?ref='+RAMO);if(r){sha=r.sha;v=JSON.parse(de64(r.content))}}else{const r=await fetch('edicoes/'+slug+'.json',{cache:'no-cache'});if(r.ok)v=await r.json()}}catch(e){}
 if(v&&typeof v.html==='string'){poe(v.html);publicado=limpo();hist=[publicado];pos=0;
  if(v.base!==base)aviso('Esta página foi editada antes da última atualização do texto-fonte. A versão editada está na tela.',[['Ver o texto-fonte',()=>{poe(original);registra();av.hidden=true}]])}
 const d=guarda.ler(KD);if(d){try{const j=JSON.parse(d);if(j.html!==publicado){poe(j.html);registra();aviso('As alterações feitas nesta aba foram retomadas.',[['Descartar',()=>{poe(publicado);registra();av.hidden=true}]])}}catch(e){}}
 estado();if(location.hash){const a=document.getElementById(decodeURIComponent(location.hash.slice(1)));if(a){const x=a.closest('details');if(x)x.open=true;a.scrollIntoView()}}}
carrega();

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
 const v=$('#visor'),modo=m=>{const p=m==='pdf';if(edita&&p)$('#b-ed').click();B.classList.toggle('pdf',p);v.hidden=!p;if(p&&!v.src)v.src='pdf/monografia.pdf';document.querySelectorAll('[data-modo]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.modo===m));dispatchEvent(new Event('scroll'))};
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
