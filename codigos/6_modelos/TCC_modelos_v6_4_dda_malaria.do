*==============================================================================
* TCC - Seca do El Nino e saude na Amazonia Legal
* Estimacao v5 (parte 4): SIVEP-DDA (diarreia aguda leve) e SIVEP-Malaria
*
* [v6: populacao = serie interpolada entre os Censos 2010 e 2022; populacao_ibge = serie original; todas as taxas recalculadas]
* PAINEL v5: painel_final_v6.dta = v4 restrito a 2009-2025 (760 municipios x 204 meses = 155.040 obs.)
* mais as variaveis do SIVEP-DDA (dda_*) e do SIVEP-Malaria (mal_*). 2008 sai porque o SIH esta
* truncado ate nov/2008. Resultados em $root/data/output/model_results/v6.
*
* ARQUIVO NOVO (criado em 15/11/2026). Roda sozinho: le painel_final_v6.dta.
*
* Blocos (selecione com global RUN; padrao = todos)
*   K1  DDA: escada do SPEI-6 e cauda seca (4 definicoes de desfecho)
*   K2  DDA: robustez (cobertura da rede sentinela, ponderacao, janelas) e teste de reporte
*   K3  DDA: heterogeneidade pelos moderadores do mecanismo
*   K4  Malaria (PPML): escada e cauda seca, por municipio de infeccao e de residencia
*   K5  Malaria: robustez (Roraima, janelas, esforco de testagem, data do exame)
*   TK  consolidacao (dataset de resultados-chave)
*
* Desfechos (todos por 100 mil habitantes, nomes do painel v5):
*   dda_casos_sem_r   PRINCIPAL. Media semanal de casos por 100 mil nas semanas informadas
*                     (nao depende de quantas semanas do mes o municipio informou)
*   dda_casos_r       soma mensal de casos por 100 mil (robustez)
*   dda_menor5_r      casos em menores de 5 anos por 100 mil habitantes (denominador: populacao total)
*   dda_planoc_r      casos de plano de tratamento C (desidratacao grave) por 100 mil
*   mal_pos_inf       PRINCIPAL malaria: exames positivos, deteccao passiva, sem LVC, por municipio de
*                     INFECCAO, mes dos primeiros sintomas. _res = residencia; _pa = passiva + ativa
*                     (reproduz o painel do Ministerio); _dtex = mes do exame
*
* Sinais esperados: seca aumenta DDA (como as internacoes A00-A09) e REDUZ malaria (criadouros).
*
* Pacotes: reghdfe estout ppmlhdfe (obrigatorios).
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

global RUN " K1 K2 K3 K4 K5 TK "

global SPEI   "spei_6_pw"
global ABSORB "id_municipio_6 uf_num#time_m"
global CLUST  "id_municipio_6"
global STAR   "star(* 0.10 ** 0.05 *** 0.01)"
global MODS   "z_agua_superficial_censo2022 z_cad_carga_bruta_pre z_cad_lixo_rio_pre ribeirinho z_agua_rede_censo2010 z_agua_poco_raso_censo2022"

foreach pk in reghdfe estout ppmlhdfe {
    capture which `pk'
    if _rc {
        di as error "Pacote obrigatorio ausente: `pk'  (ssc install `pk')"
        exit 199
    }
}

capture log close
log using "$LOG/log_modelos_v6_4.txt", replace text

*==============================================================================
* 2. PROGRAMAS AUXILIARES (identicos ao v4)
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
    if "`v'" == "z_agua_superficial_censo2022"  local lab "surface-water share 2022 (z)"
    if "`v'" == "z_cad_carga_bruta_pre"         local lab "gross discharge (z)"
    if "`v'" == "z_cad_lixo_rio_pre"            local lab "litter in river (z)"
    if "`v'" == "ribeirinho"                    local lab "riverine"
    if "`v'" == "z_agua_rede_censo2010"         local lab "network coverage, Census 2010 (z)"
    if "`v'" == "z_agua_poco_raso_censo2022"    local lab "shallow-well share 2022 (z)"
    if "`v'" == "z_dist_rio_navegavel_km"       local lab "distance to navigable river (z)"
    if "`v'" == "z_agua_rede_interna_censo2010" local lab "internal piped connection 2010 (z)"
    label var x_`v' "Dry tail x `lab'"
end

*==============================================================================
* 3. PREPARO
*==============================================================================
use "$data/painel_final_v6.dta", clear

foreach v in $SPEI id_municipio_6 uf_num uf_sigla time_m populacao ano mes ///
             dda_casos_sem_r dda_casos_r dda_menor5_r dda_planoc_r dda_casos dda_info4 ///
             dda_semanas_info dda_unid_inf_media ///
             mal_pos_inf mal_pos_vivax_inf mal_pos_falc_inf mal_pos_res mal_pos_inf_pa mal_pos_inf_dtex ///
             mal_pos_inf_r mal_exames_noti {
    capture confirm variable `v'
    if _rc {
        di as error "Variavel obrigatoria ausente: `v'"
        exit 111
    }
}

sort id_municipio_6 time_m
xtset id_municipio_6 time_m
qui count
local N0 = r(N)
di as text "Painel: " as result `N0' as text " obs"
assert `N0' == 155040

* faixas do SPEI e cauda seca (identicas aos outros arquivos)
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

* moderadores padronizados, se faltarem
foreach m in agua_poco_raso_censo2022 {
    capture confirm variable z_`m'
    if _rc mkz `m'
}

* variaveis auxiliares deste arquivo
capture drop dda_por_unid_r mal_exames_noti_r ln_exames
gen double dda_por_unid_r  = dda_casos_sem_r / dda_unid_inf_media if dda_unid_inf_media > 0 & !mi(dda_unid_inf_media)
gen double mal_exames_noti_r = 1e5 * mal_exames_noti / populacao
gen double ln_exames = ln(1 + mal_exames_noti_r)
label var dda_por_unid_r "DDA cases per week per 100k, per informing unit"
label var ln_exames "log(1 + testing effort per 100k), by month of notification"

postfile PF str12 bloco str40 spec str40 term double(b se p lo hi n nclust ymean) ///
    using "$out/resultados_chave_v5_4.dta", replace

*==============================================================================
* BLOCO K1. DDA: ESCADA E CAUDA SECA
*==============================================================================
if strpos("$RUN", " K1 ") {
capture noisily {
di _n as text "{hline 78}" _n "K1. DDA - escada e cauda seca" _n "{hline 78}"
eststo clear
local i = 0
foreach y in dda_casos_sem_r dda_casos_r dda_menor5_r dda_planoc_r {
    local ++i
    qui reghdfe `y' ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    eststo k1f_`i'
    foreach f in 1 2 3 4 6 7 8 {
        keyres K1 "`y'_faixa`f'" `f'.faixa
    }
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    qui summarize `y' if e(sample)
    estadd scalar pct_media = 100*_b[seca_forte]/r(mean)
    eststo k1t_`i'
    keyres K1 "`y'" seca_forte
    di as text "  `y': seca_forte = " as result %8.3f _b[seca_forte] as text " (" as result %7.3f _se[seca_forte] ///
       as text ") N=" as result e(N)
}
esttab k1f_* using "$TEX/T_K1a_dda_escada.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(*.faixa) ///
    mtitles("Weekly mean" "Monthly sum" "Under-5" "Plan C") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("SPEI-6 ladder, acute diarrheal disease (SIVEP-DDA), cases per 100,000") ///
    addnotes("Reference: neutral band. FE: municipality and state x month. SE clustered by municipality.")
esttab k1t_* using "$TEX/T_K1b_dda_cauda.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Weekly mean" "Monthly sum" "Under-5" "Plan C") ///
    scalars("N Observations" "n_mun Municipalities" "pct_media Effect (\% of mean)" "media_dep Mean of dep. var.") sfmt(0 0 2 3) ///
    title("Dry-tail effect on acute diarrheal disease (SIVEP-DDA)")
esttab k1t_*, b(3) se(3) $STAR keep(seca_forte) scalars(N pct_media media_dep)
}
}

*==============================================================================
* BLOCO K2. DDA: ROBUSTEZ E TESTE DE REPORTE
*==============================================================================
* A rede de unidades sentinela cresce no tempo (media de unidades informantes por municipio de
* 4,1 em 2008 a 6,7 em 2024 e 8,6 em 2025). O salto de casos em 2024 mistura seca e expansao da rede.
* As linhas abaixo separam as duas coisas o quanto os dados permitem.
if strpos("$RUN", " K2 ") {
capture noisily {
di _n as text "{hline 78}" _n "K2. DDA - robustez" _n "{hline 78}"
eststo clear
local i = 0
local y dda_casos_sem_r
* (1) base
qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "base" seca_forte
* (2) so meses com >= 4 semanas informadas
qui reghdfe `y' seca_forte if amostra & dda_info4 == 1, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "so_4plus_semanas" seca_forte
* (3) controle: numero medio de unidades informantes
qui reghdfe `y' seca_forte dda_unid_inf_media if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "controle_unidades" seca_forte
* (4) desfecho por unidade informante
qui reghdfe dda_por_unid_r seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "por_unidade" seca_forte
* (5) sem 2020-21 (queda de 34% em 2020)
qui reghdfe `y' seca_forte if amostra & !inrange(ano, 2020, 2021), absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "sem_2020_21" seca_forte
* (6) sem 2025 (registro preliminar)
qui reghdfe `y' seca_forte if amostra & ano <= 2024, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "sem_2025" seca_forte
* (7) sem 2024-25 (salto de 2024 e registro preliminar)
qui reghdfe `y' seca_forte if amostra & ano <= 2023, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "ate_2023" seca_forte
* (8) ponderado pela populacao
qui reghdfe `y' seca_forte [aw=populacao] if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo k2_`i'
keyres K2 "ponderado_pop" seca_forte
* (9) PPML
qui ppmlhdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
capture addst
local ++i
eststo k2_`i'
keyres K2 "ppml" seca_forte
di as text "  PPML: b = " as result %7.4f _b[seca_forte] as text " => " as result %6.1f 100*(exp(_b[seca_forte])-1) as text "%"
esttab k2_* using "$TEX/T_K2a_dda_robustez.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Base" "4+ weeks" "Units ctrl" "Per unit" "No 2020-21" "No 2025" "To 2023" "Pop-wtd" "PPML") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Dry-tail effect on DDA cases: robustness") ///
    addnotes("Dependent variable: weekly mean cases per 100,000 over informed weeks (column 4: per informing unit).")

* teste de reporte: a seca altera quem informa?
eststo clear
local j = 0
foreach r in dda_info4 dda_semanas_info dda_unid_inf_media {
    qui reghdfe `r' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++j
    eststo k2r_`j'
    keyres K2 "reporte_`r'" seca_forte
    di as text "  reporte `r': b = " as result %8.4f _b[seca_forte] as text " (" as result %7.4f _se[seca_forte] as text ")"
}
esttab k2r_* using "$TEX/T_K2b_dda_reporte.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("4+ weeks reported" "Weeks reported" "Informing units") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Does reporting respond to the dry tail? (placebo for attrition)")
}
}

*==============================================================================
* BLOCO K3. DDA: HETEROGENEIDADE (mesmos moderadores do capitulo de mecanismo)
*==============================================================================
if strpos("$RUN", " K3 ") {
capture noisily {
di _n as text "{hline 78}" _n "K3. DDA - heterogeneidade" _n "{hline 78}"
foreach m in $MODS {
    mkx `m'
}
eststo clear
local i = 0
foreach m in $MODS {
    qui reghdfe dda_casos_sem_r seca_forte x_`m' if amostra & !mi(`m'), absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo k3_`i'
    keyres K3 "`m'" x_`m'
    di as text "  `m': b(int)=" as result %7.3f _b[x_`m'] as text " (" as result %6.3f _se[x_`m'] as text ") N=" as result e(N)
}
esttab k3_* using "$TEX/T_K3_dda_heterogeneidade.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte x_*) order(seca_forte x_*) ///
    mtitles("Surface water 2022" "Gross discharge" "Litter in river" "Riverine" "Network coverage 2010" "Shallow well 2022") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("DDA: interactions of the dry tail with the mechanism moderators") ///
    addnotes("Moderators standardized across municipalities and fixed before the sample.")
}
}

*==============================================================================
* BLOCO K4. MALARIA (PPML)
*==============================================================================
* Mais de 75% dos municipio-mes tem zero casos e cerca de 160 municipios nunca registram caso;
* o ppmlhdfe descarta sozinho os municipios sem variacao (separacao). O PPML com exposure(populacao)
* estima a semi-elasticidade da taxa. A seca reduz criadouros: sinal esperado NEGATIVO.
if strpos("$RUN", " K4 ") {
capture noisily {
di _n as text "{hline 78}" _n "K4. Malaria - PPML" _n "{hline 78}"
eststo clear
local i = 0
foreach y in mal_pos_inf mal_pos_vivax_inf mal_pos_falc_inf mal_pos_res mal_pos_inf_pa {
    qui ppmlhdfe `y' seca_forte if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
    capture addst
    estadd scalar pct_efeito = 100*(exp(_b[seca_forte])-1)
    local ++i
    eststo k4_`i'
    keyres K4 "`y'" seca_forte
    di as text "  `y': b = " as result %7.4f _b[seca_forte] as text " (" as result %6.4f _se[seca_forte] ///
       as text ") => " as result %6.1f 100*(exp(_b[seca_forte])-1) as text "%  N=" as result e(N)
}
esttab k4_* using "$TEX/T_K4a_malaria_ppml.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("All, infection" "Vivax" "Falciparum" "All, residence" "Passive + active") ///
    scalars("N Observations" "pct_efeito Effect (\%)") sfmt(0 1) ///
    title("Dry-tail effect on malaria (SIVEP-Malaria), PPML") ///
    addnotes("Positive passive-detection exams excluding cure-verification slides, by month of symptoms; municipality of infection unless noted.")

* escada
eststo clear
local i = 0
foreach y in mal_pos_inf mal_pos_vivax_inf mal_pos_falc_inf {
    qui ppmlhdfe `y' ib5.faixa if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
    local ++i
    eststo k4f_`i'
    foreach f in 1 2 3 4 6 7 8 {
        keyres K4 "`y'_faixa`f'" `f'.faixa
    }
}
esttab k4f_* using "$TEX/T_K4b_malaria_escada.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(*.faixa) ///
    mtitles("All" "Vivax" "Falciparum") ///
    title("SPEI-6 ladder, malaria (PPML; reference: neutral band)")

* versao linear, comparavel as internacoes
eststo clear
local i = 0
foreach y in mal_pos_inf_r mal_pos_vivax_inf_r mal_pos_falc_inf_r mal_pos_res_r {
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    qui summarize `y' if e(sample)
    estadd scalar pct_media = 100*_b[seca_forte]/r(mean)
    local ++i
    eststo k4l_`i'
    keyres K4 "`y'_linear" seca_forte
}
esttab k4l_* using "$TEX/T_K4c_malaria_linear.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("All, infection" "Vivax" "Falciparum" "All, residence") ///
    scalars("N Observations" "n_mun Municipalities" "pct_media Effect (\% of mean)" "media_dep Mean of dep. var.") sfmt(0 0 2 3) ///
    title("Dry-tail effect on malaria, linear (cases per 100,000)")
}
}

*==============================================================================
* BLOCO K5. MALARIA: ROBUSTEZ
*==============================================================================
* Quebras da serie passiva: 2013 (-32%) e 2017 (+55%, surto em Roraima). A passiva + ativa (_pa)
* reproduz o painel do Ministerio. O esforco de testagem pode responder a seca: entra como
* sensibilidade, nao como controle da especificacao principal (variavel pos-tratamento).
if strpos("$RUN", " K5 ") {
capture noisily {
di _n as text "{hline 78}" _n "K5. Malaria - robustez" _n "{hline 78}"
eststo clear
local i = 0
local y mal_pos_inf
qui ppmlhdfe `y' seca_forte if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo k5_`i'
keyres K5 "base" seca_forte
qui ppmlhdfe `y' seca_forte if amostra & uf_sigla != "RR", absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo k5_`i'
keyres K5 "sem_RR" seca_forte
qui ppmlhdfe `y' seca_forte if amostra & ano <= 2016, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo k5_`i'
keyres K5 "2009_2016" seca_forte
qui ppmlhdfe `y' seca_forte if amostra & ano >= 2017, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo k5_`i'
keyres K5 "2017_2025" seca_forte
qui ppmlhdfe `y' seca_forte if amostra & ano <= 2024, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo k5_`i'
keyres K5 "sem_2025" seca_forte
qui ppmlhdfe `y' seca_forte ln_exames if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo k5_`i'
keyres K5 "controle_esforco_testagem" seca_forte
qui ppmlhdfe mal_pos_inf_dtex seca_forte if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo k5_`i'
keyres K5 "data_do_exame" seca_forte
esttab k5_* using "$TEX/T_K5_malaria_robustez.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Base" "No RR" "2009-16" "2017-25" "No 2025" "Testing ctrl" "Exam date") ///
    title("Dry-tail effect on malaria (PPML): robustness") ///
    addnotes("Dependent variable: positive exams by month of symptoms and municipality of infection (column 7: month of exam).")
}
}

postclose PF

*==============================================================================
* BLOCO TK. CONSOLIDACAO
*==============================================================================
if strpos("$RUN", " TK ") {
capture noisily {
di _n as text "{hline 78}" _n "TK. Consolidacao" _n "{hline 78}"
use "$out/resultados_chave_v5_4.dta", clear
list bloco spec term b se p n nclust, noobs sepby(bloco)
export delimited using "$out/resultados_chave_v5_4.csv", replace
}
}

log close
di as text "TCC_modelos_v5_4_dda_malaria.do concluido. Resultados em $out ; tabelas em $TEX"
