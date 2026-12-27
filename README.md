# Seca e internações na Amazônia Legal

Este repositório reúne a monografia *Seca, abastecimento de água e internações por doenças infecciosas intestinais na Amazônia Legal*, um guia de estudo, as fichas da literatura e os códigos. O conteúdo pode ser lido em **https://ocaiocoutinho.github.io/seca-saude-amazonia/**.

| Pasta | Conteúdo |
|---|---|
| `monografia` | Fontes em LaTeX da versão de 26 de dezembro de 2026 |
| `guia` | Fontes em LaTeX do guia de estudo |
| `codigos` | Coleta, montagem do painel, figuras e estimações |
| `dados` | Descrição das bases e dicionário do painel |
| `site` | Programas que convertem as fontes em páginas |
| `docs` | Site publicado, com os PDFs, o painel final em `docs/dados` e os programas em `docs/codigos` |

## Dados e reprodução

O painel final, em Stata e em CSV, está em https://ocaiocoutinho.github.io/seca-saude-amazonia/dados.html. Os programas em `codigos/6_modelos` o baixam automaticamente quando ele não está no computador, de modo que as estimações podem ser reproduzidas a partir de um único arquivo.

## Marcação de trechos

Nas páginas da monografia e do material de apoio, qualquer visitante pode marcar trechos em quatro cores e anotar. As marcações ficam guardadas no navegador e não alteram o site. O conteúdo é modificado somente pelas fontes, como descrito a seguir.

## Atualização a partir das fontes

Quando a monografia ou o guia mudar em LaTeX, as páginas são refeitas com

```
python3 site/fichas_pdf.py
python3 site/build.py
```

O primeiro programa atualiza o capítulo de obras do guia em PDF e o segundo gera as páginas em `docs`. A numeração das seções, tabelas e figuras é lida de `monografia/main.aux`, produzido na compilação da monografia. É necessário apenas o Python 3, sem pacotes adicionais. A pasta `docs/codigos` é refeita a partir de `codigos` nesse processo.

## Componentes de terceiros

As fórmulas utilizam o KaTeX (licença MIT) e a limpeza do conteúdo marcado, o DOMPurify (Apache 2.0 e MPL 2.0). A fonte Inter possui licença SIL Open Font.
