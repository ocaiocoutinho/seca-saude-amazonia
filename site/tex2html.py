"""Conversor de LaTeX para HTML restrito aos comandos usados na monografia e no guia."""
import re, html

def unicodedata_simples(s):
    import unicodedata
    return re.sub(r"<[^>]+>","",unicodedata.normalize("NFD",s)).encode("ascii","ignore").decode().lower()
def arg(t,i):
    """lê {…} a partir de i (ignora espaços) e devolve (conteúdo, posição seguinte)"""
    while i<len(t) and t[i] in ' \n\t': i+=1
    if i>=len(t) or t[i]!='{': return t[i:i+1],i+1
    d=0;j=i
    while j<len(t):
        if t[j]=='\\': j+=2; continue
        if t[j]=='{': d+=1
        elif t[j]=='}':
            d-=1
            if d==0: return t[i+1:j],j+1
        j+=1
    raise ValueError('chave aberta: '+t[i:i+60])
def opt(t,i):
    if i<len(t) and t[i]=='[':
        j=t.index(']',i); return t[i+1:j],j+1
    return None,i

MAC={r'\E':r'\mathbb{E}',r'\Var':r'\operatorname{Var}',r'\Cov':r'\operatorname{Cov}',r'\EP':r'\operatorname{EP}',r'\FDR':r'\operatorname{FDR}',r'\indic':r'\mathbf{1}'}
def mtex(s):
    for k,v in MAC.items(): s=re.sub(re.escape(k)+r'(?![A-Za-z])',lambda m:v,s)
    s=s.replace(r'{\rm pop}',r'{\mathrm{pop}}').replace(r'{\rm novo}',r'{\mathrm{novo}}').replace(r'{\rm atual}',r'{\mathrm{atual}}')
    s=re.sub(r'(\d)\.(\d{3})(?!\d)',r'\1{.}\2',s)
    s=re.sub(r'(?<=\d),(?=\d)',r'{,}',s)
    return s.strip()

class Ctx:
    def __init__(s,modo,labels,cita,prefix=''):
        s.modo=modo; s.labels=labels; s.cita=cita; s.notas=[]; s.neq=0; s.nex=0; s.cap=prefix; s.quer=[]; s.novas={}; s.slug=''; s.svg=0; s.capfig=None

def math(s,disp=False,num=None,id_=None):
    e=html.escape(mtex(s),quote=True)
    if disp:
        return f'<div class="eq"{f" id={chr(34)}{id_}{chr(34)}" if id_ else ""}><span class="m" data-d="1" data-tex="{e}"></span>'+(f'<span class="eqn">({num})</span>' if num else '')+'</div>'
    return f'<span class="m" data-tex="{e}"></span>'

ACC={"\\'":'\u0301','\\`':'\u0300','\\^':'\u0302','\\~':'\u0303','\\"':'\u0308','\\c':'\u0327'}
def inline(t,c):
    out=[];i=0;n=len(t)
    def put(x): out.append(x)
    while i<n:
        ch=t[i]
        if ch=='$':
            j=i+1
            while t[j]!='$' or t[j-1]=='\\': j+=1
            put(math(t[i+1:j]));i=j+1;continue
        if t.startswith('``',i): put('“');i+=2;continue
        if t.startswith("''",i): put('”');i+=2;continue
        if t.startswith('---',i): put('–');i+=3;continue
        if t.startswith('--',i): put('–');i+=2;continue
        if ch=='~': put('\u00a0');i+=1;continue
        if ch=='{':
            a,i=arg(t,i); put(inline(a,c));continue
        if ch=='}': i+=1;continue
        if ch!='\\': put(html.escape(ch,quote=False));i+=1;continue
        # comando
        if t[i:i+2] in ("\\'","\\`","\\^","\\~",'\\"'):
            a,j=arg(t,i+2); a=a.replace('\\i','i')
            import unicodedata; put(unicodedata.normalize('NFC',a[:1]+ACC[t[i:i+2]]+a[1:]));i=j;continue
        m=re.match(r'\\([A-Za-z]+\*?|.)',t[i:],re.S); cmd=m.group(1); i+=m.end()
        if re.match(r'[A-Za-z]',cmd):
            k=i
            while k<n and t[k]==' ': k+=1
            if cmd not in('textemdash',): pass
        if cmd in('%','$','&','#','_','{','}'): put(html.escape(cmd))
        elif cmd in(',',';',':','!',' ','enspace','quad','qquad'): put('' if cmd=='!' else '\u202f' if cmd==',' else ' '); 
        elif cmd=='newline': put('<br>')
        elif cmd=='\\':
            _,i=opt(t,i); put('<br>')
        elif cmd in('textbf',): a,i=arg(t,i); put('<strong>'+inline(a,c)+'</strong>')
        elif cmd in('textit','emph'): a,i=arg(t,i); put('<em>'+inline(a,c)+'</em>')
        elif cmd=='texttt': a,i=arg(t,i); put('<code>'+inline(a,c)+'</code>')
        elif cmd in('textsc','text','mbox','textls'): 
            _,i=opt(t,i); a,i=arg(t,i); put(inline(a,c))
        elif cmd=='texorpdfstring': a,i=arg(t,i); _,i=arg(t,i); put(inline(a,c))
        elif cmd=='href': u,i=arg(t,i); a,i=arg(t,i); put(f'<a href="{html.escape(u)}" rel="noopener">{inline(a,c)}</a>')
        elif cmd=='footnote': a,i=arg(t,i); c.notas.append(inline(a,c)); k=len(c.notas); put(f'<sup class="fn"><a href="#nota-{k}" id="ref-{k}">{k}</a></sup>')
        elif cmd in('ref','eqref','pageref'):
            a,i=arg(t,i); put(c.ref(a,cmd))
        elif cmd=='hyperref':
            l,i=opt(t,i); a,i=arg(t,i); L=c.labels.get(l); put(f'<a href="{L[1]}">{inline(a,c)}</a>' if L else inline(a,c))
        elif cmd in('cite','citeonline'): a,i=arg(t,i); put(c.cita(a,cmd))
        elif cmd=='fonte' and c.modo=='guia':
            k,i=arg(t,i); a,i=arg(t,i); put(c.obra(k,inline(a,c)))
        elif cmd=='label': a,i=arg(t,i); put(f'<span id="{c.idde(a)}"></span>')
        elif cmd in('vspace','hspace','setlength','color','vspace*'):
            a,i=arg(t,i)
            if cmd=='setlength': _,i=arg(t,i)
        elif cmd in('noindent','par','smallskip','medskip','bigskip','small','footnotesize','scriptsize','normalsize','hfill','relax','vfill','raggedright','centering','clearpage','null','ignorespaces','displaystyle'): put(' ' if cmd=='par' else '')
        elif cmd=='textemdash': put('–')
        elif cmd=='oe': put('œ')
        elif cmd in('textdegree',): put('°')
        elif cmd=='textasciitilde': put('~')
        elif cmd in('textordmasculine','textordfeminine'): put('º' if cmd=='textordmasculine' else 'ª')
        elif cmd=='ldots': put('…')
        elif cmd=='times': put('×')
        elif cmd=='S': put('§')
        else: raise ValueError('comando desconhecido \\'+cmd+' em '+t[max(0,i-60):i+60])
        if re.match(r'[A-Za-z]',cmd) and cmd in('oe','textemdash','noindent','medskip','smallskip'):
            while i<n and t[i]==' ': i+=1
    return ''.join(out)

def split_rows(b):
    rows=[];cur='';d=0;i=0;env=0
    while i<len(b):
        if b.startswith(r'\\',i) and d==0:
            i+=2
            if b.startswith('*',i): i+=1
            _,i=opt(b,i); rows.append(cur);cur='';continue
        if b[i]=='\\': cur+=b[i:i+2];i+=2;continue
        if b[i]=='{': d+=1
        if b[i]=='}': d-=1
        cur+=b[i];i+=1
    rows.append(cur); return rows
def split_cells(r):
    cs=[];cur='';d=0;i=0;mm=False
    while i<len(r):
        if r[i]=='\\': cur+=r[i:i+2];i+=2;continue
        if r[i]=='{': d+=1
        if r[i]=='}': d-=1
        if r[i]=='&' and d==0: cs.append(cur);cur='';i+=1;continue
        cur+=r[i];i+=1
    cs.append(cur);return cs

def colspec(s):
    s=re.sub(r'@\{(?:[^{}]|\{[^{}]*\})*\}','',s); al=[]
    i=0;pend=None
    while i<len(s):
        if s[i]=='>':
            a,i=arg(s,i+1); pend='c' if 'centering' in a else 'r' if 'raggedleft' in a else 'l'; continue
        if s[i] in 'lcr': al.append(s[i]);i+=1;pend=None;continue
        if s[i] in 'pmb': _,i=arg(s,i+1); al.append(pend or 'l');pend=None;continue
        i+=1
    return al
def curta(x):
    y=re.sub(r'\$[^$]*\$|\\[a-z]+','',x)
    return len(y)<40 and not re.search('[a-z]{4}',y)
def tabela(spec,body,c,cls='',head_n=1):
    al=colspec(spec); body=re.sub(r'\\(hline|toprule|bottomrule)\s*','',body); 
    secs=body.split(r'\midrule'); out=[];first=True
    def linha(r,tag):
        r=re.sub(r'\\(cmidrule|cline)(\([a-z]*\))?\{[^}]*\}','',r).strip()
        if not r: return ''
        tds='';k=0
        for x in split_cells(r):
            x=x.strip();sp=1;a=al[k] if k<len(al) else 'l'
            m=re.match(r'\\multicolumn',x)
            if m:
                s_,j=arg(x,m.end());f,j=arg(x,j);y,j=arg(x,j);sp=int(s_);x=y+x[j:];a=(colspec(f) or ['l'])[0]
            if a=='r':a='c'
            tds+=f'<{tag}{f" colspan={chr(34)}{sp}{chr(34)}" if sp>1 else ""} class="{a}{" n" if tag=="td" and a=="c" and curta(x) else ""}">{inline(x,c).strip()}</{tag}>';k+=sp
        return f'<tr>{tds}</tr>'
    if len(secs)>1: H,B=secs[0],r' \\ '.join(secs[1:])
    else:
        rr=split_rows(body);H,B=r'\\'.join(rr[:head_n]),r'\\'.join(rr[head_n:])
    h=''.join(linha(r,'th') for r in split_rows(H)); b=''.join(linha(r,'td') for r in split_rows(B))
    return f'<div class="tab {cls}"><table><thead>{h}</thead><tbody>{b}</tbody></table></div>'

def longtable(g,c):
    g=re.sub(r'\\begin\{tabular\}(?:\[[a-z]\])?\{(?:[^{}]|\{[^{}]*\})*\}(.*?)\\end\{tabular\}',lambda m:'{'+re.sub(r'\\\\(\[[^\]]*\])?',r'\\newline ',m[1])+'}',g,flags=re.S)
    i=g.index(r'\begin{longtable}')+len(r'\begin{longtable}'); spec,i=arg(g,i); body=g[i:g.index(r'\end{longtable}')]
    p,rest=body.split(r'\endfirsthead'); _,rest=rest.split(r'\endhead'); foot,rows=rest.split(r'\endlastfoot'); foot=foot.split(r'\endfoot')[1]
    k=p.index(r'\caption'); cap,j=arg(p,k+8); hd=p[j:]; hd=re.sub(r'^\\\\(\[[^\]]*\])?','',hd.strip())
    lab=re.search(r'\\label\{([^}]*)\}',cap); lab=lab and lab.group(1); cap=re.sub(r'\\label\{[^}]*\}','',cap)
    L=c.labels.get(lab); num=L[0] if L else ''
    hd=hd.replace(r'\hline',''); H=split_rows(hd); H=[x for x in H if x.strip()]
    corpo=r' \\ '.join(H)+r' \midrule '+rows.replace(r'\hline','')
    m=re.search(r'\\multicolumn',foot); _,j=arg(foot,m.end());_,j=arg(foot,j);nt,j=arg(foot,j)
    nt=inline(nt,c); nt=re.sub(r'^\s*','',nt)
    f=re.match(r'(Fonte: .*?\.)\s*(Nota: .*)?$',nt,re.S)
    leg=''
    if f and f.group(2): leg=f'<span>{f.group(2)}</span><span>{f.group(1)}</span>'
    else: leg=f'<span>{nt}</span>'
    return f'<figure class="tabf" id="{c.idde(lab)}"><div class="figh"><strong>{num}</strong> {inline(cap,c).strip().rstrip(".")}</div>{tabela(spec,corpo,c)}<figcaption>{leg}</figcaption></figure>'

ENV=r'\\begin\{(equation|align\*?|center|tabular|longtable|figure|exemplo|caixa|enumerate|itemize|tikzpicture|lstlisting|tcolorbox)\}'
def fimenv(t,i,nome):
    d=0
    for m in re.finditer(r'\\(begin|end)\{'+re.escape(nome)+r'\}',t[i:]):
        d+=1 if m.group(1)=='begin' else -1
        if d==0: return i+m.start(),i+m.end()
    raise ValueError(nome)
def blocos(t,c):
    out=[];buf='';i=0;n=len(t)
    def flush():
        nonlocal buf
        for p in re.split(r'\n\s*\n',buf):
            q=p.strip()
            if not q: continue
            if re.fullmatch(r'(\\(clearpage|medskip|smallskip|noindent|par|vspace\{[^}]*\}|small|null)\s*)+',q): continue
            h=inline(re.sub(r'\s*\n\s*',' ',q),c).strip()
            if h: out.append(('<p class="cont">' if q.startswith(r'\noindent') else '<p>')+h+'</p>')
        buf=''
    while i<n:
        if t[i]=='$':
            j=i+1
            while t[j]!='$' or t[j-1]=='\\': j+=1
            buf+=t[i:j+1];i=j+1;continue
        if t[i]=='{':
            a,k=arg(t,i)
            if r'\begin{longtable}' not in a: buf+=t[i:k];i=k;continue
        elif t[i]!='\\': buf+=t[i];i+=1;continue
        if t[i]=='{':
            a,i=arg(t,i);flush();out.append(longtable(a,c));continue
        if t.startswith(r'\[',i):
            j=t.index(r'\]',i);flush();out.append(math(t[i+2:j],True));i=j+2;continue
        m=re.match(ENV,t[i:])
        if m:
            nm=m.group(1);a,b=fimenv(t,i,nm);corpo=t[i+m.end():a];flush();i=b
            if nm=='equation':
                l=re.search(r'\\label\{([^}]*)\}',corpo);corpo=re.sub(r'\\label\{[^}]*\}','',corpo)
                c.neq+=1;num=f'{c.cap}.{c.neq}'
                if l: num=c.labels[l.group(1)][0] if c.modo=='mono' else num
                out.append(math(corpo,True,num,c.idde(l.group(1)) if l else None))
            elif nm in('align*','align'):
                ls=re.findall(r'\\label\{([^}]*)\}',corpo)
                if nm=='align':
                    rr=split_rows(corpo)
                    for r in rr:
                        l=re.search(r'\\label\{([^}]*)\}',r);r=re.sub(r'\\label\{[^}]*\}','',r).replace('&','');c.neq+=1
                        out.append(math(r,True,f'{c.cap}.{c.neq}',c.idde(l.group(1)) if l else None))
                else: out.append(math(r'\begin{aligned}'+corpo+r'\end{aligned}',True))
            elif nm=='center': out.append(blocos(re.sub(r'^\s*\\(small|footnotesize)\s*','',corpo),c))
            elif nm=='tabular':
                _,k=opt(corpo,0);spec,k=arg(corpo,k);out.append(tabela(spec,corpo[k:],c))
            elif nm=='longtable': raise ValueError('longtable solta')
            elif nm=='exemplo':
                tt,k=arg(corpo,0);c.nex+=1;out.append(f'<aside class="ex"><p class="ext">Exemplo {c.cap}.{c.nex}. {inline(tt,c).strip().rstrip(".")}</p>{blocos(corpo[k:],c)}</aside>')
            elif nm in('caixa','tcolorbox'):
                _,k=opt(corpo,0);out.append(f'<aside class="cx">{blocos(corpo[k:],c)}</aside>')
            elif nm in('enumerate','itemize'):
                its=re.split(r'\\item\b',corpo)[1:];tg='ol' if nm=='enumerate' else 'ul'
                out.append(f'<{tg}>'+''.join('<li>'+re.sub(r'^<p[^>]*>|</p>$','',blocos(x,c)) +'</li>' for x in its)+f'</{tg}>')
            elif nm=='lstlisting':
                _,k=opt(corpo,0);out.append('<pre><code>'+html.escape(corpo[k:].strip('\n'))+'</code></pre>')
            elif nm=='tikzpicture': out.append('<figure class="fig"><img src="assets/figuras/concentracao.svg" alt="Concentração de patógenos em função do déficit hídrico, com inclinação crescente"></figure>')
            elif nm=='figure':
                k=corpo.index(r'\captiontop');l,k=arg(corpo,k+len(r'\captiontop'));cap,k=arg(corpo,k)
                g=re.search(r'\\includegraphics(?:\[[^\]]*\])?\{([^}]*)\}',corpo).group(1);k=corpo.index(r'\fonte',k);f,_=arg(corpo,k+6)
                out.append(c.figura(l,inline(cap,c),g,inline(f,c)))
            continue
        m=re.match(r'\\(subsection|section|banca|origem|ler|nota|grafico|quest|sol|chapter|aula|label|input)(\*?)(?=[\{\[])',t[i:])
        if m:
            nm=m.group(1);i+=m.end()
            if nm=='label':
                a,i=arg(t,i);buf+=f'\\label{{{a}}}';continue
            flush();a,i=arg(t,i)
            if nm in('subsection','section'): out.append(f'<h3>{inline(a,c)}</h3>')
            elif nm=='banca': b,i=arg(t,i);out.append(f'<aside class="perg"><p class="ext">{inline(a,c)}</p>{blocos(b,c)}</aside>')
            elif nm=='origem': out.append(f'<p class="orig"><em>Na monografia.</em> {inline(a,c)}</p>')
            elif nm=='ler': out.append(f'<p class="orig lit"><em>Na literatura.</em> {inline(a,c)}</p>')
            elif nm=='nota': out.append(f'<p class="orig">{inline(a,c)}</p>')
            elif nm=='grafico':
                f,i=arg(t,i);l,i=arg(t,i);out.append(c.grafico(f,inline(l,c)))
            elif nm=='quest': b,i=arg(t,i);out.append(f'<div class="q"><p><strong>Questão {inline(a,c)}.</strong> {re.sub("^<p[^>]*>","",blocos(b,c),1)}</div>')
            elif nm=='sol': b,i=arg(t,i);out.append(f'<details class="sol"><summary>Resolução {inline(a,c)}</summary><div>{blocos(b,c)}</div></details>')
            continue
        # comando comum: copiar até o próximo ponto seguro
        if t[i:i+2]=='\\\\' or not re.match(r'\\[A-Za-z]',t[i:]): buf+=t[i:i+2];i+=2;continue
        m=re.match(r'\\[A-Za-z]+\*?',t[i:]);buf+=m.group(0);i+=m.end()
    flush();return '\n'.join(out)
