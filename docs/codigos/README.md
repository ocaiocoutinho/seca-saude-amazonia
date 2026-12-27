# Códigos

As pastas seguem a ordem de execução. Para reproduzir as estimações, basta a pasta `6_modelos`. Os programas em Stata procuram o painel em `seca_saude`, no diretório corrente, e o baixam de https://ocaiocoutinho.github.io/seca-saude-amazonia/dados.html quando ele não está no computador. Os programas de coleta, em Python, utilizam `~/seca_saude`, e o projeto de faturamento do BigQuery aparece como `seu-projeto-gcp`.

| Pasta | Conteúdo |
|---|---|
| `1_clima` | Coleta do TerraClimate e cálculo do SPEI por município, ponderado pela população |
| `2_saude` | Internações do SIH/SUS, casos do SINAN, óbitos do SIM, estabelecimentos e internações por idade |
| `3_moderadores` | Floresta, distância a rios navegáveis, produto e saneamento |
| `4_painel` | Junção das fontes em um painel de município e mês |
| `5_descritivas` | Figuras e tabelas do capítulo 3 |
| `6_modelos` | Estimações em Stata |

## Estimações

O painel principal é `painel_final_v6.dta`, com 760 municípios e 204 meses, de 2009 a 2025. Ele é gerado por `construir_painel_v6.py`, que interpola a população entre os Censos.

| Arquivo | O que estima |
|---|---|
| `00_preparar.do` | Cria as pastas, baixa o painel e instala os pacotes. É chamado pelos demais |
| `TCC_modelos_v6_1_principal.do` | Efeito por faixa do SPEI-6, cauda seca, falsificação, robustez e valores-q |
| `TCC_modelos_v6_2_heterogeneidade.do` | Interações com água, floresta e características dos municípios |
| `TCC_modelos_v6_3_cota_mecanismo.do` | Cota dos rios e efeitos por fase do El Niño |
| `TCC_modelos_v6_4_dda_malaria.do` | Casos notificados de diarreia aguda |
| `TCC_modelos_v6_5_canais_antecipacao.do` | Canais, antecipações e componente inesperado da seca |
| `TCC_modelos_v6_6_populacao.do` | Séries alternativas de população |
| `TCC_modelos_v7_1_sus_qvalores.do` | Renda, planos privados, tercis e valores-q |
| `robustez_extra_v0812.do` | Efeitos fixos por bacia, margens e amostras adicionais |
| `dell_conley_v1412.do` | Painel anual, diferenças longas e erros de Conley |
| `robustez_dcdh_v1412.do` | Estimador de de Chaisemartin e D'Haultfœuille |

Os arquivos em Stata exigem, sobretudo, `reghdfe`, `ftools` e `ppmlhdfe`. Os nomes foram mantidos porque alguns programas leem os resultados de outros.
