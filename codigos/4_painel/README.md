# 07_novos_dados — cinco blocos acrescentados ao painel

Cada script grava um CSV em `data/controls/` com chave `id_municipio_6`
(mensal: `+ ano, mes`). O `06_merge_painel.py` junta tudo ao painel e grava
`data/painel/painel_final_v2.{csv,dta}`. **O `painel_final` original não é
sobrescrito.**

## Ordem de execução

```
00_centroides_e_areas.py      (geoenv)   -> centroides_municipio.csv
01_climatologia_pre2008.py    (anaconda) -> climatologia_pre2008.csv
02a_baixa_focos.py            (anaconda) -> raw_moderadores/focos_individuais_2008_2025.parquet
02b_agrega_queimadas.py       (geoenv)   -> queimadas_municipio_mes.csv
03_cnes_leitos_esf.py         (anaconda) -> cnes_oferta_municipio_mes.csv
04_territorios.py             (geoenv)   -> territorios_municipio.csv
05_transferencias.py          (anaconda) -> transferencias_municipio_mes.csv
05b_sih_valor_por_causa.py    (anaconda) -> sih_valor_por_causa_municipio_mes.csv
06_merge_painel.py            (anaconda) -> painel_final_v2.{csv,dta}
```

O 01 precisa rodar antes de todos: os demais leem dele a lista canônica dos
760 municípios. O 02b depende do 00 (centróides) e do 02a (focos).

## Dois ambientes Python — por quê

O anaconda base tem `numpy 1.26.4`, mas o `shapely` instalado nele foi
compilado contra `numpy 2.x`. Resultado: `shapely`, `geopandas`, `rasterio` e
`scipy.spatial` levantam `ImportError: numpy._core.multiarray failed to
import`. Isso **não** foi consertado no anaconda para não quebrar os notebooks
existentes, que dependem do numpy 1.26.

Os scripts geográficos rodam num venv isolado:

```bash
python -m venv geoenv
geoenv/Scripts/python -m pip install geopandas pyogrio shapely pandas numpy openpyxl pyarrow rasterio scipy
```

Os scripts marcados `(anaconda)` rodam com o Python do Anaconda
e só usam pandas / pyarrow / google-cloud-bigquery.

## Fontes e o que precisou de conserto

| bloco | fonte | problema encontrado |
|---|---|---|
| climatologia | `climate_panel_FULL_1981_2025.parquet` (TerraClimate) | nenhum — 1981-2007 completo, 324 meses/município |
| queimadas | Base dos Dados `br_inpe_queimadas.microdados` (2008-2024) + dataserver INPE `Brasil_sat_ref` (2025) | ver abaixo |
| CNES | Base dos Dados `br_ms_cnes.{leito,equipe,estabelecimento}` | `leito.id_municipio` nulo em 75% de 2024 e 100% de 2025 |
| territórios | FUNAI `tis_poligonais` + INCRA `Áreas de Quilombolas` | 2 geometrias de TI e 1 de quilombola inválidas |
| transferências | portal de transparência: CadÚnico, PBF, Auxílio Brasil | três arquivos, uma série só |
| gasto por causa | Base dos Dados `br_ms_sih.aihs_reduzidas` | 2008 truncado (ver abaixo) |

### Gasto por causa — a validação que dá sentido ao arquivo

Os filtros de CID são cópia literal de `01_coleta_sih_aih_bigquery.ipynb`. Se
divergissem em um único código, `valor_infec_intest` não seria o gasto das
mesmas internações que `int_infecciosas_intestinais` conta, e a razão entre os
dois — custo médio por internação — não significaria nada.

O script re-extrai as **contagens** e exige igualdade exata com o arquivo que já
alimenta o painel. Resultado: divergência `0.00e+00` em todos os sete grupos,
mais `internacoes_total` (26.295.739) e `valor_total_aih` (R$ 24.639.392.994).

Sufixos curtos (`infec_intest`, `respirat`, `eletivas`, `ext`) porque
`valor_real_infecciosas_intestinais_r` passaria dos 32 caracteres do Stata.

### Queimadas — três armadilhas

1. **Regime de satélites muda em 2023.** Até 2022 a coluna `satelite` da Base
   dos Dados é `NULL` e o volume corresponde à série do *satélite de
   referência* do INPE. A partir de 2023 a tabela passa a trazer todos os
   satélites: 4,7 milhões de linhas em 2023 contra 200 mil em 2022. Sem filtrar
   `AQUA_M-T` haveria um salto de nível de 20x exatamente no El Niño de 2023-24.
   *Validação:* com o filtro, 2024 dá 253.223 focos contra 253.201 do arquivo
   que o próprio INPE publica como série de referência — razão 1,000.

2. **2025 e 2026 estão corrompidos na Base dos Dados.** As colunas saíram
   desalinhadas: `bioma` contém nome de satélite (`METOP-C`), `satelite` contém
   códigos numéricos e `id_municipio` é nulo em 98% das linhas. 2025 vem do
   arquivo anual do dataserver do INPE, que já é filtrado pelo satélite de
   referência mas só traz o *nome* do município — o código é atribuído por
   sobreposição espacial no 02b.

3. **Foco próprio não é exposição a fumaça.** A pluma viaja centenas de km. Por
   isso o 02b produz, além de `focos_mun`, contagens em raios de 50/100/250 km
   e o índice `fumaca_idw250` (soma de `exp(-d/50km)` sobre os focos até
   250 km) em torno do **centróide ponderado por população**. A correlação
   entre `focos_mun` e `fumaca_idw250` é **0,44** — as duas medidas não são
   substitutas.

   O centróide populacional (grade WorldPop 2015 de 1 km, a mesma que pondera
   as variáveis `_pw` do painel climático) importa muito aqui: em Altamira ele
   fica a **321 km** do centróide de área.

## Resultado do S12: a normal climatológica **não** absorve o gradiente do S11

Esta era a hipótese que motivou o bloco 1 — que renda, rede de água e área de
água prevêem a seca futura *porque* são proxies de "quão seco o lugar
normalmente é". O teste está no `06_merge_painel.py` (checagem S12): correlação
de cada moderador com a exposição futura (SPEI-6 médio de 2023 em diante),
bruta e parcial, dando fora o efeito de `z_secura_base`.

| moderador | corr. bruta | corr. parcial |
|---|---:|---:|
| `log_pib_pc_pre2008` | −0,245 | −0,274 |
| `pct_agua_rede` | −0,397 | −0,342 |
| `pct_area_agua` | +0,312 | +0,227 |
| `pct_floresta` | −0,104 | −0,172 |
| `pct_area_ti` | +0,046 | −0,071 |

As correlações parciais praticamente não encolhem — a de renda até cresce em
módulo. A secura climatológica **é** ela própria preditora da exposição futura
(−0,370), mas de forma largamente **ortogonal** aos outros moderadores, não a
montante deles.

Consequência prática: interagir o `spei_bin` com `z_secura_base` acrescenta uma
dimensão de heterogeneidade legítima, mas **não** resolve sozinho o problema
apontado no S11. A confusão entre renda/infraestrutura e exposição continua
tendo que ser tratada diretamente — controle explícito, interação própria, ou
recorte de amostra.

(Os sinais da tabela diferem dos do S11 original porque ali a exposição era
medida pela intensidade da seca e aqui pelo SPEI médio, em que valor mais
negativo = mais seco. A leitura substantiva é a mesma: lugares mais ricos e mais
servidos de água são sistematicamente mais secos.)

## DEFEITO ENCONTRADO: 2008 no SIH é um artefato de truncamento

A tabela `br_ms_sih.aihs_reduzidas` da Base dos Dados **não tem nenhuma linha de
competência 2008** — começa em 2009. As internações que o painel atribui a 2008
são AIHs de competência 2009 cuja `data_internacao` caiu em 2008: apenas as de
faturamento tardio.

| | 2008 | mediana dos demais anos |
|---|---:|---:|
| internações | 115.283 | ~1.520.000 |
| diarreia, jan–jul | 0 | ~2.700/mês |

O relatório de QA registrou a janela como "2008m1 a 2025m12" porque *linhas*
existem — o teste de janela vê presença, não nível. E não é subamostra
aleatória: o atraso de faturamento correlaciona com gravidade e tempo de
permanência, então 2008 tem um mix de casos distinto de todos os outros anos.

Afeta **todos** os desfechos do SIH já no painel, não só o gasto por causa. A
coluna `sih_cobertura_parcial` marca essas linhas; a tabela T8 do do-file traz a
linha "Sem 2008". Verificado: o coeficiente principal vai de **1,567 para 1,535**
ao excluir 2008 — o defeito não puxa o resultado, mas 2008 deve sair da amostra.

## Limitações que precisam ir para o texto

- **Equipes ribeirinhas/fluviais só existem até 2019.** Em 2020-21 o Ministério
  da Saúde recodificou `tipo_equipe` e o novo código 70 absorveu ESF comum,
  ribeirinha e fluvial. A série cai de 191 equipes (2019) para 0 (2024): é
  mudança de cadastro, não desmonte de serviço. A variável mensal fica restrita
  a 2008-2019; `teve_esf_ribeirinha_ate2019` é a versão invariante no tempo.
- **FRP (potência radiativa) só existe de 2023 em diante.** Cobre o El Niño
  focal, mas não permite comparação com 2015-16.
- **Terras indígenas são um retrato do estoque atual.** O shapefile da FUNAI
  traz a fase (Regularizada, Declarada, …) mas não a data em que cada TI a
  atingiu. `pct_area_ti_consolidada` (só Homologada + Regularizada) é a versão
  a usar quando a pré-determinação importa.
- **Transferências não cobrem o painel todo.** CadÚnico começa em 2012m8 (75%
  do painel), transferência em 2013m12 (67%). Cobre os El Niños de 2015-16 e
  2023-24, mas **não** a seca de 2010.
- **PBF e Auxílio Brasil não são o mesmo programa.** O degrau de nível na
  emenda (nov/2021 e mar/2023) é real. `regime_transferencia` marca qual
  programa vale em cada mês.
- **Territórios quilombolas são pequenos em área** na Amazônia Legal (dezenas a
  milhares de hectares, contra milhões numa TI). Servem como marcador de
  presença de comunidade tradicional, não como medida de área protegida.

## Custo no BigQuery

Todas as consultas somadas processam ~1,5 GB — bem dentro da cota gratuita de
1 TB/mês. O `02a` guarda cache em `raw_moderadores/_focos_bq_2008_2024.parquet`
e não reconsulta se o arquivo existir.
