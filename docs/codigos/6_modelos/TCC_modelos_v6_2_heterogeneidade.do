*==============================================================================
* TCC - Seca do El Nino e internacoes na Amazonia Legal
* Estimacao v3: hipoteses novas
* [v6: populacao = serie interpolada entre os Censos 2010 e 2022; populacao_ibge = serie original; todas as taxas recalculadas]
* PAINEL v5: painel_final_v6.dta = v4 restrito a 2009-2025 (760 municipios x 204 meses = 155.040 obs.)
* mais as variaveis do SIVEP-DDA (dda_*) e do SIVEP-Malaria (mal_*). 2008 sai porque o SIH esta
* truncado ate nov/2008. Resultados em $root/data/output/model_results/v6.
*
* Arquivo NOVO. Nao substitui TCC_modelos_v2.do; reaproveita seus globals,
* a funcao escada e a definicao de amostra. Le painel_final_v4.dta se existir
* (fusao da cota do rio + SIA + SIH por idade), senao painel_final_v3.dta.
*
* Blocos (selecione com global RUN; padrao = todos)
*   D1  corrida de moderadores com 5 medidas de cobertura de agua
*   D2  restricao sobreidentificadora (efeito previsto a 100% de cobertura)
*   D3  carga poluente (CadUnico) como segundo moderador
*   D4  tripla diferenca com a variacao de cobertura entre censos
*   D5  sazonalidade municipio x mes
*   D6  estrutura de efeitos fixos e variacao residual
*   D7  defasagens, antecipacao, event study
*   D8  Poisson, ponderacao e margens
*   D9  desfechos que faltam
*   D10 ribeirinhos: diluicao x isolamento
*   D11 terra indigena sem tercis
*   D12 inferencia (q-values, MDE, cluster por bacia)
*   D13 custo e mortalidade (cluster bootstrap)
*   TE  tabelas/figuras adicionais (E)
*
* Pacotes: reghdfe estout ppmlhdfe did_multiplegt_dyn (obrigatorios);
* coefplot/rwolf2/boottest NAO sao usados (nao instalados). Figuras com twoway.
*==============================================================================

clear all
set more off
set linesize 200
version 17

*==============================================================================
* 1. CONFIGURACAO
*==============================================================================
* Painel e codigos: https://ocaiocoutinho.github.io/seca-saude-amazonia/dados.html
* Sem o painel no computador, o bloco abaixo baixa os arquivos do site para a pasta
* seca_saude, criada no diretorio corrente do Stata. Para usar outra pasta, defina
* antes: global root "C:/minha/pasta"
if `"$root"' == "" global root "`c(pwd)'/seca_saude"
capture confirm file "$root/data/output/panel/dta/painel_final_v6.dta"
if _rc {
    tempfile prep
    copy "https://ocaiocoutinho.github.io/seca-saude-amazonia/codigos/6_modelos/00_preparar.do" `"`prep'"', replace
    do `"`prep'"'
}
global data  "$root/data/output/panel/dta"
global others "$root/data/output/others"
global res   "$root/data/output/model_results/v6"
global out   "$res/resultados"
global TEX   "$res/tabelas"
global FIG   "$res/figuras"
global LOG   "$res/logs"
cap mkdir "$root/data/output/model_results"
cap mkdir "$res"
cap mkdir "$out"
cap mkdir "$TEX"
cap mkdir "$FIG"
cap mkdir "$LOG"
cap mkdir "$out"
cap mkdir "$TEX"
cap mkdir "$FIG"

global RUN " D1 D2 D3 D4 D5 D6 D7 D8 D9 D10 D11 D12 D13 TE "
global BREPS 5          // replicacoes do cluster bootstrap (D13); use 5 para testar
global EVGAP 12           // separacao minima entre inicios de episodio (event study)

* --- mesmas convencoes do v2 ---------------------------------------------------
global SPEI   "spei_6_pw"
global ABSORB "id_municipio_6 uf_num#time_m"
global CLUST  "id_municipio_6"
global Y_PRIN "int_infecciosas_intestinais_r"
global Y_SEC  "int_desidr_nutric_r int_respiratorias_r valor_real_r obitos_hospitalares_r"
global Y_FALS "casos_lepto_r"
global Y_PLAC "int_placebo_eletivas_r"
global Y_TODOS "$Y_PRIN $Y_SEC $Y_FALS $Y_PLAC"
global ANO_BASE 2026

* --- valores de referencia do VSL (D13): PREENCHER antes de rodar D13c --------
* Os valores sao insumos externos e devem ser conferidos na fonte. Se ficarem em
* missing (.), a tabela de VSL e pulada.
global VSL_US      .     // VSL dos EUA em US$ (Viscusi & Masterman 2017)
global RENDA_RATIO .     // renda per capita Brasil / EUA (mesma base de US$)
global ELAST_LO    .     // elasticidade-renda baixa (ex.: 1.0)
global ELAST_HI    .     // elasticidade-renda alta  (ex.: 1.5)
global CAMBIO      .     // R$ por US$ na base de precos escolhida
global VSL_BR_DOM  .     // estimativa brasileira do VSL em R$, se houver referencia
global ANOS_VIDA   .     // anos de vida perdidos por obito (capital humano)

capture do "$root/coding/stata/_run_config.do"

capture log close
log using "$out/log_modelos_v3.txt", replace text

foreach pk in reghdfe estout ppmlhdfe did_multiplegt_dyn {
    capture which `pk'
    if _rc {
        di as error "Pacote obrigatorio ausente: `pk'  (ssc install `pk')"
        exit 199
    }
}

*==============================================================================
* 2. PROGRAMAS AUXILIARES
*==============================================================================
capture program drop addst
program define addst
    qui summarize `e(depvar)' if e(sample)
    estadd scalar media_dep = r(mean)
    estadd scalar n_mun = e(N_clust)
end

capture program drop keyres
program define keyres
    args bloco spec term
    qui summarize `e(depvar)' if e(sample)
    local ym = r(mean)
    local b  = _b[`term']
    local se = _se[`term']
    local df = e(df_r)
    if "`df'" == "." | "`df'" == "" local p = 2*normal(-abs(`b'/`se'))
    else local p = 2*ttail(`df', abs(`b'/`se'))
    post PF ("`bloco'") ("`spec'") ("`term'") (`b') (`se') (`p') ///
        (`b'-1.96*`se') (`b'+1.96*`se') (e(N)) (e(N_clust)) (`ym')
end

capture program drop keyv
program define keyv
    args bloco spec term b se p lo hi n nc ym
    post PF ("`bloco'") ("`spec'") ("`term'") (`b') (`se') (`p') (`lo') (`hi') (`n') (`nc') (`ym')
end

capture program drop mrow
program define mrow
    gettoken nm rest : 0
    local rest = strtrim("`rest'")
    local vals : subinstr local rest " " ",", all
    tempname r
    matrix `r' = (`vals')
    capture confirm matrix `nm'
    if _rc matrix `nm' = `r'
    else matrix `nm' = `nm' \ `r'
end

capture program drop mkz
program define mkz
    args v
    capture drop z_`v'
    qui summarize `v' if _prim
    gen double z_`v' = (`v' - r(mean))/r(sd)
end

capture program drop mkx
program define mkx
    args v
    capture drop x_`v'
    gen double x_`v' = seca_forte * `v'
    local lab "`v'"
    if "`v'" == "z_pct_agua_rede"               local lab "SNIS coverage (z)"
    if "`v'" == "z_agua_rede_censo2010"         local lab "Census-2010 coverage (z)"
    if "`v'" == "z_agua_rede_best"              local lab "combined coverage (z)"
    if "`v'" == "z_cad_agua_rede_pre"           local lab "CadUnico coverage (z)"
    if "`v'" == "z_agua_superficial_censo2022"  local lab "surface-water share 2022 (z)"
    if "`v'" == "z_cad_esg_inadequado_pre"      local lab "inadequate sewage (z)"
    if "`v'" == "z_cad_carga_bruta_pre"         local lab "gross discharge (z)"
    if "`v'" == "z_cad_lixo_rio_pre"            local lab "litter in river (z)"
    if "`v'" == "ribeirinho"                    local lab "riverine"
    if "`v'" == "z_dist_rio_navegavel_km"       local lab "distance to navigable river (z)"
    if "`v'" == "tem_ti"                        local lab "any indigenous land"
    if "`v'" == "z_pct_area_ti_consolidada"     local lab "indigenous-land share (z)"
    if "`v'" == "agua_rede_censo2010"           local lab "Census-2010 coverage (0-100)"
    label var x_`v' "Dry tail x `lab'"
end

* q-values aguçados de Benjamini-Krieger-Yekutieli (Anderson 2008).
* Requer variavel pval; cria qval.
capture program drop sharpq
program define sharpq
    syntax varname
    tempvar rank
    sort `varlist'
    gen `rank' = _n
    local tot = _N
    capture drop qval
    gen double qval = 1
    local q = 1
    while `q' > 0.0005 {
        local qa = `q'/(1+`q')
        tempvar f1 r1 rr1 f2 r2 rr2
        gen double `f1' = `qa'*`rank'/`tot'
        gen byte `r1' = (`f1' >= `varlist') if !mi(`varlist')
        gen double `rr1' = `r1'*`rank'
        qui summarize `rr1', meanonly
        local nrej1 = r(max)
        gen double `f2' = `qa'*(`nrej1'+1)/`tot'
        gen byte `r2' = (`f2' >= `varlist') if !mi(`varlist')
        gen double `rr2' = `r2'*`rank'
        qui summarize `rr2', meanonly
        local nrej2 = r(max)
        replace qval = `q' if `rank' <= `nrej2'
        drop `f1' `r1' `rr1' `f2' `r2' `rr2'
        local q = `q' - 0.001
    }
end

*==============================================================================
* 3. PREPARO
*==============================================================================
use "$data/painel_final_v6.dta", clear

foreach v in $SPEI id_municipio_6 uf_num time_m populacao ano mes {
    capture confirm variable `v'
    if _rc {
        di as error "Variavel obrigatoria ausente: `v'"
        exit 111
    }
}

* mesorregiao (IBGE), para D6(c)
preserve
    import delimited "$others/municipio_mesorregiao.csv", clear
    keep id_municipio_6 meso_id
    tempfile meso
    save `meso'
restore
merge m:1 id_municipio_6 using `meso', keep(master match) nogenerate

sort id_municipio_6 time_m
xtset id_municipio_6 time_m
qui count
di as text "Painel: " as result r(N) as text " obs"

* funcao escada e cauda seca (identicas ao v2)
capture drop faixa
gen byte faixa = .
replace faixa = 1 if $SPEI <= -2 & !mi($SPEI)
replace faixa = 2 if $SPEI >  -2   & $SPEI <= -1.5
replace faixa = 3 if $SPEI >  -1.5 & $SPEI <= -1
replace faixa = 4 if $SPEI >  -1   & $SPEI <= -0.5
replace faixa = 5 if $SPEI >  -0.5 & $SPEI <   0.5
replace faixa = 6 if $SPEI >=  0.5 & $SPEI <   1
replace faixa = 7 if $SPEI >=  1   & $SPEI <   1.5
replace faixa = 8 if $SPEI >=  1.5 & !mi($SPEI)
label define lfaixa 1 "SPEI<=-2" 2 "(-2,-1.5]" 3 "(-1.5,-1]" 4 "(-1,-0.5]" ///
    5 "(-0.5,0.5) ref." 6 "[0.5,1)" 7 "[1,1.5)" 8 ">=1.5", replace
label values faixa lfaixa
capture drop seca_forte
gen byte seca_forte = (faixa <= 2) if !mi(faixa)
label var seca_forte "Dry tail (SPEI-6 <= -1.5)"

capture drop _prim
bysort id_municipio_6 (time_m): gen byte _prim = (_n == 1)

capture drop tag_faixa n_faixas amostra
bysort id_municipio_6 faixa: gen byte tag_faixa = (_n == 1) if !mi(faixa)
bysort id_municipio_6: egen n_faixas = total(tag_faixa)
drop tag_faixa
gen byte amostra = (n_faixas >= 2)
sort id_municipio_6 time_m
xtset id_municipio_6 time_m
qui count if amostra
di as text "Amostra de estimacao: " as result r(N)

* moderadores padronizados que nao vem prontos no v3
mkz pct_agua_rede
mkz dist_rio_navegavel_km
mkz pct_area_ti_consolidada
capture drop sim_menos_hosp int_infec_desidr_r
gen double sim_menos_hosp  = obitos_sim_total_r - obitos_hospitalares_r
gen double int_infec_desidr_r = int_infecciosas_intestinais_r + int_desidr_nutric_r
label var sim_menos_hosp "SIM total deaths minus in-hospital deaths (rate)"
label var int_infec_desidr_r "A00-A09 + E40-E46/E86 admissions (rate)"

capture drop sih_ok
gen byte sih_ok = 1
capture confirm variable sih_cobertura_parcial
if !_rc replace sih_ok = (sih_cobertura_parcial == 0)

* guardas de escala das coberturas (0-100)
foreach v in agua_rede_censo2010 agua_rede_best cad_agua_rede_pre {
    qui summarize `v'
    assert r(max) <= 100 & r(min) >= 0
}

global STAR "star(* 0.10 ** 0.05 *** 0.01)"
local pfname = cond(strpos("$RUN", " D1 "), "resultados_chave", "resultados_chave_parcial")
postfile PF str12 bloco str40 spec str40 term double(b se p lo hi n nclust ymean) ///
    using "$out/`pfname'.dta", replace

*==============================================================================
* D1. CORRIDA DE MODERADORES: 5 MEDIDAS DE COBERTURA
*==============================================================================
if strpos("$RUN", " D1 ") {
capture noisily {
di _n as text "{hline 78}" _n "D1. Moderadores de cobertura de agua" _n "{hline 78}"

global MOD5 "z_pct_agua_rede z_agua_rede_censo2010 z_agua_rede_best z_cad_agua_rede_pre z_agua_superficial_censo2022"
label var seca_forte "Dry tail"
eststo clear
local i = 0
foreach m of global MOD5 {
    mkx `m'
    qui reghdfe $Y_PRIN seca_forte x_`m' if amostra & !mi(`m'), absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo d1_`i'
    keyres D1 "`m'" x_`m'
    di as text "  `m': b(seca)=" as result %7.3f _b[seca_forte] as text ///
       "  b(int)=" as result %7.3f _b[x_`m'] as text "  N=" as result e(N) ///
       as text " munic=" as result e(N_clust)
}
* coluna extra: Censo 2010 restrito a amostra do SNIS (isola efeito de amostra)
qui reghdfe $Y_PRIN seca_forte x_z_agua_rede_censo2010 if amostra & !mi(z_pct_agua_rede) ///
    & !mi(z_agua_rede_censo2010), absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo d1_`i'
keyres D1 "censo2010_amostra_SNIS" x_z_agua_rede_censo2010

esttab d1_* using "$TEX/T_D1_moderadores_agua.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    mtitles("SNIS" "Census 2010" "Combined" "CadUnico" "Surface water 2022" "Census 2010 (SNIS sample)") ///
    keep(seca_forte x_*) order(seca_forte x_*) ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") ///
    sfmt(0 0 3) ///
    title("Dry-tail effect on intestinal-infection admissions by water-coverage measure") ///
    addnotes("Dep. var.: A00-A09 admissions per 100,000. Moderators standardized across municipalities." ///
             "FE: municipality and state x month. SE clustered by municipality.")
esttab d1_*, b(3) se(3) $STAR keep(seca_forte x_*) scalars(N n_mun media_dep)
}
}

*==============================================================================
* D2. RESTRICAO SOBREIDENTIFICADORA: EFEITO A 100% DE COBERTURA
*==============================================================================
if strpos("$RUN", " D2 ") {
capture noisily {
di _n as text "{hline 78}" _n "D2. Efeito previsto a cobertura 100%" _n "{hline 78}"
capture matrix drop D2
local rn ""
foreach m in agua_rede_censo2010 agua_rede_best cad_agua_rede_pre {
    capture drop x_l_`m'
    gen double x_l_`m' = seca_forte * `m'
    qui reghdfe $Y_PRIN seca_forte x_l_`m' if amostra & !mi(`m'), absorb($ABSORB) vce(cluster $CLUST)
    local b0 = _b[seca_forte]
    local bi = _b[x_l_`m']
    qui lincom _b[seca_forte] + 100*_b[x_l_`m']
    local est = r(estimate)
    local se  = r(se)
    local df  = e(df_r)
    local lo  = `est' - invttail(`df',0.025)*`se'
    local hi  = `est' + invttail(`df',0.025)*`se'
    local p   = 2*ttail(`df', abs(`est'/`se'))
    di as text "  `m': efeito a 0% = " as result %7.3f `b0' as text "; inclinacao/pp = " ///
       as result %8.5f `bi' as text "; efeito a 100% = " as result %7.3f `est' ///
       as text " IC [" as result %6.3f `lo' as text "," as result %6.3f `hi' as text "] p=" as result %5.3f `p'
    mrow D2 `b0' `bi' `est' `se' `lo' `hi' `p' `=e(N)'
    local rn "`rn' `m'"
    keyv D2 "`m'" effect_at_100 `est' `se' `p' `lo' `hi' `=e(N)' `=e(N_clust)' .
}
matrix rownames D2 = `rn'
matrix colnames D2 = EffAt0 SlopePerPP EffAt100 SE CIlow CIhigh Pvalue N
esttab matrix(D2, fmt(3 5 3 3 3 3 3 0)) using "$TEX/T_D2_restricao_100pct.tex", replace tex substitute(_ \_) ///
    title("Predicted zero at universal coverage: effect of the dry tail at 0\% and 100\% coverage") ///
    mlabels(none) nonumbers
}
}

*==============================================================================
* D3. CARGA POLUENTE
*==============================================================================
if strpos("$RUN", " D3 ") {
capture noisily {
di _n as text "{hline 78}" _n "D3. Carga poluente" _n "{hline 78}"
foreach m in z_cad_esg_inadequado_pre z_cad_carga_bruta_pre z_cad_lixo_rio_pre z_agua_rede_censo2010 {
    mkx `m'
}
eststo clear
local i = 0
foreach spec in "x_z_cad_esg_inadequado_pre" "x_z_cad_carga_bruta_pre" "x_z_cad_lixo_rio_pre" ///
                "x_z_agua_rede_censo2010 x_z_cad_esg_inadequado_pre" ///
                "x_z_agua_rede_censo2010 x_z_cad_carga_bruta_pre" {
    qui reghdfe $Y_PRIN seca_forte `spec' if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo d3_`i'
    foreach t of local spec {
        keyres D3 "spec`i'" `t'
    }
    di as text "  spec `i' (`spec'):"
    foreach t of local spec {
        di as text "     `t' = " as result %7.3f _b[`t'] as text " (" as result %6.3f _se[`t'] as text ")"
    }
}
esttab d3_* using "$TEX/T_D3_cobertura_e_carga.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    mtitles("Sewage inadequate" "Gross discharge" "Litter in river" "Coverage + sewage" "Coverage + discharge") ///
    keep(seca_forte x_*) order(seca_forte x_*) ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Coverage (volume/dilution) and pollutant load as joint moderators") ///
    addnotes("Predicted signs: coverage negative, load positive. Moderators standardized (CadUnico 2012m8-2014m12)." ///
             "FE: municipality and state x month. SE clustered by municipality.")
esttab d3_*, b(3) se(3) $STAR keep(seca_forte x_*)
}
}

*==============================================================================
* D4. TRIPLA DIFERENCA COM VARIACAO DE COBERTURA ENTRE CENSOS
*==============================================================================
if strpos("$RUN", " D4 ") {
capture noisily {
di _n as text "{hline 78}" _n "D4. Tripla diferenca (Delta cobertura 2010-2022)" _n "{hline 78}"
eststo clear
local i = 0
foreach dv in z_d_agua_rede_censo z_d_agua_rede_censo_mor {
    capture drop x_a x_d x_p x_pre
    gen double x_a = seca_forte * z_agua_rede_censo2010
    gen double x_d = seca_forte * `dv' * pos2022
    gen double x_p = seca_forte * pos2022
    label var x_a "Dry tail x Census-2010 coverage (z)"
    label var x_d "Dry tail x Delta-coverage (z) x Post-2022"
    label var x_p "Dry tail x Post-2022"
    qui reghdfe $Y_PRIN seca_forte x_a x_d x_p if amostra & !mi(`dv') & !mi(z_agua_rede_censo2010), ///
        absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo d4_`i'
    keyres D4 "`dv'" x_d
    di as text "  `dv': triplo = " as result %7.3f _b[x_d] as text " (" as result %6.3f _se[x_d] ///
       as text ") p=" as result %5.3f 2*ttail(e(df_r), abs(_b[x_d]/_se[x_d]))
    * pre-teste: antes de 2022 o efeito da seca nao pode variar com o Delta futuro
    gen double x_pre = seca_forte * `dv'
    label var x_pre "Dry tail x future Delta-coverage (pre-2022 sample)"
    qui reghdfe $Y_PRIN seca_forte x_a x_pre if amostra & pos2022 == 0 & !mi(`dv') ///
        & !mi(z_agua_rede_censo2010), absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo d4_`i'
    keyres D4 "pretest_`dv'" x_pre
    di as text "  pre-teste `dv': " as result %7.3f _b[x_pre] as text " (" as result %6.3f _se[x_pre] ///
       as text ") p=" as result %5.3f 2*ttail(e(df_r), abs(_b[x_pre]/_se[x_pre]))
}
esttab d4_* using "$TEX/T_D4_tripla_diferenca.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    mtitles("Triple diff. (Delta, households)" "Pre-test (households)" "Triple diff. (Delta, residents)" "Pre-test (residents)") ///
    keep(seca_forte x_a x_d x_p x_pre) order(seca_forte x_a x_d x_p x_pre) ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Triple difference: dry tail x coverage expansion between censuses") ///
    addnotes("Both censuses in the same unit (households); columns 3-4 rebuild Delta with the 2022 census in residents (correlation 0.987)." ///
             "Expansion is not random: suggestive evidence only. FE: municipality and state x month.")
esttab d4_*, b(3) se(3) $STAR keep(seca_forte x_a x_d x_p x_pre)
}
}

*==============================================================================
* D5. SAZONALIDADE MUNICIPIO x MES
*==============================================================================
if strpos("$RUN", " D5 ") {
capture noisily {
di _n as text "{hline 78}" _n "D5. Sazonalidade especifica do municipio" _n "{hline 78}"
eststo clear
qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
estadd local fe "Muni, UF x month"
eststo d5_1
keyres D5 baseline seca_forte
qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB id_municipio_6#mes) vce(cluster $CLUST)
addst
estadd local fe "Muni, UF x month, muni x calendar month"
eststo d5_2
keyres D5 muni_x_mes seca_forte
qui reghdfe $Y_PRIN ib5.faixa if amostra, absorb($ABSORB id_municipio_6#mes) vce(cluster $CLUST)
eststo d5_3
esttab d5_1 d5_2 using "$TEX/T_D5_sazonalidade_muni.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    scalars("N Observations" "n_mun Municipalities" "fe Fixed effects" "media_dep Mean of dep. var.") sfmt(0 0 0 3) ///
    title("Municipality-specific seasonality")
esttab d5_1 d5_2 d5_3, b(3) se(3) $STAR keep(seca_forte *.faixa)
}
}

*==============================================================================
* D6. ESTRUTURA DE EFEITOS FIXOS E VARIACAO RESIDUAL
*==============================================================================
if strpos("$RUN", " D6 ") {
capture noisily {
di _n as text "{hline 78}" _n "D6. Efeitos fixos e a variacao que sobra" _n "{hline 78}"

* (i) regressao auxiliar: quanto da cauda seca os EF absorvem
capture drop res_sf
qui reghdfe seca_forte if amostra, absorb($ABSORB) residuals(res_sf)
di as text "R2 da regressao auxiliar de seca_forte nos EF (baseline): " as result %6.4f e(r2)
local r2aux = e(r2)
capture matrix drop A6
local rn6 ""
levelsof ano if amostra, local(anos6)
foreach a of local anos6 {
    qui summarize seca_forte if ano == `a' & amostra
    local m1 = r(mean)
    local s1 = r(sd)
    qui summarize res_sf if ano == `a' & amostra
    local s2 = r(sd)
    mrow A6 100*`m1' `s1' `s2' 100*(1-(`s2'/`s1')^2)
    local rn6 "`rn6' y`a'"
}
matrix rownames A6 = `rn6'
matrix colnames A6 = TailSharePct SDraw SDresid VarAbsorbedPct
matrix list A6, format(%8.3f)
esttab matrix(A6, fmt(2 3 3 1)) using "$TEX/T_D6a_variacao_residual_por_ano.tex", replace tex substitute(_ \_) ///
    title("Dry tail: raw vs residual variation after municipality and state x month effects") ///
    mlabels(none) nonumbers

* (ii) quatro estruturas de efeitos fixos lado a lado
eststo clear
local i = 0
foreach spec in "id_municipio_6 time_m" "id_municipio_6 cobacia#time_m" "id_municipio_6 meso_id#time_m" "id_municipio_6 uf_num#time_m" {
    capture noisily {
        qui reghdfe $Y_PRIN seca_forte if amostra, absorb(`spec') vce(cluster $CLUST)
        addst
        local ++i
        estadd local fe "`spec'"
        eststo d6_`i'
        keyres D6 "`spec'" seca_forte
        di as text "  `spec': b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ") N=" as result e(N)
    }
}
esttab d6_* using "$TEX/T_D6b_estrutura_EF.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Month" "Basin x month" "Mesoregion x month" "State x month (baseline)") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Dry-tail effect under progressively less absorbing fixed effects") ///
    addnotes("All columns include municipality FE. SE clustered by municipality; 760 municipalities, 572 basins.")
}
}

*==============================================================================
* D7. DINAMICA: DEFASAGENS, ANTECIPACAO, EVENT STUDY
*==============================================================================
if strpos("$RUN", " D7 ") {
capture noisily {
di _n as text "{hline 78}" _n "D7. Dinamica" _n "{hline 78}"

* --- D7.1/7.2 defasagens distribuidas + antecipacao -------------------------
forvalues k = 1/12 {
    capture drop sl`k'
    gen double sl`k' = L`k'.seca_forte
}
forvalues k = 1/2 {
    capture drop sf`k'
    gen double sf`k' = F`k'.seca_forte
}
local lags "seca_forte"
forvalues k = 1/12 {
    local lags "`lags' sl`k'"
}
qui reghdfe $Y_PRIN `lags' sf1 sf2 if amostra, absorb($ABSORB) vce(cluster $CLUST)
di as text "Antecipacao: F1 = " as result %7.3f _b[sf1] as text " (" as result %6.3f _se[sf1] as text ")," ///
   " F2 = " as result %7.3f _b[sf2] as text " (" as result %6.3f _se[sf2] as text ")"
qui test sf1 sf2
di as text "  teste conjunto das antecipacoes: p = " as result %5.3f r(p)
keyres D7 lead1 sf1
keyres D7 lead2 sf2

tempname LG
tempfile lagdat
postfile `LG' k b lo hi cb clo chi using `lagdat', replace
local cum "seca_forte"
forvalues j = -2/12 {
    if `j' < 0 {
        local nm = cond(`j'==-1,"sf1","sf2")
        local b = _b[`nm']
        local se = _se[`nm']
        post `LG' (`j') (`b') (`b'-1.96*`se') (`b'+1.96*`se') (.) (.) (.)
    }
    else {
        local nm = cond(`j'==0,"seca_forte","sl`j'")
        local b = _b[`nm']
        local se = _se[`nm']
        if `j' > 0 local cum "`cum' + sl`j'"
        qui lincom `cum'
        post `LG' (`j') (`b') (`b'-1.96*`se') (`b'+1.96*`se') (r(estimate)) ///
            (r(estimate)-1.96*r(se)) (r(estimate)+1.96*r(se))
        if `j' == 12 di as text "Efeito acumulado 0-12 meses: " as result %7.3f r(estimate) ///
            as text " (" as result %6.3f r(se) as text ")"
        if `j' == 12 keyv D7 cum_0_12 cum `=r(estimate)' `=r(se)' `=2*normal(-abs(r(estimate)/r(se)))' ///
            `=r(estimate)-1.96*r(se)' `=r(estimate)+1.96*r(se)' `=e(N)' `=e(N_clust)' .
    }
}
postclose `LG'
preserve
    use `lagdat', clear
    twoway (rcap hi lo k, lcolor(navy)) (scatter b k, mcolor(navy)), ///
        yline(0, lcolor(gs10)) xline(-0.5, lpattern(dash) lcolor(gs10)) ///
        xtitle("Months relative to SPEI-6 dry tail (leads at k<0, lags at k>0)") ///
        ytitle("Effect on admissions per 100,000") legend(off) ///
        graphregion(color(white)) name(g_lag1, replace) nodraw
    twoway (rarea chi clo k if k>=0, color(navy%20) lwidth(none)) (line cb k if k>=0, lcolor(navy)), ///
        yline(0, lcolor(gs10)) xtitle("Horizon (months)") ///
        ytitle("Cumulative effect") legend(off) graphregion(color(white)) name(g_lag2, replace) nodraw
    graph combine g_lag1 g_lag2, cols(2) graphregion(color(white)) xsize(9) ysize(4)
    graph export "$FIG/F_lags_distribuidas_v3.png", replace width(2400)
    export delimited using "$out/D7_lags.csv", replace
restore

* --- D7.3 event study em onset ----------------------------------------------
capture drop tclean lastcl nextcl kl kn evk evsamp hascl lastons prevons clean tcl
gen double tclean = time_m if onset == 1
sort id_municipio_6 time_m
gen double lastons = tclean
by id_municipio_6: replace lastons = lastons[_n-1] if mi(lastons) & _n > 1
gen double prevons = .
by id_municipio_6: replace prevons = lastons[_n-1] if _n > 1
gen byte clean = (onset == 1) & (mi(prevons) | (time_m - prevons > $EVGAP))
gen double tcl = time_m if clean
gen double lastcl = tcl
by id_municipio_6: replace lastcl = lastcl[_n-1] if mi(lastcl) & _n > 1
gen double nextcl = tcl
gsort id_municipio_6 -time_m
by id_municipio_6: replace nextcl = nextcl[_n-1] if mi(nextcl) & _n > 1
sort id_municipio_6 time_m
gen double kn = time_m - nextcl
gen double kl = time_m - lastcl
gen double evk = .
replace evk = kn if inrange(kn, -6, 0)
replace evk = kl if mi(evk) & inrange(kl, 1, 12)
bysort id_municipio_6: egen byte hascl = max(clean)
gen byte evsamp = !mi(evk) | hascl == 0
sort id_municipio_6 time_m
xtset id_municipio_6 time_m
qui count if clean
di as text "Inicios de episodio limpos (>$EVGAP meses do anterior): " as result r(N) as text " de 1058"
local evv ""
forvalues j = -6/12 {
    if `j' == -1 continue
    local nm = cond(`j'<0, "evm" + string(abs(`j')), "evp" + string(`j'))
    capture drop `nm'
    gen byte `nm' = (evk == `j') if evsamp
    replace `nm' = 0 if mi(`nm') & evsamp
    local evv "`evv' `nm'"
}
qui reghdfe $Y_PRIN `evv' if evsamp, absorb($ABSORB) vce(cluster $CLUST)
tempname EV
tempfile evdat
postfile `EV' k b lo hi using `evdat', replace
forvalues j = -6/12 {
    if `j' == -1 {
        post `EV' (-1) (0) (0) (0)
        continue
    }
    local nm = cond(`j'<0, "evm" + string(abs(`j')), "evp" + string(`j'))
    post `EV' (`j') (_b[`nm']) (_b[`nm']-1.96*_se[`nm']) (_b[`nm']+1.96*_se[`nm'])
}
postclose `EV'
qui test evm6 evm5 evm4 evm3 evm2
di as text "Pre-tendencias (k=-6..-2) conjuntas: p = " as result %5.3f r(p)
preserve
    use `evdat', clear
    twoway (rcap hi lo k, lcolor(maroon)) (scatter b k, mcolor(maroon)), ///
        yline(0, lcolor(gs10)) xline(-0.5, lpattern(dash) lcolor(gs10)) ///
        xtitle("Months relative to episode onset") ytitle("Effect on admissions per 100,000") ///
        legend(off) graphregion(color(white))
    graph export "$FIG/F_event_study_onset_v3.png", replace width(2000)
    export delimited using "$out/D7_eventstudy.csv", replace
restore

* --- robustez: de Chaisemartin & D'Haultfoeuille (tratamento liga/desliga) ---
capture noisily did_multiplegt_dyn $Y_PRIN id_municipio_6 time_m seca_forte, ///
    effects(12) placebo(6) cluster(id_municipio_6)
}
}

*==============================================================================
* D8. POISSON, PONDERACAO E MARGENS
*==============================================================================
if strpos("$RUN", " D8 ") {
capture noisily {
di _n as text "{hline 78}" _n "D8. Poisson, ponderacao, margens" _n "{hline 78}"
capture drop y_pos
gen byte y_pos = (int_infecciosas_intestinais > 0) if !mi(int_infecciosas_intestinais)
eststo clear
* (1) linear
qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
qui summarize $Y_PRIN if e(sample)
local ym1 = r(mean)
estadd scalar pct_media = 100*_b[seca_forte]/`ym1'
estadd scalar pct_lo = 100*(_b[seca_forte]-1.96*_se[seca_forte])/`ym1'
estadd scalar pct_hi = 100*(_b[seca_forte]+1.96*_se[seca_forte])/`ym1'
eststo d8_1
keyres D8 linear seca_forte
* (2) linear ponderado por populacao
qui reghdfe $Y_PRIN seca_forte if amostra [aw=populacao], absorb($ABSORB) vce(cluster $CLUST)
addst
qui summarize $Y_PRIN [aw=populacao] if e(sample)
local ym2 = r(mean)
estadd scalar pct_media = 100*_b[seca_forte]/`ym2'
estadd scalar pct_lo = 100*(_b[seca_forte]-1.96*_se[seca_forte])/`ym2'
estadd scalar pct_hi = 100*(_b[seca_forte]+1.96*_se[seca_forte])/`ym2'
eststo d8_2
keyres D8 linear_pop_weighted seca_forte
* (3) Poisson com exposure
qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
local nref = e(N)
local ncref = e(N_clust)
qui ppmlhdfe int_infecciosas_intestinais seca_forte if amostra, absorb($ABSORB) ///
    exposure(populacao) vce(cluster $CLUST)
addst
local bp = _b[seca_forte]
local sp = _se[seca_forte]
estadd scalar pct_media = 100*(exp(`bp')-1)
estadd scalar pct_lo = 100*(exp(`bp'-1.96*`sp')-1)
estadd scalar pct_hi = 100*(exp(`bp'+1.96*`sp')-1)
eststo d8_3
keyres D8 ppml seca_forte
di as text "  PPML: b=" as result %7.4f `bp' as text " => " as result %6.2f 100*(exp(`bp')-1) ///
   as text "% (IC " as result %6.2f 100*(exp(`bp'-1.96*`sp')-1) as text "; " ///
   as result %6.2f 100*(exp(`bp'+1.96*`sp')-1) as text ")"
di as text "  PPML: N=" as result e(N) as text " (linear " as result `nref' as text "; descartadas por separacao/singletons: " ///
   as result `nref'-e(N) as text "); municipios " as result e(N_clust) as text " (linear " as result `ncref' as text ")"
keyv D8 ppml_dropped obs_dropped `=`nref'-e(N)' 0 . . . . . .
* (4) margem extensiva
qui reghdfe y_pos seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
qui summarize y_pos if e(sample)
estadd scalar pct_media = 100*_b[seca_forte]/r(mean)
estadd scalar pct_lo = 100*(_b[seca_forte]-1.96*_se[seca_forte])/r(mean)
estadd scalar pct_hi = 100*(_b[seca_forte]+1.96*_se[seca_forte])/r(mean)
eststo d8_4
keyres D8 extensive seca_forte
* (5) taxa condicional a positivo
qui reghdfe $Y_PRIN seca_forte if amostra & int_infecciosas_intestinais > 0, absorb($ABSORB) vce(cluster $CLUST)
addst
qui summarize $Y_PRIN if e(sample)
estadd scalar pct_media = 100*_b[seca_forte]/r(mean)
estadd scalar pct_lo = 100*(_b[seca_forte]-1.96*_se[seca_forte])/r(mean)
estadd scalar pct_hi = 100*(_b[seca_forte]+1.96*_se[seca_forte])/r(mean)
eststo d8_5
keyres D8 conditional_positive seca_forte

esttab d8_* using "$TEX/T_D8_poisson_ponderacao_margens.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Linear" "Linear (pop.-weighted)" "PPML (exposure: pop.)" "Extensive margin" "Rate | positive") ///
    scalars("N Observations" "n_mun Municipalities" "pct_media Effect (\% of mean; PPML: \% change)" ///
            "pct_lo 95\% CI low (\%)" "pct_hi 95\% CI high (\%)" "media_dep Mean of dep. var.") sfmt(0 0 2 2 2 3) ///
    title("Linear, weighted, Poisson and margin decomposition") ///
    addnotes("PPML coefficient is in log points; the percent rows convert it (exp(b)-1)." ///
             "No log(1+y)/asinh: with 59\% zeros the coefficient has no elasticity interpretation (Chen and Roth 2024).")
esttab d8_*, b(4) se(4) $STAR keep(seca_forte) scalars(N n_mun pct_media pct_lo pct_hi media_dep)
}
}

*==============================================================================
* D9. DESFECHOS QUE FALTAM
*==============================================================================
if strpos("$RUN", " D9 ") {
capture noisily {
di _n as text "{hline 78}" _n "D9. Desfechos novos" _n "{hline 78}"
global Y_NEW "int_vetoriais_r mal_pos_inf_r obito_infecciosa_intestinal_r obitos_infantis_r"
global Y_NEW2 "obitos_sim_total_r dda_casos_sem_r sim_menos_hosp int_infec_desidr_r"
eststo clear
local i = 0
foreach y in $Y_NEW $Y_NEW2 {
    local cond "amostra"
    if inlist("`y'","obito_infecciosa_intestinal_r","obitos_infantis_r","obitos_sim_total_r","sim_menos_hosp") local cond "amostra & ano <= 2024"
    qui reghdfe `y' ib5.faixa if `cond', absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo l9_`i'
    qui reghdfe `y' seca_forte if `cond', absorb($ABSORB) vce(cluster $CLUST)
    qui summarize `y' if e(sample)
    addst
    estadd scalar pct_media = 100*_b[seca_forte]/r(mean)
    eststo t9_`i'
    keyres D9 "`y'" seca_forte
    di as text "  `y': seca_forte = " as result %8.4f _b[seca_forte] as text " (" as result %7.4f _se[seca_forte] ///
       as text ") N=" as result e(N)
}
* mortalidade por causa em contagem (89% de zeros)
capture noisily {
    qui ppmlhdfe obito_infecciosa_intestinal seca_forte if amostra & ano <= 2024, absorb($ABSORB) ///
        exposure(populacao) vce(cluster $CLUST)
    di as text "  PPML obito_infecciosa_intestinal: b=" as result %7.4f _b[seca_forte] as text " (" ///
       as result %6.4f _se[seca_forte] as text ") => " as result %6.1f 100*(exp(_b[seca_forte])-1) as text "%"
    keyres D9 ppml_obito_infecc seca_forte
}
esttab l9_1 l9_2 l9_3 l9_4 using "$TEX/T_D9a_escada_desfechos_novos.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(*.faixa) ///
    mtitles("Vector-borne adm." "Malaria (SIVEP)" "Intestinal deaths (SIM)" "Infant deaths (SIM)") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("SPEI-6 ladder for the new outcomes (reference: neutral band)") ///
    addnotes("Vector-borne admissions capture only hospitalized malaria; malaria cases come from SIVEP-Malaria (positive passive-detection exams by municipality of infection, per 100,000)." ///
             "SIM outcomes 2009-2024. DDA: SIVEP-DDA weekly mean per informed week. FE: municipality and state x month.")
esttab t9_* using "$TEX/T_D9b_cauda_desfechos_novos.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Vector adm." "Malaria (SIVEP)" "Intest. deaths" "Infant deaths" "SIM total" "DDA (SIVEP-DDA)" "SIM - hosp." "A00-A09 + E40-46/E86") ///
    scalars("N Observations" "n_mun Municipalities" "pct_media Effect (\% of mean)" "media_dep Mean of dep. var.") sfmt(0 0 2 3) ///
    title("Dry-tail effect on additional outcomes")
esttab t9_*, b(4) se(4) $STAR keep(seca_forte) scalars(N pct_media media_dep)

* figura: escada para 4 desfechos
local pi = 0
foreach y in int_vetoriais_r mal_pos_inf_r obito_infecciosa_intestinal_r obitos_infantis_r {
    local ++pi
    local cond "amostra"
    if inlist("`y'","obito_infecciosa_intestinal_r","obitos_infantis_r") local cond "amostra & ano <= 2024"
    qui reghdfe `y' ib5.faixa if `cond', absorb($ABSORB) vce(cluster $CLUST)
    tempname M
    matrix `M' = J(8,3,0)
    forvalues f = 1/8 {
        if `f' != 5 {
            matrix `M'[`f',1] = _b[`f'.faixa]
            matrix `M'[`f',2] = _b[`f'.faixa] - 1.96*_se[`f'.faixa]
            matrix `M'[`f',3] = _b[`f'.faixa] + 1.96*_se[`f'.faixa]
        }
    }
    preserve
        clear
        svmat `M', names(c)
        gen f = _n
        twoway (rcap c3 c2 f, lcolor(navy)) (scatter c1 f, mcolor(navy)), yline(0, lcolor(gs10)) ///
            xlabel(1 "<=-2" 2 "-2/-1.5" 3 "-1.5/-1" 4 "-1/-.5" 5 "ref" 6 ".5/1" 7 "1/1.5" 8 ">=1.5", labsize(small) angle(30)) ///
            xtitle("SPEI-6 band") ytitle("Effect vs. neutral band") ///
            subtitle("`y'", size(small)) legend(off) graphregion(color(white)) name(lad`pi', replace) nodraw
    restore
}
graph combine lad1 lad2 lad3 lad4, cols(2) graphregion(color(white)) xsize(9) ysize(7)
graph export "$FIG/F_escada_desfechos_novos_v3.png", replace width(2400)
}
}

*==============================================================================
* D10. RIBEIRINHOS: DILUICAO x ISOLAMENTO
*==============================================================================
if strpos("$RUN", " D10 ") {
capture noisily {
di _n as text "{hline 78}" _n "D10. Ribeirinhos" _n "{hline 78}"
mkx ribeirinho
mkx z_dist_rio_navegavel_km
mkx z_agua_rede_censo2010
eststo clear
local i = 0
foreach spec in "x_ribeirinho" "x_z_dist_rio_navegavel_km" "x_ribeirinho x_z_dist_rio_navegavel_km" ///
                "x_z_agua_rede_censo2010 x_ribeirinho" "x_z_agua_rede_censo2010 x_ribeirinho x_z_dist_rio_navegavel_km" {
    qui reghdfe $Y_PRIN seca_forte `spec' if amostra & !mi(z_agua_rede_censo2010), absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo d10_`i'
    foreach t of local spec {
        keyres D10 "spec`i'" `t'
    }
}
esttab d10_* using "$TEX/T_D10_ribeirinhos.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte x_*) order(seca_forte x_*) ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Dilution vs isolation: dry tail x riverine dependence and x network coverage") ///
    addnotes("Same sample in all columns (Census 2010 coverage available).")
esttab d10_*, b(3) se(3) $STAR keep(seca_forte x_*)
}
}

*==============================================================================
* D11. TERRA INDIGENA SEM TERCIS
*==============================================================================
if strpos("$RUN", " D11 ") {
capture noisily {
di _n as text "{hline 78}" _n "D11. Terra indigena" _n "{hline 78}"
mkx tem_ti
mkx z_pct_area_ti_consolidada
eststo clear
qui reghdfe $Y_PRIN seca_forte x_tem_ti if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo d11_1
keyres D11 tem_ti x_tem_ti
qui reghdfe $Y_PRIN seca_forte x_z_pct_area_ti_consolidada if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo d11_2
keyres D11 pct_ti_cont x_z_pct_area_ti_consolidada
esttab d11_* using "$TEX/T_D11_terra_indigena.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte x_*) ///
    mtitles("Binary" "Continuous") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Indigenous land: binary indicator and continuous share") ///
    addnotes("The continuous measure has a point mass at zero (65\% of municipalities); read the slope with that caveat.")
esttab d11_*, b(3) se(3) $STAR keep(seca_forte x_*)
}
}

postclose PF

*==============================================================================
* D12. INFERENCIA: q-VALUES, MDE, CLUSTER POR BACIA
*==============================================================================
if strpos("$RUN", " D12 ") {
capture noisily {
di _n as text "{hline 78}" _n "D12. Inferencia" _n "{hline 78}"

* Hipoteses PREVISTAS pelo modelo teorico (sem correcao): diarreia sobe,
* cobertura atenua, carga amplifica, resposta convexa (D3/D2/T3 do v2).
* EXPLORATORIAS (com q-value aguçado): todos os demais desfechos e moderadores.

* --- familia (a): desfechos -------------------------------------------------
tempname PQ
tempfile pqa
postfile `PQ' str40 hip double(b se p) using `pqa', replace
foreach y in $Y_SEC $Y_FALS $Y_PLAC int_vetoriais_r mal_pos_inf_r dda_casos_sem_r ///
             obito_infecciosa_intestinal_r obitos_infantis_r obitos_sim_total_r sim_menos_hosp {
    local cond "amostra"
    if inlist("`y'","obito_infecciosa_intestinal_r","obitos_infantis_r","obitos_sim_total_r","sim_menos_hosp") local cond "amostra & ano <= 2024"
    capture qui reghdfe `y' seca_forte if `cond', absorb($ABSORB) vce(cluster $CLUST)
    if !_rc post `PQ' ("`y'") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r), abs(_b[seca_forte]/_se[seca_forte])))
}
postclose `PQ'
preserve
    use `pqa', clear
    rename p pval
    sharpq pval
    sort pval
    list hip b se pval qval, noobs
    export delimited using "$out/D12_qvalues_desfechos.csv", replace
restore
qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
di as text "PREVISTA (sem correcao): diarreia, b=" as result %7.3f _b[seca_forte] ///
   as text " p=" as result %6.4f 2*ttail(e(df_r), abs(_b[seca_forte]/_se[seca_forte]))

* --- familia (b): moderadores (uma interacao por vez, desfecho principal) ---
tempname PM
tempfile pqb
postfile `PM' str40 hip double(b se p) using `pqb', replace
foreach m in z_pct_agua_rede z_agua_rede_censo2010 z_agua_rede_best z_cad_agua_rede_pre z_agua_superficial_censo2022 ///
             z_cad_esg_inadequado_pre z_cad_carga_bruta_pre z_cad_lixo_rio_pre ribeirinho z_dist_rio_navegavel_km ///
             tem_ti z_pct_area_ti_consolidada z_pct_floresta {
    capture confirm variable `m'
    if _rc continue
    mkx `m'
    capture qui reghdfe $Y_PRIN seca_forte x_`m' if amostra & !mi(`m'), absorb($ABSORB) vce(cluster $CLUST)
    if !_rc post `PM' ("`m'") (_b[x_`m']) (_se[x_`m']) (2*ttail(e(df_r), abs(_b[x_`m']/_se[x_`m'])))
}
postclose `PM'
preserve
    use `pqb', clear
    rename p pval
    gen byte prevista = inlist(hip, "z_agua_rede_censo2010", "z_cad_esg_inadequado_pre")
    tempfile allmod qx
    save `allmod'
    keep if !prevista
    sharpq pval
    keep hip qval
    save `qx'
    use `allmod', clear
    merge 1:1 hip using `qx', keep(master match) nogenerate
    sort prevista pval
    list hip b se pval qval prevista, noobs
    export delimited using "$out/D12_qvalues_moderadores.csv", replace
restore

* --- MDE dos nulos ---------------------------------------------------------
capture matrix drop MDE
local rn ""
foreach y in int_respiratorias_r int_desidr_nutric_r dda_casos_sem_r mal_pos_inf_r leitos_sus_100k cobertura_esf_pct {
    capture confirm variable `y'
    if _rc continue
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    qui summarize `y' if e(sample)
    local ym = r(mean)
    local b = _b[seca_forte]
    local lo = `b' - 1.96*_se[seca_forte]
    local hi = `b' + 1.96*_se[seca_forte]
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster cobacia)
    local ncb = e(N_clust)
    local hi2 = _b[seca_forte] + 1.96*_se[seca_forte]
    local lo2 = _b[seca_forte] - 1.96*_se[seca_forte]
    mrow MDE `ym' `b' 100*`lo'/`ym' 100*`hi'/`ym' 100*`lo2'/`ym' 100*`hi2'/`ym' `ncb'
    local rn "`rn' `y'"
    di as text "  `y': media " as result %8.3f `ym' as text "; IC95 em % da media [" as result %7.1f 100*`lo'/`ym' ///
       as text "," as result %7.1f 100*`hi'/`ym' as text "]; cluster bacia [" as result %7.1f 100*`lo2'/`ym' ///
       as text "," as result %7.1f 100*`hi2'/`ym' as text "] (" as result `ncb' as text " bacias)"
}
matrix rownames MDE = `rn'
matrix colnames MDE = Mean Coef CIlowPct CIhighPct CIlowBasinPct CIhighBasinPct Basins
esttab matrix(MDE, fmt(3 3 1 1 1 1 0)) using "$TEX/T_MDE_nulos.tex", replace tex substitute(_ \_) ///
    title("Minimum detectable effects for the null results (95\% CI as \% of the outcome mean)") ///
    mlabels(none) nonumbers
}
}

*==============================================================================
* D13. CUSTO E MORTALIDADE ATRIBUIVEIS (CLUSTER BOOTSTRAP)
*==============================================================================
if strpos("$RUN", " D13 ") {
postfile PF str12 bloco str40 spec str40 term double(b se p lo hi n nclust ymean) using "$outesultados_D13.dta", replace
capture noisily {
di _n as text "{hline 78}" _n "D13. Custo e mortalidade atribuiveis" _n "{hline 78}"

capture program drop costprog
program define costprog, rclass
    syntax varname [, cond(string)]
    qui reghdfe `varlist' seca_forte if amostra & `cond', absorb(newid uf_num#time_m)
    tempvar a
    gen double `a' = _b[seca_forte]*populacao/100000 if seca_forte == 1 & amostra & `cond'
    qui summarize `a', meanonly
    return scalar tot = r(sum)
    qui summarize `a' if inrange(ano,2015,2016), meanonly
    return scalar e1516 = r(sum)
    qui summarize `a' if inrange(ano,2023,2024), meanonly
    return scalar e2324 = r(sum)
    return scalar b = _b[seca_forte]
end

* (a) gasto hospitalar com diarreia, R$ constantes, em milhoes
xtset, clear
capture drop newid
bootstrap tot=r(tot) e1516=r(e1516) e2324=r(e2324) b=r(b), reps($BREPS) seed(20260916) ///
    cluster(id_municipio_6) idcluster(newid) nodots: costprog valor_real_infec_intest_r, cond(sih_ok==1)
local tot_e  = _b[tot]
local tot_lo = _b[tot] - 1.96*_se[tot]
local tot_hi = _b[tot] + 1.96*_se[tot]
di as text "Custo extra com diarreia, periodo todo: R$ " as result %9.1f `tot_e'/1e6 as text " mi (IC95 boot " ///
   as result %8.1f `tot_lo'/1e6 as text " ; " as result %8.1f `tot_hi'/1e6 as text ")"
di as text "  El Nino 2015-16: R$ " as result %8.1f _b[e1516]/1e6 as text " mi (ep boot " as result %6.1f _se[e1516]/1e6 as text ")"
di as text "  El Nino 2023-24: R$ " as result %8.1f _b[e2324]/1e6 as text " mi (ep boot " as result %6.1f _se[e2324]/1e6 as text ")"
* fracao do gasto total: conta com precisao total (o texto anterior arredondou 0,0119% para 0,0118%)
qui summarize valor_real if amostra & sih_ok, meanonly
local tot_sus = r(sum)
di as text "Fracao do gasto hospitalar total: " as result %9.6f 100*`tot_e'/`tot_sus' as text "%"
di as text "  (numerador R$ " as result %12.2f `tot_e' as text ", denominador R$ " as result %14.2f `tot_sus' as text ")"
keyv D13 custo_diarreia total `tot_e' `=_se[tot]' . `tot_lo' `tot_hi' . . .

* (b) mortes atribuiveis. Nao ha mortalidade por faixa etaria no painel:
*     as taxas *_r sao por 100 mil habitantes TOTAIS; a reagregacao usa a
*     populacao total do municipio-mes (limitacao a declarar no texto).
foreach y in obito_infecciosa_intestinal_r obitos_infantis_r obitos_sim_total_r {
    capture drop newid
    bootstrap tot=r(tot) e1516=r(e1516) e2324=r(e2324), reps($BREPS) seed(20260916) ///
        cluster(id_municipio_6) idcluster(newid) nodots: costprog `y', cond(ano<=2024)
    di as text "`y': obitos extra periodo = " as result %8.0f _b[tot] as text " (ep " as result %6.0f _se[tot] ///
       as text "); 2015-16 = " as result %6.0f _b[e1516] as text "; 2023-24 = " as result %6.0f _b[e2324]
    keyv D13 "`y'" deaths_total `=_b[tot]' `=_se[tot]' . `=_b[tot]-1.96*_se[tot]' `=_b[tot]+1.96*_se[tot]' . . .
}

* (c) VSL como ordem de grandeza (intervalo, nunca ponto)
if mi($VSL_US) | mi($RENDA_RATIO) | mi($ELAST_LO) | mi($ELAST_HI) | mi($CAMBIO) {
    di as error "  VSL: globals de referencia em missing - tabela de VSL pulada (ver configuracao)."
}
else {
    local vsl_lo = $VSL_US * ($RENDA_RATIO^$ELAST_HI) * $CAMBIO
    local vsl_hi = $VSL_US * ($RENDA_RATIO^$ELAST_LO) * $CAMBIO
    di as text "  VSL transferido por elasticidade-renda: R$ " as result %12.0f `vsl_lo' as text " a R$ " as result %12.0f `vsl_hi'
}
}
capture postclose PF
}

*==============================================================================
* TE. TABELAS E FIGURAS ADICIONAIS (E)
*==============================================================================
if strpos("$RUN", " TE ") {
capture noisily {
sort id_municipio_6 time_m
capture xtset id_municipio_6 time_m
di _n as text "{hline 78}" _n "TE. Tabelas/figuras adicionais" _n "{hline 78}"

* --- T_comp: comparacao das medidas de cobertura --------------------------
preserve
    collapse (mean) seca_freq = seca_forte y_diar = int_infecciosas_intestinais_r ///
        (first) pct_agua_rede agua_rede_censo2010 agua_rede_best cad_agua_rede_pre ///
        agua_superficial_censo2022 agua_rede_censo2022, by(id_municipio_6)
    matrix CMP = J(1,1,.)
    capture matrix drop CMP
    local rnc ""
    foreach v in pct_agua_rede agua_rede_censo2010 agua_rede_best cad_agua_rede_pre agua_superficial_censo2022 agua_rede_censo2022 {
        qui summarize `v'
        local n = r(N)
        local mu = r(mean)
        local sd = r(sd)
        qui corr `v' agua_rede_censo2010
        local c1 = r(rho)
        qui corr `v' seca_freq
        local c2 = r(rho)
        qui corr `v' y_diar
        local c3 = r(rho)
        mrow CMP `n' `mu' `sd' `c1' `c2' `c3'
        local rnc "`rnc' `v'"
    }
    matrix rownames CMP = `rnc'
    matrix colnames CMP = N Mean SD CorrCensus2010 CorrTailFreq CorrDiarrhea
    esttab matrix(CMP, fmt(0 2 2 3 3 3)) using "$TEX/T_comparacao_medidas_agua.tex", replace tex substitute(_ \_) ///
        title("Water-coverage measures: sample, moments and correlations (municipality level)") ///
        mlabels(none) nonumbers
    * figura: Censo 2010 x SNIS, marcando os sem SNIS
    gen byte sem_snis = mi(pct_agua_rede)
    gen double y0 = 0
    twoway (scatter pct_agua_rede agua_rede_censo2010 if !sem_snis, msize(vsmall) mcolor(navy%50)) ///
           (scatter y0 agua_rede_censo2010 if sem_snis, msymbol(plus) mcolor(maroon) msize(small)) ///
           (function y = x, range(0 100) lcolor(gs8) lpattern(dash)), ///
        xtitle("Piped-water coverage, Census 2010 (%)") ytitle("Piped-water coverage, SNIS (%)") ///
        legend(order(1 "With SNIS (605)" 2 "No SNIS (155), plotted at zero" 3 "45-degree line") size(small)) ///
        graphregion(color(white))
    graph export "$FIG/F_scatter_censo2010_snis_v3.png", replace width(2000)
restore

* --- T_snis: atrito do SNIS -------------------------------------------------
preserve
    collapse (mean) seca_freq = seca_forte y_diar = int_infecciosas_intestinais_r ///
        y_resp = int_respiratorias_r leitos_sus_100k cobertura_esf_pct populacao ///
        (first) pct_agua_rede agua_rede_censo2010 pct_floresta pct_urbano log_pib_pc_pre2008 ribeirinho, by(id_municipio_6)
    gen byte com_snis = !mi(pct_agua_rede)
    label var seca_freq "Dry-tail frequency"
    label var y_diar "Intestinal admissions per 100k"
    label var y_resp "Respiratory admissions per 100k"
    label var leitos_sus_100k "SUS beds per 100k"
    label var cobertura_esf_pct "ESF coverage (\%)"
    label var populacao "Population"
    label var agua_rede_censo2010 "Piped water, Census 2010 (\%)"
    label var pct_floresta "Forest cover (\%)"
    label var pct_urbano "Urban share (\%)"
    label var log_pib_pc_pre2008 "log GDP per capita (pre-2008)"
    label var ribeirinho "Riverine"
    estpost ttest seca_freq y_diar y_resp leitos_sus_100k cobertura_esf_pct populacao ///
        agua_rede_censo2010 pct_floresta pct_urbano log_pib_pc_pre2008 ribeirinho, by(com_snis)
    esttab . using "$TEX/T_atrito_SNIS.tex", replace tex label ///
        cells("mu_1(fmt(2)) mu_2(fmt(2)) b(fmt(2) star) p(fmt(3))") ///
        collabels("No SNIS (155)" "With SNIS (605)" "Diff." "p-value") ///
        star(* 0.10 ** 0.05 *** 0.01) nonumbers mtitles("") noobs ///
        title("SNIS attrition: municipalities without reported coverage vs with")
restore

* --- suporte comum com Censo 2010 (T1b refeita) ------------------------------
capture matrix drop SUP
local rns ""
foreach m in z_agua_rede_censo2010 z_pct_agua_rede {
    capture drop _tt terc_`m'
    xtile _tt = `m' if _prim, nq(3)
    bysort id_municipio_6: egen byte terc_`m' = max(_tt)
    drop _tt
    forvalues t = 1/3 {
        qui count if terc_`m' == `t' & amostra
        local den = r(N)
        qui count if terc_`m' == `t' & faixa == 1 & amostra
        local pe = 100*r(N)/`den'
        qui count if terc_`m' == `t' & faixa == 2 & amostra
        local ps = 100*r(N)/`den'
        qui count if terc_`m' == `t' & _prim
        local nm = r(N)
        qui levelsof id_municipio_6 if terc_`m' == `t' & seca_forte == 1, local(mm)
        local nmm : word count `mm'
        mrow SUP `nm' `pe' `ps' `nmm'
        local rns "`rns' `m'_t`t'"
    }
}
sort id_municipio_6 time_m
xtset id_municipio_6 time_m
matrix rownames SUP = `rns'
matrix colnames SUP = Municipalities PctExtreme PctSevere MunicWithTail
matrix list SUP, format(%8.2f)
esttab matrix(SUP, fmt(0 2 2 0)) using "$TEX/T_suporte_comum_censo2010.tex", replace tex substitute(_ \_) ///
    title("Common support: dry-tail incidence by tercile of Census-2010 coverage vs SNIS") ///
    mlabels(none) nonumbers

* --- decis de cobertura Census 2010: efeito da cauda seca (visualiza D2) ---
capture drop _dd dec_cov
xtile _dd = agua_rede_censo2010 if _prim, nq(10)
bysort id_municipio_6: egen byte dec_cov = max(_dd)
drop _dd
sort id_municipio_6 time_m
xtset id_municipio_6 time_m
qui reghdfe $Y_PRIN ibn.dec_cov#c.seca_forte if amostra & !mi(dec_cov), absorb($ABSORB) vce(cluster $CLUST)
tempname DM
matrix `DM' = J(10,4,.)
forvalues d = 1/10 {
    qui summarize agua_rede_censo2010 if dec_cov == `d' & _prim
    matrix `DM'[`d',1] = r(mean)
    matrix `DM'[`d',2] = _b[`d'.dec_cov#c.seca_forte]
    matrix `DM'[`d',3] = _b[`d'.dec_cov#c.seca_forte] - 1.96*_se[`d'.dec_cov#c.seca_forte]
    matrix `DM'[`d',4] = _b[`d'.dec_cov#c.seca_forte] + 1.96*_se[`d'.dec_cov#c.seca_forte]
}
mkx agua_rede_censo2010
qui reghdfe $Y_PRIN seca_forte x_agua_rede_censo2010 if amostra, absorb($ABSORB) vce(cluster $CLUST)
local b0 = _b[seca_forte]
local bi = _b[x_agua_rede_censo2010]
preserve
    clear
    svmat `DM', names(c)
    twoway (rcap c4 c3 c1, lcolor(navy)) (scatter c2 c1, mcolor(navy)) ///
           (function y = `b0' + `bi'*x, range(0 100) lcolor(maroon)) ///
           (scatteri 0 100, msymbol(X) mcolor(black) msize(large)), ///
        yline(0, lcolor(gs10)) xtitle("Piped-water coverage, Census 2010 (decile mean, %)") ///
        ytitle("Dry-tail effect on admissions per 100,000") ///
        legend(order(2 "Decile estimate (95% CI)" 3 "Linear fit" 4 "Model-implied zero at 100%") size(small)) ///
        graphregion(color(white))
    graph export "$FIG/F_efeito_por_decil_cobertura_v3.png", replace width(2000)
restore

* --- fracao de municipios-mes na cauda seca por ano, com fases do ENSO ------
preserve
    gen byte el = (enso_phase == "El Nino")
    gen byte la = (enso_phase == "La Nina")
    collapse (mean) frac = seca_forte el la, by(ano)
    replace frac = 100*frac
    replace el = 100*el
    replace la = 100*la
    twoway (bar el ano, yaxis(2) barwidth(1) color(maroon%25)) (bar la ano, yaxis(2) barwidth(1) color(navy%20)) ///
           (line frac ano, lcolor(black) lwidth(medthick)) (scatter frac ano, mcolor(black)), ///
        ytitle("Municipality-months in dry tail (%)", axis(1)) ytitle("Share of months in ENSO phase (%)", axis(2)) ///
        xtitle("Year") legend(order(1 "El Nino months" 2 "La Nina months" 3 "Dry-tail share") size(small)) ///
        graphregion(color(white))
    graph export "$FIG/F_fracao_cauda_seca_por_ano_v3.png", replace width(2000)
    list ano frac, noobs
restore
}
}

log close
di as text "TCC_modelos_v3.do concluido. Resultados em $out ; tabelas em $TEX ; figuras em $FIG"
