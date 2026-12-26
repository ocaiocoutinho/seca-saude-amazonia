'use strict';
(function(){
const nf=(x,d=3)=>x.toLocaleString('pt-BR',{minimumFractionDigits:d,maximumFractionDigits:d}).replace('−','-');
const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
/* valores das Tabelas 7, 11 e 16 da monografia */
const D={
escada:{un:'Diferença em relação à faixa neutra, em internações por 100 mil habitantes',min:-3,max:6,l:[['≤ -2 (extrema)',2.651,1.264],['(-2; -1,5] (severa)',1.948,.784],['(-1,5; -1] (moderada)',.906,.589],['(-1; -0,5] (leve)',.067,.384],['(-0,5; 0,5) (referência)',0,null],['[0,5; 1)',-.875,.376],['[1; 1,5)',-1.040,.547],['≥ 1,5 (muito úmida)',-.538,.885]]},
tercis:{un:'Efeito da cauda seca, em internações por 100 mil habitantes',min:-2,max:8,l:[['#','Parcela com renda per capita de até 1/2 SM'],['1º tercil (menor parcela)',.654,.386],['2º tercil',.320,.786],['3º tercil (maior parcela)',4.453,1.242],['#','Cobertura de planos privados'],['1º tercil (menor cobertura)',3.757,.966],['2º tercil',.991,.818],['3º tercil (maior cobertura)',.104,.595]]},
robustez:{un:'Efeito da cauda seca, em internações por 100 mil habitantes',min:-2,max:4.5,ref:1.528,l:[['Linha de base',1.528,.512],['#','Medida de exposição'],['SPEI-12',1.085,.768],['SPEI-24',.340,.856],['SPEI-6 ponderado pela área',1.439,.514],['#','Efeitos fixos'],['Município e mês',2.411,.524],['Município × mês do calendário',1.479,.532],['Mesorregião × mês',1.237,.500],['Bacia de nível 2 × mês',1.713,.487],['Bacia de nível 3 × mês',.881,.677],['Tendência por município',.786,.365],['#','Amostra'],['Sem capitais',1.548,.517],['Sem 2020-2021',2.045,.590],['Sem 2015-2021',2.518,.811],['Sem o Maranhão',.955,.436],['Sem 2015-2016 e 2023-2024',1.187,.701],['Apenas 2009-2016',1.833,.821],['Apenas 2017-2025',.620,.464],['#','Estimador e inferência'],['Ponderado pela população',1.155,.576],['Erros agrupados por bacia',1.528,.478]]}};
function coef(el,d){
 const m=el.clientWidth<560,W=m?420:820,x0=m?170:250,x1=W-(m?14:92),rh=26,H=d.l.length*rh+62,X=v=>x0+(v-d.min)/(d.max-d.min)*(x1-x0);
 let s=`<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(d.un)}. ${esc(d.l.filter(r=>r[0]!=='#'&&r[2]).map(r=>r[0]+' '+nf(r[1])).join('; '))}">`;
 s+=`<line x1="${X(0)}" x2="${X(0)}" y1="6" y2="${H-50}" stroke="var(--suave)"/>`;
 if(d.ref)s+=`<line x1="${X(d.ref)}" x2="${X(d.ref)}" y1="6" y2="${H-50}" stroke="var(--p2)" stroke-dasharray="4 4"/>`;
 d.l.forEach((r,i)=>{const y=18+i*rh;
  if(r[0]==='#'){s+=`<text class="bt" x="0" y="${y+5}">${esc(r[1])}</text>`;return}
  s+=`<text class="sv" x="${x0-10}" y="${y+4}" text-anchor="end">${esc(r[0])}</text>`;
  if(r[2]===null){s+=`<circle cx="${X(0)}" cy="${y}" r="4.500" fill="var(--papel)" stroke="var(--p1)" stroke-width="2"/>`;return}
  const a=r[1]-1.96*r[2],b=r[1]+1.96*r[2],sig=a>0||b<0;
  s+=`<g data-dica="${esc(r[0])}\nCoeficiente ${nf(r[1])}\nErro-padrão ${nf(r[2])}\nIC de 95% de ${nf(a,2)} a ${nf(b,2)}"><rect x="0" y="${y-rh/2}" width="${W}" height="${rh}" fill="transparent"/><line x1="${X(Math.max(a,d.min))}" x2="${X(Math.min(b,d.max))}" y1="${y}" y2="${y}" stroke="var(--ic)" stroke-width="3" stroke-linecap="round"/><circle cx="${X(r[1])}" cy="${y}" r="5" fill="${sig?'var(--p1)':'var(--papel)'}" stroke="var(--p1)" stroke-width="2"/>${m?'':`<text x="${W}" y="${y+4}" text-anchor="end">${nf(r[1])}</text>`}</g>`});
 for(let v=Math.ceil(d.min);v<=d.max;v+=(d.max-d.min>7?2:1))s+=`<text class="sv" x="${X(v)}" y="${H-32}" text-anchor="middle">${String(v)}</text>`;
 s+=`</svg><p class="sv" style="font-size:13.5px;line-height:1.45;margin:0;color:var(--suave)">${esc(d.un)}. Os traços são os intervalos de confiança de 95% e os pontos cheios, os coeficientes cujo intervalo não inclui o zero.${d.ref?' A linha tracejada é a estimativa principal.':''}</p>`;
 el.innerHTML=s}
/* sorteios reproduzíveis */
const rng=s=>()=>{s|=0;s=s+0x6D2B79F5|0;let t=Math.imul(s^s>>>15,1|s);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296};
const ctl=(id,t,a,b,p,v)=>`<label>${t} <b data-v="${id}"></b><input type="range" data-i="${id}" min="${a}" max="${b}" step="${p}" value="${v}" aria-label="${t}"></label>`;
function liga(el,f){const go=()=>{const o={};el.querySelectorAll('[data-i]').forEach(i=>o[i.dataset.i]=+i.value);f(o,(k,v)=>el.querySelector(`[data-v="${k}"]`).textContent=v)};el.addEventListener('input',go);go()}
const W={
plim(el){
 const N=[10,30,100,300,1000,3000];
 el.innerHTML=`<h4>A concentração da estimativa quando a amostra cresce</h4><p>Cada ponto é a média de uma amostra fictícia de contagens de Poisson com média verdadeira de 1,5. São sorteadas 300 amostras de cada tamanho. O número indica a parcela que ficou a mais do que d do parâmetro, a probabilidade que o plim exige que tenda a zero.</p><div class="ctl">${ctl('n','Tamanho da amostra',0,5,1,1)}${ctl('d','Distância d',.05,.5,.05,.15)}</div><div class="sai"></div>`;
 const g=(l,r)=>{let L=Math.exp(-l),k=0,p=1;do{k++;p*=r()}while(p>L);return k-1};const cache={};
 liga(el,(o,t)=>{const n=N[o.n];t('n',n.toLocaleString('pt-BR'));t('d',nf(o.d,2));
  if(!cache[n]){const r=rng(n*7+3);cache[n]=Array.from({length:300},()=>{let s=0;for(let i=0;i<n;i++)s+=g(1.5,r);return s/n})}
  const L=el.clientWidth<560?420:820,a=cache[n],X=v=>24+(v-.5)/2*(L-48),f=a.filter(v=>Math.abs(v-1.5)>o.d).length/300,b={};let s='';
  a.forEach(v=>{const k=Math.round(X(v)/7);b[k]=(b[k]||0)+1;const y=150-b[k]*Math.min(7,130/60);if(X(v)>8&&X(v)<L-8)s+=`<circle cx="${k*7}" cy="${y}" r="2.800" fill="${Math.abs(v-1.5)>o.d?'var(--p2)':'var(--p1)'}"/>`});
  el.querySelector('.sai').innerHTML=`<svg viewBox="0 0 ${L} 182" role="img" aria-label="Distribuição das médias amostrais"><rect x="${X(1.5-o.d)}" y="8" width="${X(1.5+o.d)-X(1.5-o.d)}" height="144" fill="var(--tom)"/><line x1="24" x2="${L-24}" y1="152" y2="152" stroke="var(--linha)"/>${s}${[.5,1,1.5,2,2.5].map(v=>`<text class="sv" x="${X(v)}" y="172" text-anchor="middle">${nf(v,1)}</text>`).join('')}</svg><p><strong>${nf(f*100,1)}%</strong> das amostras ficaram a mais de ${nf(o.d,2)} do valor verdadeiro.</p>`})},
wald(el){
 el.innerHTML=`<h4>O teste de Wald com dois coeficientes</h4><p>Os valores iniciais são os coeficientes e os erros-padrão das faixas extrema e severa. A correlação entre as duas estimativas pode ser alterada para observar como ela modifica os dois testes.</p><div class="ctl">${ctl('a','Coeficiente 1',-4,4,.001,2.651)}${ctl('sa','Erro-padrão 1',.1,2,.001,1.264)}${ctl('b','Coeficiente 2',-4,4,.001,1.948)}${ctl('sb','Erro-padrão 2',.1,2,.001,.784)}${ctl('r','Correlação',-.9,.9,.002,.714)}</div><div class="sai"></div>`;
 const erfc=x=>{const z=Math.abs(x),t=1/(1+z/2),r=t*Math.exp(-z*z-1.26551223+t*(1.00002368+t*(.37409196+t*(.09678418+t*(-.18628806+t*(.27886807+t*(-1.13520398+t*(1.48851587+t*(-.82215223+t*.17087277)))))))));return x>=0?r:2-r};
 const p1=w=>erfc(Math.sqrt(w/2)),p2=w=>Math.exp(-w/2),P=p=>p<.001?'menor que 0,001':nf(p);
 liga(el,(o,t)=>{['a','sa','b','sb'].forEach(k=>t(k,nf(o[k])));t('r',nf(o.r));const va=o.sa**2,vb=o.sb**2,c=o.r*o.sa*o.sb,vd=va+vb-2*c,w=(o.a-o.b)**2/vd,det=va*vb-c*c,j=(o.a**2*vb-2*o.a*o.b*c+o.b**2*va)/det;
  el.querySelector('.sai').innerHTML=`<div class="tab"><table><thead><tr><th class="l">Hipótese nula</th><th>W</th><th>Valor crítico a 5%</th><th>p</th><th class="l">Decisão</th></tr></thead><tbody><tr><td class="l">Os dois coeficientes são iguais</td><td>${nf(w,2)}</td><td>3,84</td><td>${P(p1(w))}</td><td class="l">${w>3.841?'Rejeita-se':'Não se rejeita'}</td></tr><tr><td class="l">Os dois coeficientes são zero</td><td>${nf(j,2)}</td><td>5,99</td><td>${P(p2(j))}</td><td class="l">${j>5.991?'Rejeita-se':'Não se rejeita'}</td></tr></tbody></table></div><p>A diferença é de ${nf(o.a-o.b)}, com erro-padrão de ${nf(Math.sqrt(vd))}.</p>`})},
spei(el){
 el.innerHTML=`<h4>A sobreposição das janelas do SPEI-6</h4><p>Cada quadrado é um mês. Os meses em comum aumentam a correlação entre os dois índices mesmo quando o balanço de um mês não informa nada sobre o do seguinte.</p><div class="ctl">${ctl('h','Distância em meses',0,8,1,1)}</div><div class="sai"></div>`;
 liga(el,(o,t)=>{const h=o.h;t('h',h);const c=Math.max(0,6-h);let s='';for(let i=0;i<14;i++){const A=i>=8&&i<14,B=i>=8-h&&i<14-h,x=70+i*52;s+=`<rect x="${x}" y="10" width="44" height="26" rx="4" fill="${A?(B?'var(--p2)':'var(--p1)'):'var(--tom)'}"/><rect x="${x}" y="44" width="44" height="26" rx="4" fill="${B?(A?'var(--p2)':'var(--p1)'):'var(--tom)'}"/>`}
  el.querySelector('.sai').innerHTML=`<svg viewBox="0 0 800 78" role="img" aria-label="${c} meses em comum"><text x="0" y="28">t</text><text x="0" y="62">${h?'t-'+h:'t'}</text>${s}</svg><p style="margin-top:8px">As duas janelas têm <strong>${c}</strong> ${c===1?'mês':'meses'} em comum. Com meses independentes, a correlação seria de ${nf(c/6)}.${h===1?' No painel, ela é de 0,878.':h===6?' No painel, ela é de 0,22.':''}</p>`})}};
window.desenha=function(raiz){raiz.querySelectorAll('.chart').forEach(e=>D[e.dataset.chart]&&coef(e,D[e.dataset.chart]));raiz.querySelectorAll('.wid').forEach(e=>{if(W[e.dataset.wid]&&!e.firstChild)W[e.dataset.wid](e)})};
})();
