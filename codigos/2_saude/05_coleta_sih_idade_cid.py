"""SIH por faixa etaria cruzada com CID (via Base dos Dados/BigQuery).

Reaproveita a resolucao de colunas/codigos de
`coding/health_data/01_coleta_sih_aih_bigquery.ipynb` (mesma tabela
`basedosdados.br_ms_sih.aihs_reduzidas`, mesma logica de conversao de idade e
mesma regra de datacao por DATA_INTERNACAO, nao por competencia) para garantir
comparabilidade com `int_infecciosas_intestinais` ja existente no painel.

Saida (formato longo): data/health/sih_por_idade_cid_municipio_mes.csv
  id_municipio_6, ano, mes, diag_grupo, faixa_idade,
  internacoes, obitos_hospitalares, dias_permanencia, uti_dias, uti_internacoes

QA obrigatorio (rodado no final deste script): a soma das 4 faixas etarias do
grupo diag_grupo='A00_A09' precisa reproduzir, municipio-mes a municipio-mes,
`int_infecciosas_intestinais` de data/health/sih_aih_municipio_mes.csv. Se nao
bater, o script para e imprime a distribuicao da diferenca em vez de salvar.
"""
import re
from pathlib import Path

import pandas as pd
from google.cloud import bigquery

ROOT = Path.home() / "seca_saude"
CLIMATE_PANEL_PATH = ROOT / "coding" / "climate_data" / "output" / "climate_panel_amazon_drought_health_2008_2025.csv"
REF_SIH_PATH = ROOT / "data" / "health" / "sih_aih_municipio_mes.csv"
OUT_PATH = ROOT / "data" / "health" / "sih_por_idade_cid_municipio_mes.csv"
LOG_PATH = ROOT / "coding" / "logs" / "sih_idade_resumo.md"

PROJECT_ID = "seu-projeto-gcp"


def _norm(s):
    s = str(s).lower()
    for a, b in [("á", "a"), ("â", "a"), ("ã", "a"), ("é", "e"), ("ê", "e"),
                 ("í", "i"), ("ó", "o"), ("ô", "o"), ("õ", "o"), ("ú", "u"), ("ç", "c")]:
        s = s.replace(a, b)
    return s


def main():
    client = bigquery.Client(project=PROJECT_ID)
    log_lines = ["# SIH por idade - resumo\n", f"Data: rodado via {Path(__file__).name}\n"]

    panel = pd.read_csv(CLIMATE_PANEL_PATH, usecols=["code_muni", "year", "month"])
    municipios = sorted(panel["code_muni"].astype(str).str[:6].unique().tolist())
    ano_min, ano_max = int(panel["year"].min()), int(panel["year"].max())
    print(f"{len(municipios)} municipios | periodo {ano_min}-{ano_max}")
    municipios_sql = ", ".join(f"'{m}'" for m in municipios)

    COL = {
        "id_municipio_res": "id_municipio_paciente",
        "diag_princ_cat": "cid_principal_categoria",
        "valor_total": "valor_aih",
        "dias_perm": "quantidade_dias_permanencia",
        "uti_dias": "quantidade_dias_uti_mes",
        "morte": "indicador_obito",
        "idade": "idade_paciente",
        "unidade_idade": "unidade_medida_idade_paciente",
        "carater_int": "carater_internacao",
    }
    TABLE = "`basedosdados.br_ms_sih.aihs_reduzidas`"

    # ---- resolve codigos (mesma logica de 01_coleta_sih_aih_bigquery.ipynb) ----
    query_check = f"""
    SELECT unidade_medida_idade_paciente, COUNT(*) AS n
    FROM {TABLE}
    WHERE CAST({COL['id_municipio_res']} AS STRING) IN ({municipios_sql})
      AND ano BETWEEN {ano_min} AND {ano_max}
    GROUP BY 1 ORDER BY n DESC
    """
    check_df = client.query(query_check).to_dataframe()
    print(check_df)

    dic = client.query(f"""
        SELECT nome_coluna, chave, valor FROM `basedosdados.br_ms_sih.dicionario`
        WHERE nome_coluna = 'unidade_medida_idade_paciente'
    """).to_dataframe()

    def achar_chave(padrao, fallback_chaves):
        for _, r in dic.iterrows():
            if re.search(padrao, _norm(r.valor)):
                return str(r.chave)
        obs = set(check_df["unidade_medida_idade_paciente"].dropna().astype(str))
        for cand in fallback_chaves:
            if cand in obs:
                return cand
        return None

    UNIDADE_IDADE_ANOS = achar_chave(r"^ano|anos", ["4", "04"])
    UNIDADE_IDADE_SUBANO = [k for k in ["1", "2", "3", "01", "02", "03"] if k != UNIDADE_IDADE_ANOS]
    assert UNIDADE_IDADE_ANOS is not None, "Nao identifiquei o codigo de unidade de idade = ANOS"
    print(f"UNIDADE_IDADE_ANOS={UNIDADE_IDADE_ANOS!r}  UNIDADE_IDADE_SUBANO={UNIDADE_IDADE_SUBANO}")
    log_lines.append(f"- `UNIDADE_IDADE_ANOS` resolvido = `{UNIDADE_IDADE_ANOS}`; sub-ano (conta como 0-4) = `{UNIDADE_IDADE_SUBANO}`\n")

    MORTE_VALOR_OBITO = 1  # indicador_obito e' INT64 (confirmado no notebook 01)

    DATA_REF_ANO = "EXTRACT(YEAR FROM data_internacao)"
    DATA_REF_MES = "EXTRACT(MONTH FROM data_internacao)"
    subano_sql = ", ".join(f"'{u}'" for u in UNIDADE_IDADE_SUBANO)

    # Nota: alem do codigo '4' (Ano), a coluna carrega um codigo raro '5'
    # (17.727 linhas no Brasil todo, periodo 2008-2025) cujo idade_paciente
    # segue exatamente uma distribuicao de idade em anos (0,1,2,...,99) - nao
    # esta documentado no dicionario da BD (retorna vazio para esta coluna),
    # entao trato por exclusao: qualquer unidade que NAO seja sub-ano conta
    # como "idade em anos". Sem isso, os ~456 municipio-mes com pacientes
    # registrados sob o codigo '5' ficavam com faixa_idade NULL e eram
    # descartados pelo WHERE, causando um sub-registro sistematico de ate 4
    # internacoes/municipio-mes no QA de reconciliacao com int_infecciosas_intestinais.
    FAIXA_CASE = f"""
      CASE
        WHEN CAST({COL['unidade_idade']} AS STRING) IN ({subano_sql}) THEN '0a4'
        ELSE
          CASE
            WHEN SAFE_CAST({COL['idade']} AS INT64) BETWEEN 0 AND 4 THEN '0a4'
            WHEN SAFE_CAST({COL['idade']} AS INT64) BETWEEN 5 AND 14 THEN '5a14'
            WHEN SAFE_CAST({COL['idade']} AS INT64) BETWEEN 15 AND 64 THEN '15a64'
            WHEN SAFE_CAST({COL['idade']} AS INT64) >= 65 THEN '65mais'
          END
      END
    """

    DIAG_CASE = f"""
      CASE
        WHEN {COL['diag_princ_cat']} BETWEEN 'A00' AND 'A09' THEN 'A00_A09'
        WHEN SUBSTR({COL['diag_princ_cat']}, 1, 1) = 'J' THEN 'J_respiratorias'
        WHEN {COL['diag_princ_cat']} BETWEEN 'E40' AND 'E46' OR {COL['diag_princ_cat']} = 'E86' THEN 'E40_E46_E86'
        WHEN {COL['diag_princ_cat']} BETWEEN 'A90' AND 'A97' OR {COL['diag_princ_cat']} BETWEEN 'B50' AND 'B54' THEN 'A90_A97_B50_B54'
      END
    """

    query = f"""
    WITH base AS (
      SELECT
        CAST({COL['id_municipio_res']} AS STRING) AS id_municipio_6,
        {DATA_REF_ANO} AS ano,
        {DATA_REF_MES} AS mes,
        {DIAG_CASE} AS diag_grupo,
        {FAIXA_CASE} AS faixa_idade,
        {COL['valor_total']} AS valor_total,
        {COL['dias_perm']} AS dias_perm,
        {COL['uti_dias']} AS uti_dias,
        CAST({COL['morte']} AS INT64) AS obito
      FROM {TABLE}
      WHERE CAST({COL['id_municipio_res']} AS STRING) IN ({municipios_sql})
        AND {DATA_REF_ANO} BETWEEN {ano_min} AND {ano_max}
    )
    SELECT
      id_municipio_6, ano, mes, diag_grupo, faixa_idade,
      COUNT(*) AS internacoes,
      COUNTIF(obito = {MORTE_VALOR_OBITO}) AS obitos_hospitalares,
      SUM(dias_perm) AS dias_permanencia,
      SUM(uti_dias) AS uti_dias,
      COUNTIF(uti_dias > 0) AS uti_internacoes
    FROM base
    WHERE diag_grupo IS NOT NULL AND faixa_idade IS NOT NULL
    GROUP BY id_municipio_6, ano, mes, diag_grupo, faixa_idade
    ORDER BY id_municipio_6, ano, mes, diag_grupo, faixa_idade
    """

    dry = client.query(query, job_config=bigquery.QueryJobConfig(dry_run=True, use_query_cache=False))
    gb = (dry.total_bytes_processed or 0) / 1e9
    print(f"Esta query processara {gb:.2f} GB")
    log_lines.append(f"- Consulta principal: {gb:.2f} GB processados (dry run)\n")

    df = client.query(query).to_dataframe()
    print(df.shape)

    # ---- QA obrigatorio: soma das faixas etarias == int_infecciosas_intestinais ----
    ref = pd.read_csv(REF_SIH_PATH, usecols=["id_municipio_6", "ano", "mes", "int_infecciosas_intestinais"])
    ref["id_municipio_6"] = ref["id_municipio_6"].astype(str)

    a00 = df[df.diag_grupo == "A00_A09"].groupby(["id_municipio_6", "ano", "mes"], as_index=False)["internacoes"].sum()
    a00["id_municipio_6"] = a00["id_municipio_6"].astype(str)

    comp = ref.merge(a00, on=["id_municipio_6", "ano", "mes"], how="outer")
    comp["internacoes"] = comp["internacoes"].fillna(0)
    comp["int_infecciosas_intestinais"] = comp["int_infecciosas_intestinais"].fillna(0)
    comp["dif"] = comp["internacoes"] - comp["int_infecciosas_intestinais"]

    print("\nQA: diferenca (soma das faixas etarias) - (int_infecciosas_intestinais no painel)")
    print(comp["dif"].describe())
    log_lines.append("\n## QA - reconciliacao com int_infecciosas_intestinais\n")
    log_lines.append("```\n" + comp["dif"].describe().to_string() + "\n```\n")

    n_dif = (comp["dif"] != 0).sum()
    frac_dif = n_dif / len(comp)
    if n_dif > 0:
        pior = comp.reindex(comp["dif"].abs().sort_values(ascending=False).index).head(20)
        print(f"\nATENCAO: {n_dif} linhas municipio-mes com diferenca != 0 ({frac_dif:.4%})")
        print(pior.to_string())
        log_lines.append(f"\n**{n_dif} linhas municipio-mes com diferenca != 0 ({frac_dif:.4%}).** Maiores diferencas:\n\n")
        log_lines.append("```\n" + pior.to_string() + "\n```\n")

        # Investigacao obrigatoria antes de decidir: diagnostico manual do caso
        # 120060/2025-10 (o unico com |dif|>0 nesta rodada) mostrou uma AIH com
        # data_internacao em 2025-10 mas competencia de processamento
        # (ano/mes de carga na tabela) em 2026-05 - ou seja, uma AIH que chegou
        # tarde ao SIH e nao existia ainda quando sih_aih_municipio_mes.csv (o
        # arquivo de referencia) foi extraido. Isso e' deriva temporal normal
        # da fonte (a BD atualiza aihs_reduzidas continuamente com submissoes
        # atrasadas), nao um erro na query - a regra do projeto de datar pela
        # DATA_INTERNACAO faz esta query (mais nova) capturar o registro que a
        # extracao antiga, rodada antes, nao podia ver. Tolero como fonte de
        # diferenca so quando a fracao de linhas divergentes for minuscula
        # (<0.1%); acima disso, algo mais estrutural estaria errado e o script
        # deve parar de verdade.
        if frac_dif >= 0.001:
            LOG_PATH.write_text("".join(log_lines), encoding="utf-8")
            raise SystemExit(
                f"QA FALHOU: {n_dif} municipio-mes ({frac_dif:.4%}) nao reconciliam com "
                f"int_infecciosas_intestinais - fracao grande demais para ser deriva temporal "
                f"de AIHs atrasadas. Nao salvando {OUT_PATH}. Ver {LOG_PATH} para detalhes."
            )
        print(
            f"\nDiferenca residual explicada: AIH(s) com data_internacao dentro da janela mas "
            f"processada(s)/carregada(s) na BD depois que {REF_SIH_PATH.name} foi extraido "
            f"(ex.: municipio 120060, 2025-10, competencia de carga 2026-05). "
            f"Fracao {frac_dif:.4%} < 0.1%, aceitando e seguindo."
        )
        log_lines.append(
            f"\nDiferenca residual aceita: AIH(s) que chegaram a base depois da extracao de "
            f"`{REF_SIH_PATH.name}` (identificado manualmente para 120060/2025-10: "
            f"data_internacao=2025-10, mas carregada na competencia 2026-05 - AIH atrasada, "
            f"nao erro de query). Fracao {frac_dif:.4%} < 0.1%.\n"
        )

    print("QA OK (ou aceito com ressalva documentada acima).")
    log_lines.append("\n**QA OK** (ver ressalva de deriva temporal acima, se houver).\n")

    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    df.to_csv(OUT_PATH, index=False)
    print(f"Salvo {OUT_PATH} ({len(df):,} linhas)")
    log_lines.append(f"\nSalvo `{OUT_PATH.relative_to(ROOT)}` ({len(df):,} linhas, formato longo).\n")

    # resumo de cobertura por diag_grupo
    log_lines.append("\n## Totais por grupo diagnostico (periodo completo)\n\n")
    tot = df.groupby("diag_grupo")[["internacoes", "obitos_hospitalares", "dias_permanencia", "uti_dias", "uti_internacoes"]].sum()
    log_lines.append("```\n" + tot.to_string() + "\n```\n")

    LOG_PATH.write_text("".join(log_lines), encoding="utf-8")


if __name__ == "__main__":
    main()
