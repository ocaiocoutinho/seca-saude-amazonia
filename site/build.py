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
INTER={'fig:escada_diarreia':'escada','fig:robustez':'robustez','fig:tercis':'tercis'}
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
        MS.append((f'mono-{n}.html',tt,str(n),intro,None))
        for k,s in enumerate(secs,1):
            st,j=T.arg(s,len(r'\section')); MS.append((f'mono-{n}-{k}.html',st,f'{n}.{k}',s[j:],f'mono-{n}.html'))
    else: MS.append((f'mono-{n}.html',tt,str(n),t[j:],None))
for sl,_,_,s,_ in MS:
    for l in re.findall(r'\\label\{([^}]*)\}',s)+re.findall(r'\\captiontop\{([^}]*)\}',s):
        if l in LM: LM[l][1]=sl if l.startswith(('sec','chap')) and s.find(l)<200 else sl+'#'+re.sub(r'[^A-Za-z0-9]+','-',l)
LM={k:v for k,v in LM.items() if v[1]}
def cita_factory(num,slug,ctx):
    def cita(ks,cmd):
        r=[]
        for k in [x.strip() for x in ks.split(',')]:
            CIT.setdefault(k,[])
            if (num,slug) not in CIT[k]: CIT[k].append((num,slug))
            a=curto(k);y=B[k]['year']; r.append(f'<a class="ob" href="{slugobra(K2F[k])}">{a} ({y})</a>' if cmd=='citeonline' else f'<a class="ob" href="{slugobra(K2F[k])}">{a}, {y}</a>')
        return ', '.join(r) if cmd=='citeonline' else '('+'; '.join(r)+')'
    return cita
def conv_mono():
    for sl,tt,num,s,pai in MS:
        s=re.sub(r'\\label\{(sec|chap):[^}]*\}','',s) if True else s
        c=C('mono',LM,None,num.split('.')[0]); c.obras={}; c.cita=cita_factory(num,sl,c)
        h=T.blocos(s,c)
        # rótulos de subseção
        pagina(sl,tira(T.inline(tt,c)),h,'mono',num,pai,'cap' if pai is None else 'sec',notas=c.notas)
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
    r=f'{html.escape(a)}. '
    if b.get('journal'):
        r+=f'{html.escape(b.get("title",""))}. <strong>{html.escape(b["journal"])}</strong>'
        for q,l in(('volume','v.'),('number','n.'),('pages','p.')):
            if b.get(q): r+=f', {l} {html.escape(b[q])}'
        r+=f', {b["year"]}.'
    else:
        r+=f'<strong>{html.escape(b.get("title",""))}</strong>. {html.escape(b.get("howpublished") or b.get("publisher") or b.get("institution") or "")}, {b["year"]}.'
    u=b.get('url') or ('https://doi.org/'+b['doi'] if b.get('doi') else '')
    return r,u
def conv_obras():
    c=C('guia',LG,None,'0');c.obras={}
    lig=lambda x:liga_mono(T.inline(x,c))
    pagina('obras.html','Obras e trechos','',"obras",'',None,'cap')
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
def resumo():
    t=limpa(le(MONO/'01_Pre_textuais/Resumo.tex')); t=t[t.index('Esta monografia'):]; a,b=t.split(r'\vspace{1cm}'); b=b[b.index('Palavras'):]
    c=C('mono',LM,None,'0');c.obras={}
    pagina('mono-resumo.html','Resumo',f'<p>{T.inline(a.strip(),c)}</p><p class="cont"><strong>Palavras-chave.</strong> {T.inline(b.strip()[len("Palavras-chave: "):],c)}</p>','mono','',None,'cap')
def fixas_ini():
    pagina('index.html','Seca e internações na Amazônia Legal',le(AQUI/'inicio.html'),'ini','',None,'ini')
def fixas_fim():
    pagina('pdf.html','PDF','''<p>Os dois documentos podem ser lidos nesta página ou baixados.</p>
<div class="pdfs"><button type="button" class="b" data-pdf="pdf/monografia.pdf" aria-pressed="true">Monografia</button><button type="button" class="b" data-pdf="pdf/guia.pdf" aria-pressed="false">Guia de estudo</button><a class="b" id="baixar-pdf" href="pdf/monografia.pdf" download>Baixar</a></div>
<iframe id="visor" title="Leitor de PDF" src="pdf/monografia.pdf"></iframe>''','pdf','',None,'cap')
    pagina('dados.html','Códigos e dados',le(AQUI/'dados.html'),'pdf','',None,'cap')

GR=[('ini',None),('mono','Monografia'),('fund','Fundamentos'),('modelo','Modelo e estimação'),('prat','Exercícios e perguntas'),('obras','Obras e trechos'),('pdf','Documentos')]
def lateral(atual):
    h=''
    p0=next(p for p in PAG if p['slug']==atual)
    for g,nome in GR:
        ps=[p for p in PAG if p['grupo']==g]
        if g=='ini': h+=f'<a class="n1{" on" if atual=="index.html" else ""}" href="index.html">Início</a>';continue
        ab=p0['grupo']==g
        h+=f'<details class="g"{" open" if ab else ""}><summary>{nome}</summary>'
        if g=='obras':
            h+=f'<a class="n2{" on" if atual=="obras.html" else ""}" href="obras.html">Todas as obras</a>'
            for sn in OD.G:
                fs=[p for p in ps if p.get('sub')==sn]; a=p0.get('sub')==sn
                h+=f'<details class="s"{" open" if a else ""}><summary>{sn}</summary>'+''.join(f'<a class="n3{" on" if p["slug"]==atual else ""}" href="{p["slug"]}">{html.escape(p["titulo"])}</a>' for p in fs)+'</details>'
        else:
            for p in [x for x in ps if not x['pai']]:
                fs=[x for x in ps if x['pai']==p['slug']]; num=f'<span class="nn">{p["num"]}</span> ' if p['num'] else ''
                if not fs: h+=f'<a class="n2{" on" if p["slug"]==atual else ""}" href="{p["slug"]}">{num}{html.escape(p["titulo"])}</a>';continue
                a=atual==p['slug'] or p0['pai']==p['slug']
                h+=f'<details class="s"{" open" if a else ""}><summary>{num}{html.escape(p["titulo"])}</summary><a class="n3{" on" if p["slug"]==atual else ""}" href="{p["slug"]}">Visão geral</a>'+''.join(f'<a class="n3{" on" if x["slug"]==atual else ""}" href="{x["slug"]}"><span class="nn">{x["num"]}</span> {html.escape(x["titulo"])}</a>' for x in fs)+'</details>'
        h+='</details>'
    return h
def monta():
    mod=le(AQUI/'modelo.html'); busca=[]
    v=hashlib.sha1((le(OUT/'assets/app.js')+le(OUT/'assets/graficos.js')+le(OUT/'assets/style.css')).encode()).hexdigest()[:8]
    for i,p in enumerate(PAG):
        fs=[x for x in PAG if x['pai']==p['slug']] if p['tipo']=='cap' and p['grupo']!='obras' else []
        extra='<nav class="indice" aria-label="Seções do capítulo">'+''.join(f'<a href="{x["slug"]}"><span>{x["num"]}</span>{html.escape(x["titulo"])}</a>' for x in fs)+'</nav>' if fs else ''
        ant,pro=(PAG[i-1] if i else None),(PAG[i+1] if i+1<len(PAG) else None)
        nav=''.join(f'<a class="{c}" href="{q["slug"]}"><small>{l}</small>{(q["num"]+" ") if q["num"] else ""}{html.escape(q["titulo"])}</a>' if q else '<span></span>' for q,c,l in((ant,'ant','Anterior'),(pro,'pro','Próxima')))
        gn=dict(GR)[p['grupo']] or ''; paiT=next((x['titulo'] for x in PAG if x['slug']==p['pai']),'')
        mig=' <span>/</span> '.join(x for x in [gn,f'<a href="{p["pai"]}">{html.escape(paiT)}</a>' if p['pai'] else ''] if x)
        h1=f'<span class="hn">{p["num"]}</span> {html.escape(p["titulo"])}' if p['num'] else html.escape(p['titulo'])
        d={'TITULO':html.escape(p['titulo']),'H1':h1,'MIG':mig,'LATERAL':lateral(p['slug']),'CONTEUDO':p['html'],'INDICE':extra,'NAV':nav,'SLUG':p['slug'][:-5],'V':v,'BASE':hashlib.sha1(p['html'].encode()).hexdigest()[:10],'TIPO':p['tipo'],'GRUPO':p['grupo']}
        s=re.sub(r'\{\{(\w+)\}\}',lambda m:d[m[1]],mod)
        (OUT/p['slug']).write_text(s,encoding='utf-8')
        tx=re.sub(r'<span class="m"[^>]*data-tex="([^"]*)"[^>]*></span>',' ',p['html']); tx=re.sub(r'\s+',' ',tira(tx)).strip()
        busca.append(dict(s=p['slug'],t=((p['num']+' ') if p['num'] else '')+p['titulo'],g=gn or 'Início',x=tx))
    (OUT/'assets/busca.json').write_text(json.dumps(busca,ensure_ascii=False),encoding='utf-8')
if __name__=='__main__':
    A=OUT/'assets'; A.mkdir(parents=True,exist_ok=True)
    for f in OUT.glob('*.html'): f.unlink()
    fixas_ini(); resumo(); conv_mono(); conv_guia(); conv_obras(); fixas_fim(); monta()
    falt=[k for k in CIT if k not in K2F]; semuso=[k for k in K2F if k not in CIT]
    print(len(PAG),'páginas;',len(CIT),'obras citadas; sem ficha:',falt,'; ficha sem citação:',semuso)
    ids={}
    for p in PAG: ids[p['slug']]=set(re.findall(r'id="([^"]+)"',p['html']))
    for p in PAG:
        for h in re.findall(r'href="([^":]+?)"',p['html']):
            a,_,b=h.partition('#'); a=a or p['slug']
            if a.endswith('.html') and a not in ids: print('link quebrado',p['slug'],h)
            elif b and a in ids and b not in ids[a]: print('âncora ausente',p['slug'],h)
