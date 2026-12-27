#!/usr/bin/env python3
"""Gera o site estático em docs/ a partir das fontes em LaTeX.
Uso: python3 site/build.py   (na raiz do repositório)"""
import re, json, html, os, shutil, sys, hashlib
from pathlib import Path
AQUI=Path(__file__).resolve().parent; RAIZ=AQUI.parent
sys.path.insert(0,str(AQUI))
import tex2html as T, obras_dados as OD
MONO=RAIZ/'monografia'; GUIA=RAIZ/'guia'; OUT=RAIZ/'docs'
limpa=lambda s:re.sub(r'(?<!\\)%.*','',s)
le=lambda p:Path(p).read_text(encoding='utf-8')
tira=lambda h:html.unescape(re.sub(r'<[^>]+>','',re.sub(r'<span class="m"[^>]*data-tex="([^"]*)"[^>]*></span>',lambda m:m[1].replace('^2','²').replace('$',''),h)))

# ---------- bibliografia ----------
def acento(s):
    import unicodedata
    s=re.sub(r"\\([`'^~\"])\{?\\?([A-Za-z])\}?",lambda m:unicodedata.normalize('NFC',m[2]+T.ACC['\\'+m[1]]),s)
    s=re.sub(r"\\c\{?\s*([cC])\}?",lambda m:'ç' if m[1]=='c' else 'Ç',s)
    return s.replace('\\oe','œ').replace('\\ ',' ').replace('\\&','&').replace('{','').replace('}','').replace('--','-')
def bib():
    t=le(MONO/'referencias.bib'); B={}
    for m in re.finditer(r'@(\w+)\{([^,\s]+),',t):
        i=m.start()+len(m[1])+1; corpo,_=T.arg(t,i); d={'tipo':m[1]}
        for f in re.finditer(r'(\w+)\s*=\s*(?=\{)',corpo):
            try: d[f[1].lower()],_=T.arg(corpo,f.end())
            except Exception: pass
        B[m[2]]={k:re.sub(r'\s+',' ',acento(v)) for k,v in d.items()}
    return B
B=bib()
def sobren(a):
    a=a.strip()
    if ',' in a: return a.split(',')[0].strip()
    return a.split()[-1] if a.upper()!=a else a
ESPEC={'UNICEF2024':'UNICEF','WMO2026':'OMM','DelValle2024':'del Valle','Chaisemartin2020':"de Chaisemartin e D'Haultfœuille",'Sousa2025':'de Sousa et al.','Santos2025':'Santos et al.'}
def curto(k):
    b=B[k]
    if k in ESPEC: return ESPEC[k]
    A=[sobren(x) for x in re.split(r'\s+and\s+',b['author'])]
    return A[0]+' et al.' if len(A)>3 else ' e '.join([', '.join(A[:-1]),A[-1]]) if len(A)>1 else A[0]
# ---------- obras: trechos e resumos da base ----------
OBR=json.loads(le(AQUI/'obras_base.json'))
K2F={v[0]:f for f,v in OD.O.items() if v[0]}
F2K={f:v[0] for f,v in OD.O.items()}
CIT={}   # chave -> [(rotulo, link, frase)]
def slugobra(f): return 'obra-'+f[1:]+'.html'
def fonte(k): return slugobra(K2F[k]) if k in K2F else 'monografia.html#ref-'+k   # matérias de jornal não têm ficha

class C(T.Ctx):
    def idde(s,l): return re.sub(r'[^A-Za-z0-9]+','-',l or 'x')
    def ref(s,l,cmd):
        L=s.labels.get(l)
        if not L: raise KeyError('rótulo sem destino: '+l)
        num=L[0]; tx=f'({num})' if cmd=='eqref' else num
        return f'<a class="xr" href="{L[1]}">{tx}</a>'
    def obra(s,k,h):
        f='f'+k
        if f not in OD.O: raise KeyError('obra '+k)
        s.obras.setdefault(f,0); return f'<a class="ob" href="{slugobra(f)}">{h}</a>'
    def fig(s,g):
        n=Path(g).stem
        for e in('.svg','.webp'):
            if (OUT/'assets/figuras'/(n+e)).exists(): return f'assets/figuras/{n}{e}'
        raise FileNotFoundError(g)
    def figura(s,l,cap,g,f):
        num=s.labels[l][0]; src=s.fig(g)
        p=re.match(r'(.*?)\.?\s*Nota: (.*)$',f,re.S)
        leg=(f'<span>Nota: {p[2].strip().rstrip(".")}.</span><span>Fonte: {p[1].strip().rstrip(".")}.</span>' if p else f'<span>Fonte: {f.strip().rstrip(".")}.</span>')
        it=INTER.get(l,''); it=f'<div class="chart" data-chart="{it}"></div>' if it else ''
        img=f'<a class="zoom" href="{src}"><img loading="lazy" src="{src}" alt="{html.escape(tira(cap))}"></a>'
        corpo=it+(f'<details class="orig-fig"><summary>Ver a figura da monografia</summary>{img}</details>' if it else img)
        return f'<figure class="fig" id="{s.idde(l)}"><div class="figh"><strong>{num}</strong> {cap.strip().rstrip(".")}</div>{corpo}<figcaption>{leg}</figcaption></figure>'
    def grafico(s,f,l):
        src=s.fig(f); n=re.search(r'Figura (\d+)',tira(l)); it=INTERG.get(Path(f).stem,'')
        img=f'<a class="zoom" href="{src}"><img loading="lazy" src="{src}" alt="{html.escape(tira(l))}"></a>'
        return f'<figure class="fig">{f"<div class=chart data-chart={it}></div>" if it else img}<figcaption><span>{l}</span></figcaption></figure>'
INTER={}   # a monografia traz somente as próprias figuras
INTERG={'F5_1_escada_diarreia':'escada','F5_8_tercis':'tercis'}

PAG=[]   # dict(slug,titulo,grupo,pai,html,desc)
def pagina(slug,titulo,html_,grupo,num='',pai=None,tipo='',desc='',notas=()):
    if notas: html_+='<section class="notas"><h3>Notas</h3><ol>'+''.join(f'<li id="nota-{i}">{n} <a href="#ref-{i}" aria-label="Voltar ao texto">↩</a></li>' for i,n in enumerate(notas,1))+'</ol></section>'
    PAG.append(dict(slug=slug,titulo=titulo,html=html_,grupo=grupo,num=num,pai=pai,tipo=tipo,desc=desc))

# ---------- monografia ----------
def rot_mono():
    L={}
    for m in re.finditer(r'\\newlabel\{((?:sec|chap|tab|fig|quad|eq):[^}]*)\}\{\{([^}]*)\}\{(\d+)\}',le(MONO/'main.aux')): L[m[1]]=[m[2],None,m[3]]
    return L
LM=rot_mono()
CAPS=[('01_introducao',1),('02_modelo_teorico',2),('03_dados',3),('04_estrategia',4),('05_resultados',5),('06_conclusao',6)]
def expande(t):
    return re.sub(r'\\input\{(?:TCC_Overleaf/)?(tabelas/[^}]*)\}',lambda m:'\n\n'+limpa(le(MONO/(m[1]+('' if m[1].endswith('.tex') else '.tex'))))+'\n\n',t)
def partes(t,cmd=r'\\section\{'):
    i=[m.start() for m in re.finditer(cmd,t)]
    return t[:i[0]] if i else t,[t[a:b] for a,b in zip(i,i[1:]+[len(t)])]
MS=[]
for f,n in CAPS:
    t=expande(limpa(le(MONO/'capitulos'/(f+'.tex')))); t=t[t.index(r'\chapter'):]
    tt,j=T.arg(t,len(r'\chapter')); intro,secs=partes(t[j:])
    if secs:
        MS.append((f'monografia.html#s{n}',tt,str(n),intro,None))
        for k,s in enumerate(secs,1):
            st,j=T.arg(s,len(r'\section')); MS.append((f'monografia.html#s{n}-{k}',st,f'{n}.{k}',s[j:],f'monografia.html#s{n}'))
    else: MS.append((f'monografia.html#s{n}',tt,str(n),t[j:],None))
for sl,_,_,s,_ in MS:
    for l in re.findall(r'\\label\{([^}]*)\}',s)+re.findall(r'\\captiontop\{([^}]*)\}',s):
        if l in LM: LM[l][1]=sl if l.startswith(('sec','chap')) and s.find(l)<200 else 'monografia.html#'+re.sub(r'[^A-Za-z0-9]+','-',l)
LM={k:v for k,v in LM.items() if v[1]}
def cita_factory(num,slug,ctx):
    def cita(ks,cmd):
        r=[]
        for k in [x.strip() for x in ks.split(',')]:
            CIT.setdefault(k,[])
            if (num,slug) not in CIT[k]: CIT[k].append((num,slug))
            a=curto(k);y=B[k]['year']; r.append(f'<a class="ob" href="{fonte(k)}">{a} ({y})</a>' if cmd=='citeonline' else f'<a class="ob" href="{fonte(k)}">{a}, {y}</a>')
        return ', '.join(r) if cmd=='citeonline' else '('+'; '.join(r)+')'
    return cita
SEC=[]   # (âncora, número, título, nível, html) da monografia
def pre_textual(arq,chave):
    t=limpa(le(MONO/'01_Pre_textuais'/arq)); t=t[t.index(r'\end{center}')+12:]; t=re.sub(r'\$\\!\$\\\\','',t)
    a,b=t.split(r'\vspace{1cm}'); b=b[b.index(chave):]
    c=C('mono',LM,None,'0'); c.obras={}
    return f'<p>{T.inline(a.replace(chr(92)+"noindent","").strip(),c)}</p><p class="cont"><strong>{chave[:-1]}.</strong> {T.inline(b.strip()[len(chave):].strip(),c)}</p>'
def conv_mono():
    notas=[]
    SEC.append(('resumo','','Resumo',1,pre_textual('Resumo.tex','Palavras-chave:')))
    SEC.append(('abstract','','Abstract',1,'<div lang="en">'+pre_textual('Abstract.tex','Keywords:')+'</div>'))
    for sl,tt,num,s,pai in MS:
        s=re.sub(r'\\label\{(sec|chap):[^}]*\}','',s)
        c=C('mono',LM,None,num.split('.')[0]); c.obras={}; c.notas=notas; c.cita=cita_factory(num,sl,c)
        h=T.blocos(s,c).replace('<h3>','<h4>').replace('</h3>','</h4>')
        SEC.append((sl.split('#')[1],num,tira(T.inline(tt,c)),1 if pai is None else 2,h))
    rs=sorted(((T.unicodedata_simples(ref_abnt(k)[0]),k) for k in CIT))
    ref=''.join(f'<li id="ref-{k}">{ref_abnt(k)[0]} '+(f'<a href="{slugobra(K2F[k])}">Ficha e trechos</a>' if k in K2F else f'<a href="{ref_abnt(k)[1]}" rel="noopener">Abrir a fonte</a>')+'</li>' for _,k in rs)
    SEC.append(('referencias','','Referências',1,f'<ul class="refs">{ref}</ul>'))
    h=''
    for a,num,tt,nv,x in SEC:
        t='h2' if nv==1 else 'h3'
        h+=f'<{t} id="{a}">'+(f'<span class="hn">{num}</span> ' if num else '')+html.escape(tt)+f'</{t}>\n{x}\n'
    pagina('monografia.html','Seca, abastecimento de água e internações por doenças infecciosas intestinais na Amazônia Legal',h.replace('href="monografia.html#','href="#'),'mono','',None,'mono',notas=notas)
# ---------- guia ----------
GC=[(f'fundamentos/f{i}',f'F{i}','fund') for i in range(1,8)]+[('capitulos/'+x,str(i),'modelo' if i<11 else 'prat') for i,x in enumerate(['01_calculo','02_teoria','03_dados','04_painel','05_inferencia','06_poisson','07_multiplicidade','08_interacoes','09_tempo','10_mecanismos','11_estudo','12_perguntas'],1)]
GS=[];LG={}
for f,n,g in GC:
    t=limpa(le(GUIA/(f+'.tex'))); i=t.index(r'\aula'); tt,j=T.arg(t,i+5); intro,secs=partes(t[j:])
    base='guia-'+n.lower(); L0=(f'{base}.html',tt,n,intro,None,g); GS.append(L0); eq=0
    for k,s in enumerate([intro]+secs):
        sl=f'{base}.html' if k==0 else f'{base}-{k}.html'
        if k:
            st,j=T.arg(s,len(r'\section')); corpo=s[j:]; GS.append((sl,st,f'{n}.{k}',corpo,f'{base}.html',g))
        else: corpo=s
        toks=re.finditer(r'\\begin\{(equation|align)\}|\\label\{([^}]*)\}|\\\\|\\end\{align\}',corpo); al=False
        cab=True
        for m in toks:
            if m[1]=='equation': eq+=1;cur=eq;cab=False
            elif m[1]=='align': eq+=1;cur=eq;al=True;cab=False
            elif m[0]=='\\\\' and al: eq+=1;cur=eq
            elif m[0].startswith(r'\end'): al=False
            elif m[2]:
                pre=corpo[:m.start()].strip()
                if pre=='' or (cab and k==0): LG[m[2]]=[n if k==0 else f'{n}.{k}',sl]
                elif corpo[max(0,m.start()-60):m.start()].rfind('subsection')>=0 or re.search(r'\\subsection\*?\{[^\n]*\}$',pre): LG[m[2]]=[f'{n}.{k}',sl+'#'+re.sub(r'[^A-Za-z0-9]+','-',m[2])]
                else: LG[m[2]]=[f'{n}.{eq}',sl+'#'+re.sub(r'[^A-Za-z0-9]+','-',m[2])]
# "Tabela 8", "Figura 11", "seção 5.1" do guia levam à monografia
TAB={v[0]:v[1] for k,v in LM.items() if k.startswith(('tab','fig','quad'))}
SECM={num:sl for sl,_,num,_,_ in MS}
def liga_mono(h):
    def sub(seg):
        seg=re.sub(r'\b(Tabela|Figura|Quadro) (\d+)\b',lambda m:f'<a class="xr" href="{TAB[m[0]]}">{m[0]}</a>' if m[0] in TAB else m[0],seg)
        return re.sub(r'\b([Ss]eção) (\d\.\d)\b',lambda m:f'<a class="xr" href="{SECM[m[2]]}">{m[0]}</a>' if m[2] in SECM else m[0],seg)
    out=[];d=0
    for p in re.split(r'(<[^>]+>)',h):
        if p.startswith('<a'): d+=1
        if p.startswith('</a'): d-=1
        out.append(sub(p) if not p.startswith('<') and d==0 else p)
    return ''.join(out)
USO={}
def conv_guia():
    st={}
    for sl,tt,num,s,pai,g in GS:
        ch=num.split('.')[0]; c0=st.setdefault(ch,[0,0])
        c=C('guia',LG,None,ch); c.neq,c.nex=c0; c.obras={}
        s=re.sub(r'^\s*\\label\{[^}]*\}','',s)
        h=T.blocos(s,c); st[ch]=[c.neq,c.nex]
        def lig(h): return liga_mono(h)
        h=lig(h)
        for w in WID.get(num,[]): h=h+w[1]
        for f in c.obras: USO.setdefault(f,[]).append((num,sl))
        pagina(sl,tira(T.inline(tt,c)),h,g,num,pai,'cap' if pai is None else 'sec',notas=c.notas)
WID={'F1.4':[('','<div class="wid" data-wid="plim"></div>')],'F2.5':[('','<div class="wid" data-wid="wald"></div>')],'F6.2':[('','<div class="wid" data-wid="spei"></div>')]}
# ---------- obras ----------
def ref_abnt(k):
    b=B[k]; A=[]
    for x in re.split(r'\s+and\s+',b.get('author','')):
        x=x.strip()
        if ',' in x: s_,p=x.split(',',1); A.append(f'{s_.strip().upper()}, {p.strip()}')
        else: A.append(x)
    a='; '.join(A[:3])+(' et al' if len(A)>3 else '') if len(A)>3 else '; '.join(A)
    if len(A)>3: a=A[0]+' et al'
    r=f'{html.escape(a.rstrip(chr(46)))}. '
    if b.get('journal'):
        r+=re.sub(r'\?\.','?',f'{html.escape(b.get("title",""))}.')+f' <strong>{html.escape(b["journal"])}</strong>'
        for q,l in(('volume','v.'),('number','n.'),('pages','p.')):
            if b.get(q): r+=f', {l} {html.escape(b[q])}'
        r+=f', {b["year"]}.'
    else:
        r+=f'<strong>{html.escape(b.get("title","").rstrip(chr(46)))}</strong>. {html.escape((b["booktitle"]+", "+b.get("address","")) if b.get("booktitle") else b.get("howpublished") or b.get("publisher") or b.get("institution") or "")}, {b["year"]}.'
    u=b.get('url') or ('https://doi.org/'+b['doi'] if b.get('doi') else '')
    return r,u
def conv_obras():
    c=C('guia',LG,None,'0');c.obras={}
    lig=lambda x:liga_mono(T.inline(x,c))
    pagina('obras.html','Referências e Trechos','',"obras",'',None,'cap')
    idx='<p>Cada página reúne a pergunta e o método de uma obra, os trechos originais que fundamentam a citação, a relação com a monografia e os lugares em que ela é citada. As obras marcadas como leitura de apoio não constam da bibliografia da monografia e complementam os fundamentos do guia.</p>'
    for gi,gn in enumerate(OD.G):
        idx+=f'<h3>{gn}</h3><div class="tab obras"><table><thead><tr><th class="l">Obra</th><th class="l">Relação</th><th class="l">Citada em</th></tr></thead><tbody>'
        for f,(k,g,tipo,por,alc) in OD.O.items():
            if g!=gi: continue
            o=OBR.get(f) or OD.N[f]; sl=slugobra(f)
            onde=', '.join(f'<a href="{s}">{n}</a>' for n,s in CIT.get(k,[])) if k else ', '.join(f'<a href="{s}">guia {n}</a>' for n,s in USO.get(f,[])[:4]) or '–'
            idx+=f'<tr><td class="l"><a href="{sl}">{lig(o["rot"])}</a></td><td class="l">{tipo}</td><td class="l">{onde}</td></tr>'
            h=f'<p class="met">{tipo}{" – "+lig(o["met"]) if o.get("met") else ""}</p><p class="orgt"><em>{lig(o["tit"])}</em></p>'
            if o.get('perg'): h+=f'<h3>{lig(o["perg"])}</h3>'
            h+=''.join(f'<p>{lig(p)}</p>' for p in o.get('res',[]))
            if o['q']:
                h+='<h3>Trechos originais</h3>'+''.join(f'<blockquote><p>“{lig(q)}”</p><cite>{lig(l)}</cite></blockquote>' for l,q in o['q'])
            h+=f'<h3>{"Por que fundamenta a citação" if k else "Relação com o tema"}</h3><p>{lig(por)}</p><h3>Alcance</h3><p>{lig(alc)}</p>'
            if k:
                r,u=ref_abnt(k); h+='<h3>Onde é citada na monografia</h3><p>'+', '.join(f'<a href="{s}">{"Capítulo" if "." not in n else "Seção"} {n}</a>' for n,s in CIT.get(k,[]))+'.</p>'
                h+=f'<h3>Referência</h3><p class="refb">{r}{f" <a href={chr(34)}{u}{chr(34)} rel=noopener>Abrir a fonte</a>" if u else ""}</p>'
            else:
                if o.get('url'): h+=f'<p><a href="{o["url"]}" rel="noopener">Abrir a fonte</a></p>'
            us=USO.get(f,[])
            if us: h+='<h3>No guia</h3><p>'+', '.join(f'<a href="{s}">{n}</a>' for n,s in us)+'.</p>'
            PAG.append(dict(slug=sl,titulo=tira(lig(o['rot'])),html=h,grupo='obras',num='',pai='obras.html',tipo='obra',desc='',sub=gn))
        idx+='</tbody></table></div>'
    next(p for p in PAG if p['slug']=='obras.html')['html']=idx

# ---------- páginas fixas ----------
import zipfile
def tam(p):
    n=Path(p).stat().st_size; return f'{n/1e6:.0f} MB' if n>=1e6 else f'{max(1,round(n/1e3))} KB'
def pag_dados():
    import csv
    D=OUT/'dados'; h=le(AQUI/'dados.html')
    with open(D/'dicionario_painel.csv',encoding='utf-8-sig') as f: V=list(csv.DictReader(f))
    def num(x):
        if x=='': return '–'
        v=float(x); a=abs(v); s=f'{v:,.0f}' if a>=1000 else f'{v:.1f}' if a>=100 else f'{v:.2f}'
        return '0,00' if s in('-0.00','0.00') else s.replace(',','_').replace('.',',').replace('_','.')
    SEMM={'id_municipio_6','uf_num','time_m','ano','mes','cobacia','lon_pw','lat_pw'}
    tr=''.join(f'<tr><td class="l"><code>{v["variavel"]}</code></td><td class="l">{html.escape(v["descricao"])}</td><td class="l">{html.escape(v["fonte"]).replace("-","–") if v["fonte"]=="-" else html.escape(v["fonte"])}</td><td class="c n">{int(v["observacoes"]):,}</td><td class="c n">{"–" if v["variavel"] in SEMM else num(v["media"])}</td></tr>'.replace(f'{int(v["observacoes"]):,}',f'{int(v["observacoes"]):,}'.replace(',','.')) for v in V)
    z=lambda n,q:tam(D/n) if (D/n).exists() else q
    for a,b in {'NVAR':str(len(V)),'VARS':tr,'Z1':z('painel_final_v6.zip','43 MB'),'Z2':z('painel_final_v6_csv.zip','38 MB')}.items(): h=h.replace('{{'+a+'}}',b)
    return h
PASTAS=[('6_modelos','Estimações','Programas em Stata que estimam os modelos a partir do painel final. Quando o painel não está no computador, eles o baixam da página de <a href="dados.html">Dados</a>.'),
 ('1_clima','Clima','Coleta do TerraClimate e cálculo do SPEI por município, com ponderação pela população.'),
 ('2_saude','Saúde','Internações do SIH/SUS, casos do SINAN, óbitos do SIM e estabelecimentos.'),
 ('3_moderadores','Moderadores','Floresta, distância a rios navegáveis, produto e saneamento.'),
 ('4_painel','Montagem do painel','Junção das fontes em um painel de município e mês.'),
 ('5_descritivas','Figuras e tabelas','Mapas, séries e estatísticas descritivas do capítulo 3.')]
DESC={'00_preparar.do':'Cria as pastas, baixa o painel e instala os pacotes. É chamado pelos demais','TCC_modelos_v6_1_principal.do':'Efeito por faixa do SPEI-6, cauda seca, falsificação, robustez e valores-q','TCC_modelos_v6_2_heterogeneidade.do':'Interações com água, floresta e características dos municípios','TCC_modelos_v6_3_cota_mecanismo.do':'Cota dos rios e efeitos por fase do El Niño','TCC_modelos_v6_4_dda_malaria.do':'Casos notificados de diarreia aguda e de malária','TCC_modelos_v6_5_canais_antecipacao.do':'Canais, antecipações e componente inesperado da seca','TCC_modelos_v6_6_populacao.do':'Séries alternativas de população','TCC_modelos_v7_1_sus_qvalores.do':'Renda, planos privados, tercis e valores-q','robustez_extra_v0812.do':'Efeitos fixos por bacia, margens e amostras adicionais','dell_conley_v1412.do':'Painel anual, diferenças longas e erros de Conley','robustez_dcdh_v1412.do':'Estimador de de Chaisemartin e D’Haultfœuille','construir_painel_v6.py':'Interpolação da população entre os Censos e taxas do painel final',
'TerraClimate_Municipality_Panel.ipynb':'Coleta do clima e cálculo do SPEI','01_coleta_sih_aih_bigquery.ipynb':'Internações e gastos do SIH/SUS','02_coleta_sinan_sim_datasus.ipynb':'Notificações do SINAN e óbitos do SIM','03_coleta_estabelecimentos_sih.ipynb':'Estabelecimentos que registram internações','04_coleta_sinan_incidencia.ipynb':'Casos das doenças de notificação','05_coleta_sih_idade_cid.py':'Internações por idade e diagnóstico','05_coleta_moderadores.ipynb':'Características dos municípios','06_montagem_painel.ipynb':'Junção das bases','README.md':'Notas sobre as fontes e a ordem de execução','cap3_descritivas.ipynb':'Figuras e tabelas do capítulo 3','municipios_fora_do_painel.csv':'Municípios excluídos do painel'}
def pag_codigos():
    C_=OUT/'codigos'; shutil.rmtree(C_,ignore_errors=True); C_.mkdir(parents=True)
    arq=sorted(p for p in (RAIZ/'codigos').rglob('*') if p.is_file() and '__pycache__' not in p.parts)
    with zipfile.ZipFile(C_/'codigos.zip','w',zipfile.ZIP_DEFLATED) as z:
        for p in arq:
            r=p.relative_to(RAIZ/'codigos'); (C_/r).parent.mkdir(parents=True,exist_ok=True); shutil.copyfile(p,C_/r)
            i=zipfile.ZipInfo('codigos/'+r.as_posix(),(2026,12,26,0,0,0)); i.compress_type=zipfile.ZIP_DEFLATED; i.external_attr=0o644<<16; z.writestr(i,p.read_bytes())
    h=f'<p>Os programas estão em pastas numeradas pela ordem de execução. A coleta e a montagem do painel foram feitas em Python e as estimações, em Stata. Para reproduzir os resultados, são necessários somente os programas da pasta de estimações, visto que o painel final já está disponível em <a href="dados.html">Dados</a>.</p><div class="baixa"><a class="cartao pri" href="codigos/codigos.zip" download><strong>Todos os programas</strong><span>Python e Stata, em um único arquivo</span><small>{tam(C_/"codigos.zip")}</small></a><a class="cartao" href="dados.html"><strong>Painel final</strong><span>Stata e CSV, com dicionário de variáveis</span><small>Página de dados</small></a></div><h2 id="executar">Como executar</h2><p>O bloco abaixo baixa e executa o programa dos resultados principais no Stata, na versão 17 ou posterior. A primeira execução cria a pasta seca_saude no diretório corrente, baixa o painel e instala os pacotes que faltam, entre eles reghdfe e ppmlhdfe. Tabelas e figuras são gravadas em data/output/model_results, dentro dessa pasta.</p><pre><code>* opcional: escolher a pasta de trabalho\n* global root "C:/minha/pasta"\ncopy "https://ocaiocoutinho.github.io/seca-saude-amazonia/codigos/6_modelos/TCC_modelos_v6_1_principal.do" "principal.do", replace\ndo "principal.do"</code></pre>'
    for d,t,x in PASTAS:
        h+=f'<h2 id="{d}">{t}</h2><p>{x}</p><div class="arqs">'
        for p in [p for p in arq if p.relative_to(RAIZ/'codigos').parts[0]==d]:
            u='codigos/'+p.relative_to(RAIZ/'codigos').as_posix()
            h+=f'<div class="arq"><div><strong>{p.name}</strong><span>{DESC[p.name]}</span></div><button type="button" class="b" data-codigo="{u}">Ver</button><a class="b" href="{u}" download>Baixar</a></div>'
        h+='</div>'
    return h
def pag_suporte():
    def lst(g): return ''.join(f'<a href="{p["slug"]}"><span>{p["num"]}</span>{html.escape(p["titulo"])}</a>' for p in PAG if p['grupo']==g and not p['pai'])
    return f'<p>O material retoma os conceitos utilizados na monografia, com exemplos do próprio trabalho, e aprofunda o modelo, a estimação e a leitura dos resultados. Os trechos selecionados podem ser marcados em quatro cores e anotados. O conjunto também está disponível em <a href="pdf/guia.pdf">PDF</a>.</p><h2 id="fund">Fundamentos</h2><p>Probabilidade, testes de hipóteses, regressão, Poisson, painel e séries de tempo, seguidos da literatura que situa a contribuição do estudo.</p><nav class="indice" aria-label="Fundamentos">{lst("fund")}</nav><h2 id="modelo">Modelo e estimação</h2><p>As derivações do modelo teórico e a leitura de cada resultado, na ordem em que aparecem na monografia.</p><nav class="indice" aria-label="Modelo e estimação">{lst("modelo")}</nav><h2 id="prat">Exercícios e perguntas</h2><p>Um estudo dirigido com resoluções e perguntas frequentes sobre o trabalho.</p><nav class="indice" aria-label="Exercícios e perguntas">{lst("prat")}</nav>'
def fixas_ini():
    pagina('index.html','Seca e internações na Amazônia Legal',le(AQUI/'inicio.html'),'ini','',None,'ini')
def fixas_fim():
    PAG.insert(next(i for i,p in enumerate(PAG) if p['grupo']=='fund'),dict(slug='suporte.html',titulo='Suporte à Leitura',html=pag_suporte(),grupo='sup',num='',pai=None,tipo='hub',desc=''))
    pagina('dados.html','Dados',pag_dados(),'dados','',None,'fixa')
    pagina('codigos.html','Códigos',pag_codigos(),'cod','',None,'fixa')
    pagina('sobre.html','Sobre',le(AQUI/'sobre.html'),'sobre','',None,'texto')

GR=[('ini',None),('mono','Monografia'),('sup','Suporte à Leitura'),('fund','Fundamentos'),('modelo','Modelo e estimação'),('prat','Exercícios e perguntas'),('dados','Dados'),('cod','Códigos'),('obras','Referências e Trechos'),('sobre','Sobre')]
ICO={'ini':'M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1Z','mono':'M12 7v14M3 18V4a1 1 0 0 1 1-1h4a4 4 0 0 1 4 4 4 4 0 0 1 4-4h4a1 1 0 0 1 1 1v14h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3Z','sup':'M22 9 12 4 2 9l10 5 10-5ZM6 11.5V16c0 1.7 2.7 3 6 3s6-1.3 6-3v-4.5M22 9v6','dados':'M12 3v12M7 10l5 5 5-5M4 17v3a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-3','cod':'m16 18 6-6-6-6M8 6l-6 6 6 6','obras':'M7 7h4v5a4 4 0 0 1-4 4M15 7h4v5a4 4 0 0 1-4 4','sobre':'M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18ZM12 11v5M12 8h.01'}
ABAS=[('ini','index.html','Início'),('mono','monografia.html','Monografia'),('sup','suporte.html','Suporte à Leitura'),('dados','dados.html','Dados'),('cod','codigos.html','Códigos'),('obras','obras.html','Referências e Trechos'),('sobre','sobre.html','Sobre')]
def aba(g): return 'sup' if g in('fund','modelo','prat','sup') else g
def abas(g):
    return ''.join(('<i class="sep"></i>' if k=='dados' else '')+f'<a href="{u}"{" class=on aria-current=page" if k==aba(g) else ""}><svg viewBox="0 0 24 24" aria-hidden="true"><path d="{ICO[k]}"/></svg>{n}</a>' for k,u,n in ABAS)
def lateral(atual):
    p0=next(p for p in PAG if p['slug']==atual); g0=aba(p0['grupo']); h=''
    if g0=='mono':
        for i,(a,num,tt,nv,_) in enumerate(SEC):
            r=(f'<span class="nn">{num}</span> ' if num else '')+html.escape(tt)
            if nv==2: h+=f'<a class="n2" href="#{a}">{r}</a>'
            elif i+1<len(SEC) and SEC[i+1][3]==2: h+=f'<details class="g"><summary>{r}</summary><a class="n2" href="#{a}">Visão geral</a>'
            else: h+=f'<a class="n1" href="#{a}">{r}</a>'
            if nv==2 and (i+1==len(SEC) or SEC[i+1][3]==1): h+='</details>'
        return h
    if g0=='sup':
        h+=f'<a class="n1{" on" if atual=="suporte.html" else ""}" href="suporte.html">Visão geral</a>'
        for g,nome in GR:
            if g not in('fund','modelo','prat'): continue
            ps=[p for p in PAG if p['grupo']==g]; h+=f'<details class="g"{" open" if p0["grupo"]==g else ""}><summary>{nome}</summary>'
            for p in [x for x in ps if not x['pai']]:
                fs=[x for x in ps if x['pai']==p['slug']]; num=f'<span class="nn">{p["num"]}</span> '
                if not fs: h+=f'<a class="n2{" on" if p["slug"]==atual else ""}" href="{p["slug"]}">{num}{html.escape(p["titulo"])}</a>';continue
                a=atual==p['slug'] or p0['pai']==p['slug']
                h+=f'<details class="s"{" open" if a else ""}><summary>{num}{html.escape(p["titulo"])}</summary><a class="n3{" on" if p["slug"]==atual else ""}" href="{p["slug"]}">Visão geral</a>'+''.join(f'<a class="n3{" on" if x["slug"]==atual else ""}" href="{x["slug"]}"><span class="nn">{x["num"]}</span> {html.escape(x["titulo"])}</a>' for x in fs)+'</details>'
            h+='</details>'
    if g0=='obras':
        h+=f'<a class="n1{" on" if atual=="obras.html" else ""}" href="obras.html">Todas as obras</a>'
        for sn in OD.G:
            fs=[p for p in PAG if p.get('sub')==sn]
            h+=f'<details class="g"{" open" if p0.get("sub")==sn else ""}><summary>{sn}</summary>'+''.join(f'<a class="n2{" on" if p["slug"]==atual else ""}" href="{p["slug"]}">{html.escape(p["titulo"])}</a>' for p in fs)+'</details>'
    return h
MODO='<div class="modo"><div class="seg" role="group" aria-label="Forma de leitura"><button type="button" data-modo="site" aria-pressed="true">Ler no site</button><button type="button" data-modo="pdf" aria-pressed="false">Ver em PDF</button></div><a class="b" href="pdf/monografia.pdf" download="Monografia Caio Coutinho.pdf">Baixar o PDF</a></div>'
VISOR='<iframe id="visor" title="Monografia em PDF" hidden></iframe>'
FAIXAS={'monografia.html':('agua','100%','alto','Pessoas carregam galões e uma caixa de água por um banco de areia do Rio Madeira, sob fumaça','Bruno Kelly/Reuters'),
 'dados.html':('rio','55%','baixo','Vista aérea de um rio com pouca água, em que quatro pessoas caminham sobre bancos de areia','The New York Times'),
 'codigos.html':('galao','45%','baixo','Homem carrega um galão de água sobre o leito seco e rachado de um rio, em direção a uma casa flutuante encalhada','WREG'),
 'obras.html':('galoes','72%','baixo','Quatro homens carregam galões de água sobre um banco de areia','Associated Press / Mongabay')}
def faixa(slug,dentro,pe=''):
    n,pos,lado,alt,cr=FAIXAS[slug]; fs=sorted((OUT/'assets').glob(n+'-*.webp'),key=lambda p:int(p.stem.split('-')[1]))
    return f'<div class="faixa {lado}"><img src="assets/{fs[-1].name}" srcset="'+', '.join(f'assets/{f.name} {f.stem.split("-")[1]}w' for f in fs)+f'" sizes="100vw" style="object-position:50% {pos}" alt="{alt}"><div class="fxt">{dentro}</div>{pe}<span class="hcr">Crédito: {cr}</span></div>'
def monta():
    mod=le(AQUI/'modelo.html')
    v=hashlib.sha1((le(OUT/'assets/app.js')+le(OUT/'assets/graficos.js')+le(OUT/'assets/style.css')).encode()).hexdigest()[:8]
    for i,p in enumerate(PAG):
        g=p['grupo']; ab=aba(g); fs=[x for x in PAG if x['pai']==p['slug']] if p['tipo']=='cap' and g!='obras' else []
        extra='<nav class="indice" aria-label="Seções do capítulo">'+''.join(f'<a href="{x["slug"]}"><span>{x["num"]}</span>{html.escape(x["titulo"])}</a>' for x in fs)+'</nav>' if fs else ''
        viz=lambda j:PAG[j] if 0<=j<len(PAG) and aba(PAG[j]['grupo'])==ab else None
        nav=''
        if ab in('sup','obras'):
            nav='<nav class="pn" aria-label="Páginas vizinhas">'+''.join(f'<a class="{c}" href="{q["slug"]}"><small>{l}</small>{(q["num"]+" ") if q["num"] else ""}{html.escape(q["titulo"])}</a>' if q else '<span></span>' for q,c,l in((viz(i-1),'ant','Anterior'),(viz(i+1),'pro','Próxima')))+'</nav>'
        gn=dict(GR)[g] or ''; paiT=next((x['titulo'] for x in PAG if x['slug']==p['pai']),'')
        mig=''
        if ab in('sup','obras') and p['slug'] not in('suporte.html','obras.html'):
            mig=' <span>/</span> '.join([f'<a href="{dict((k,u) for k,u,_ in ABAS)[ab]}">{dict((k,n) for k,_,n in ABAS)[ab]}</a>']+([gn] if ab=='sup' else [p.get('sub','')])+([f'<a href="{p["pai"]}">{html.escape(paiT)}</a>'] if p['pai'] and ab=='sup' else []))
            mig=f'<p class="migalha">{mig}</p>'
        h1=f'<span class="hn">{p["num"]}</span> {html.escape(p["titulo"])}' if p['num'] else html.escape(p['titulo'])
        lat=lateral(p['slug'])
        cab=(f'<h1>{h1}</h1>' if g!='ini' else '')+('<p class="autor">Caio Gabriel Viana Coutinho. Monografia em Ciências Econômicas, Universidade Federal de Pernambuco, 2026</p>' if g=='mono' else '')
        fx=faixa(p['slug'],cab,MODO if g=='mono' else '') if p['slug'] in FAIXAS else ''; topo=('' if fx else cab)+(VISOR if g=='mono' else '')
        d={'FAIXA':fx,'TITULO':html.escape('Início' if g=='ini' else 'Monografia' if g=='mono' else p['titulo']),'TOPO':topo,'MIG':mig,'ABAS':abas(g),'LATERAL':lat,'CONTEUDO':p['html'],'INDICE':extra,'NAV':nav,'SLUG':p['slug'][:-5],'V':v,'BASE':hashlib.sha1(p['html'].encode()).hexdigest()[:10],'TIPO':p['tipo'],'ABA':ab,'MARCA':'0' if ab in('ini','dados','cod','sobre') else '1','LAT':'com' if lat else 'sem'}
        s=re.sub(r'\{\{(\w+)\}\}',lambda m:d[m[1]],mod)
        (OUT/p['slug']).write_text(s,encoding='utf-8')
    # endereços da versão anterior do site
    velhos={'mono-resumo':'monografia.html#resumo','pdf':'monografia.html#pdf'}
    velhos.update({'mono-'+a[1:]:'monografia.html#'+a for a,*_ in SEC if re.match(r's\d',a)})
    for a,b in velhos.items():
        (OUT/(a+'.html')).write_text(f'<!doctype html><html lang="pt-BR"><meta charset="utf-8"><meta http-equiv="refresh" content="0;url={b}"><link rel="canonical" href="{b}"><title>Página movida</title><p>A página mudou para <a href="{b}">{b}</a>.</p></html>',encoding='utf-8')
if __name__=='__main__':
    A=OUT/'assets'; A.mkdir(parents=True,exist_ok=True)
    for f in OUT.glob('*.html'): f.unlink()
    fixas_ini(); conv_mono(); conv_guia(); conv_obras(); fixas_fim(); monta()
    falt=[k for k in CIT if k not in K2F and k not in('Ionova2024','Magnani2024')]; semuso=[k for k in K2F if k not in CIT]
    print(len(PAG),'páginas;',len(CIT),'obras citadas; sem ficha:',falt,'; ficha sem citação:',semuso)
    ids={p['slug']:set(re.findall(r'id="([^"]+)"',p['html']))|({'pdf'} if p['grupo']=='mono' else set()) for p in PAG}
    for p in PAG:
        for h in re.findall(r'href="([^":]+?)"',p['html']):
            a,_,b=h.partition('#'); a=a or p['slug']
            if a.endswith('.html') and a not in ids: print('link quebrado',p['slug'],h)
            elif b and a in ids and b not in ids[a]: print('âncora ausente',p['slug'],h)
            elif not a.endswith('.html') and not (OUT/a).exists(): print('arquivo ausente',p['slug'],h)
