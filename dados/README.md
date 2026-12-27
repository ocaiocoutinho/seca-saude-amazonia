# Dados

O painel final e os arquivos auxiliares estão em `docs/dados` e podem ser baixados em https://ocaiocoutinho.github.io/seca-saude-amazonia/dados.html.

| Arquivo | Conteúdo |
|---|---|
| `painel_final_v6.zip` | Painel em Stata, com 760 municípios, 204 meses e 140 variáveis |
| `painel_final_v6_csv.zip` | O mesmo painel em CSV |
| `dicionario_painel.csv` | Descrição, fonte e estatísticas de cada variável |
| `moderadores_sus_municipio.csv` | Renda domiciliar e cobertura de planos privados |
| `municipio_mesorregiao.csv` | Mesorregião de cada município |
| `centroides_municipio.csv` | Nome, área e centroides dos municípios |

O arquivo `dicionario.txt`, nesta pasta, contém as descrições utilizadas nos rótulos do painel.

As bases originais são públicas e não foram copiadas para o repositório em razão do tamanho. Os programas em `codigos` coletam cada uma delas e esperam a estrutura abaixo em `seca_saude`.

| Pasta | Conteúdo | Fonte |
|---|---|---|
| `data/input/health/sih` | Internações, óbitos hospitalares e gastos por município e mês, inclusive por faixa de idade | SIH/SUS, pela Base dos Dados |
| `data/input/health/sinan` | Casos de leptospirose e de outras doenças de notificação | SINAN, Ministério da Saúde |
| `data/input/heterogeneity/water` | Cota dos rios e abastecimento de água | ANA, IBGE, SNIS |
| `data/input/heterogeneity` | Renda, planos de saúde, floresta e distância a rios | IBGE, ANS, MapBiomas |
| `data/output/panel` | Painel final | Elaboração própria |

O clima vem do TerraClimate, em grade de cerca de 4 km. Os casos de diarreia aguda vêm do SIVEP-DDA, em base organizada por Raphael Saldanha (Fiocruz) sob licença CC BY 4.0 (DOI 10.5281/zenodo.20752238). Os artigos citados não estão no repositório porque são protegidos por direitos autorais.
