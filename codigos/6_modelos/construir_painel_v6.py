# -*- coding: utf-8 -*-
"""Constroi painel_final_v6 a partir de painel_final_v5.dta (TCC, 19/11/2026).
populacao  = serie interpolada no tempo (log-linear): ancoras de 2010 e de 2022 do painel v5 (Censos),
             crescimento constante em cada municipio entre elas (2009 por retroprojecao com a mesma taxa);
             de 2022 a 2024 interpolacao entre o valor de 2022 e a estimativa do IBGE de 2024;
             de 2024 a 2025, entre as estimativas de 2024 e 2025. Ancora em 1/jul de cada ano; mes = meio do mes.
populacao_ibge = serie anual original (preservada).
Todas as taxas por 100 mil (sufixo _r e _100k) sao recalculadas de contagem/populacao*1e5.
Excecao: valor_medio_infec_intest_r (valor por internacao, nao depende da populacao).
Premissa a confirmar: os valores de 2010 e de 2022 do painel sao as contagens dos Censos."""
import os
import numpy as np, pandas as pd
ROOT = os.path.join(os.path.expanduser("~"), "seca_saude", "data", "output", "panel")
df = pd.read_stata(ROOT + r"\dta\painel_final_v5.dta", convert_categoricals=False)
pop5 = df.populacao.astype(float)
d6 = df.copy(); d6["populacao_ibge"] = pop5
yy = d6.drop_duplicates(["id_municipio_6", "ano"]).pivot(index="id_municipio_6", columns="ano", values="populacao_ibge")
ids = d6.id_municipio_6; t = (d6.ano + (d6.mes - 0.5) / 12).values
a, b, c, e = [np.log(ids.map(yy[y]).values) for y in (2010, 2022, 2024, 2025)]
out = np.empty(len(t)); g = (b - a) / 12.0
m1 = t <= 2022.5;                    out[m1] = (a + g * (t - 2010.5))[m1]
m2 = (t > 2022.5) & (t <= 2024.5);   out[m2] = (b + (c - b) / 2.0 * (t - 2022.5))[m2]
m3 = t > 2024.5;                     out[m3] = (c + (e - c) * (t - 2024.5))[m3]
d6["populacao"] = np.exp(out)
for col in [c_ for c_ in df.columns if c_.endswith("_r") or c_.endswith("_100k")]:
    base = col[:-2] if col.endswith("_r") else col[:-5]
    if col == "valor_medio_infec_intest_r": continue
    if col == "dda_casos_sem_r":
        d6[col] = d6.dda_casos / d6.dda_semanas_info.replace(0, np.nan) / d6.populacao * 1e5
    elif col == "dda_menor5_r":
        d6[col] = d6.dda_casos_menor5 / d6.populacao * 1e5
    elif base in df.columns:
        d6[col] = d6[base].astype(float) / d6.populacao * 1e5
d6.to_stata(ROOT + r"\dta\painel_final_v6.dta", write_index=False, version=118)
d6.to_csv(ROOT + r"\painel_final_v6.csv", index=False)
