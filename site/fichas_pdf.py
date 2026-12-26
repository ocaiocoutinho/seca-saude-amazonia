#!/usr/bin/env python3
"""Gera guia/capitulos/13_obras.tex a partir das fichas das obras. Uso: python3 site/fichas_pdf.py"""
import json,re
import obras_dados as OD, build as B
o=json.loads((B.AQUI/'obras_base.json').read_text(encoding='utf-8'))
pc=lambda s:re.sub(r'(?<!\\)%',r'\\%',s)
L=[r'\aula{O que cada obra sustenta}\label{fontes}',r'As fichas reúnem a pergunta e o método de cada obra, os trechos originais que fundamentam a citação e o alcance da evidência. As obras identificadas como leitura de apoio não constam da bibliografia da monografia e complementam os fundamentos. Nos trechos, a indicação de página refere-se à posição no arquivo em PDF, salvo quando há outra referência.','']
sec={}
for sl,tt,num,s,pai in B.MS:
    for m in re.finditer(r'\\cite(?:online)?\{([^}]*)\}',s):
        for k in m[1].split(','):
            l=sec.setdefault(k.strip(),[])
            if num not in l: l.append(num)
for gi,g in enumerate(OD.G):
    L.append(r'\section{%s}'%g)
    for f,(k,gg,tipo,por,alc) in OD.O.items():
        if gg!=gi: continue
        x=o.get(f) or OD.N[f]
        L.append(r'\subsection*{%s}\label{%s}'%(x['rot'].replace(' / ','/'),f))
        L.append(r'\noindent{\small\emph{%s}\par}\smallskip'%pc(x['tit']))
        L.append(r'\noindent{\footnotesize %s%s\par}\smallskip'%(tipo,(r'. Citada %s %s'%('na seção' if len(sec[k])==1 else 'nas seções',', '.join(sec[k]))) if k else ''))
        if x.get('perg'): L.append(r'\noindent\textbf{%s}\par\nopagebreak\smallskip'%pc(x['perg']))
        L+= [pc(p)+'\n' for p in x.get('res',[])]
        L.append(r'\begin{caixa}\small\raggedright '+r'\par\smallskip '.join(r'{\footnotesize\bfseries %s}\quad “%s”'%(l,pc(q)) for l,q in x['q'])+r'\end{caixa}')
        L.append(r'\noindent\textbf{%s}\enspace %s\par\smallskip\noindent\textbf{Alcance}\enspace %s'%('Fundamento' if k else 'Relação com o tema',pc(por),pc(alc))+'\n')
        if x.get('url'): L.append(r'\noindent{\small\href{%s}{Abrir a fonte}\par}'%x['url'].replace('%','\\%').replace('#','\\#')+'\n')
(B.GUIA/'capitulos/13_obras.tex').write_text('\n'.join(L),encoding='utf-8')
