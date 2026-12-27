*==============================================================================
* TCC - Seca do El Nino e saude na Amazonia Legal
* Estimacao v5 (parte 5): antecipacao, canais (incidencia x acesso), El Nino como
* agravante e falsificacao
*
* [v6: populacao = serie interpolada entre os Censos 2010 e 2022; populacao_ibge = serie original; todas as taxas recalculadas]
* PAINEL v5: painel_final_v6.dta (2009-2025, 760 municipios x 204 meses = 155.040 obs.)
* ARQUIVO NOVO (16/11/2026). Roda sozinho. Nao altera nenhum arquivo existente.
*
* Blocos (selecione com global RUN; padrao = todos)
*   L1  antecipacao: base (replica o F1 do v5_3) e controle do nivel atual do SPEI
*   L2  antecipacao: parte NAO PREVISTA da seca futura (residuo do SPEI t+k sobre o SPEI ate t),
*       com 3 antecipacoes espacadas e um indice medio (versao corrigida em 16/11/2026)
*   L3  antecipacao: estudo de evento com inicio limpo (sem seca moderada nos 6 meses anteriores)
*   M1  canal 1: internacoes por caso de DDA e o efeito sobre internacoes controlando casos
*   M2  canal 2: local da internacao (ocorrencia menos residencia)
*   M3  canal 3: municipios sem estabelecimento de saude proprio (encaminhamento)
*   M4  canal 4: gravidade das internacoes por diarreia (permanencia, valor, UTI)
*   M5  canal 5: mortes fora do hospital e oferta de estabelecimentos
*   N1  El Nino como agravante (interacao com a fase, com a intensidade e com o ONI)
*   N2  efeito da seca dentro e fora dos meses de El Nino (subamostras)
*   P1  falsificacao: eletivas, respiratorias, desidratacao, causas externas, leptospirose
*   TL  consolidacao
*
* Sinais: o El Nino NAO e instrumento. A estrategia identifica o efeito da seca local;
* o El Nino entra como fonte frequente da seca (N1/N2 testam se ele agrava o dano).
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
global data   "$root/data/output/panel/dta"
global res    "$root/data/output/model_results/v6"
* ensaio (DRY=1): grava numa pasta de teste, sem tocar nos resultados
if "$DRY" == "1" global res "st\dry"
global out    "$res/resultados"
global TEX    "$res/tabelas"
global FIG    "$res/figuras"
global LOG    "$res/logs"
cap mkdir "$res"
cap mkdir "$out"
cap mkdir "$TEX"
cap mkdir "$FIG"
cap mkdir "$LOG"

global RUN " L1 L2 L3 M1 M2 M3 M4 M5 N1 N2 P1 TL "
* TAG: para rodar so alguns blocos sem sobrescrever o dataset de resultados, defina por exemplo
*      global TAG "_L2" antes do RUN (o arquivo vira resultados_chave_v5_5_L2.dta). Padrao: vazio.
global TAG ""

global SPEI   "spei_6_pw"
global ABSORB "id_municipio_6 uf_num#time_m"
global CLUST  "id_municipio_6"
global Y_PRIN "int_infecciosas_intestinais_r"
global STAR   "star(* 0.10 ** 0.05 *** 0.01)"

foreach pk in reghdfe estout ppmlhdfe {
    capture which `pk'
    if _rc {
        di as error "Pacote obrigatorio ausente: `pk'  (ssc install `pk')"
        exit 199
    }
}

capture log close
log using "$LOG/log_modelos_v6_5.txt", replace text

*==============================================================================
* 2. PROGRAMAS AUXILIARES (identicos ao v5_4, mais keyl)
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

* resultado de uma combinacao linear (lincom) para o dataset de resultados-chave
capture program drop keyl
program define keyl
    args bloco spec expr
    qui lincom `expr'
    local b  = r(estimate)
    local se = r(se)
    local p  = 2*normal(-abs(`b'/`se'))
    post PF ("`bloco'") ("`spec'") ("lincom") (`b') (`se') (`p') ///
        (`b'-1.96*`se') (`b'+1.96*`se') (e(N)) (e(N_clust)) (.)
end

*==============================================================================
* 3. PREPARO
*==============================================================================
use "$data/painel_final_v6.dta", clear

foreach v in $SPEI id_municipio_6 uf_num time_m populacao ano mes enso_phase elnino_strength oni ///
             int_infecciosas_intestinais int_infecciosas_intestinais_r ///
             dda_casos dda_casos_sem_r mal_pos_inf ///
             internacoes_total int_por_ocorrencia n_estab_no_municipio n_estab_reportando ///
             dias_infec_intest valor_real_infec_intest valor_uti_infec_intest ///
             obitos_sim_total_r obitos_hospitalares_r obito_infecciosa_intestinal_r ///
             int_placebo_eletivas_r int_respiratorias_r int_desidr_nutric_r int_causas_externas_r casos_lepto_r casos_lepto {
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
capture drop seca_forte umida_forte
gen byte seca_forte  = (faixa <= 2) if !mi(faixa)
gen byte umida_forte = (faixa == 8) if !mi(faixa)
label var seca_forte  "Dry tail (SPEI-6 <= -1.5)"
label var umida_forte "Wet tail (SPEI-6 >= 1.5)"

capture drop tag_faixa n_faixas amostra
bysort id_municipio_6 faixa: gen byte tag_faixa = (_n == 1) if !mi(faixa)
bysort id_municipio_6: egen n_faixas = total(tag_faixa)
drop tag_faixa
gen byte amostra = (n_faixas >= 2)
sort id_municipio_6 time_m
xtset id_municipio_6 time_m
qui count if amostra
di as text "Amostra de estimacao: " as result r(N)

* El Nino
capture drop en en_forte
gen byte en       = (enso_phase == "El Nino")
gen byte en_forte = inlist(elnino_strength, "strong", "very strong")
label var en       "El Nino month (ONI >= 0.5)"
label var en_forte "Strong or very strong El Nino month"
qui count if en
di as text "Meses de El Nino (obs): " as result r(N)

* variaveis do bloco M
capture drop ratio_int_dda fluxo_r share_local perm_media valor_por_int uti_pos sim_menos_hosp
gen double ratio_int_dda = 100*int_infecciosas_intestinais/dda_casos if dda_casos >= 20 & !mi(dda_casos)
qui summarize ratio_int_dda, detail
replace ratio_int_dda = r(p99) if ratio_int_dda > r(p99) & !mi(ratio_int_dda)
gen double fluxo_r      = 1e5*(int_por_ocorrencia - internacoes_total)/populacao
gen double share_local  = int_por_ocorrencia/internacoes_total if internacoes_total >= 10
gen double perm_media   = dias_infec_intest/int_infecciosas_intestinais if int_infecciosas_intestinais > 0
gen double valor_por_int = valor_real_infec_intest/int_infecciosas_intestinais if int_infecciosas_intestinais > 0
gen byte   uti_pos      = (valor_uti_infec_intest > 0) if int_infecciosas_intestinais > 0
gen double sim_menos_hosp = obitos_sim_total_r - obitos_hospitalares_r
label var ratio_int_dda  "A00-A09 admissions per 100 DDA cases (DDA >= 20)"
label var fluxo_r        "Net inflow of admissions (occurrence - residence), per 100k"
label var share_local    "Admissions in municipality hospitals / residents' admissions"
label var perm_media     "Mean length of stay, A00-A09 admissions (days)"
label var valor_por_int  "Mean cost per A00-A09 admission (R$ 2026)"
label var uti_pos        "Any ICU spending among municipality-months with A00-A09 admissions"
label var sim_menos_hosp "SIM deaths minus in-hospital deaths (per 100k)"

capture drop hosp_pre sem_hosp x_semhosp
bysort id_municipio_6: egen double hosp_pre = mean(cond(inrange(ano, 2009, 2012), n_estab_no_municipio, .))
gen byte sem_hosp = (hosp_pre == 0) if !mi(hosp_pre)
bysort id_municipio_6: gen byte _p1 = (_n == 1)
qui count if sem_hosp == 1 & _p1
di as text "Municipios sem estabelecimento proprio em 2009-12: " as result r(N)
drop _p1
gen byte x_semhosp = seca_forte*sem_hosp

postfile PF str12 bloco str40 spec str40 term double(b se p lo hi n nclust ymean) ///
    using "$out/resultados_chave_v5_5$TAG.dta", replace

*==============================================================================
* BLOCO L1. ANTECIPACAO: NIVEL ATUAL DO SPEI
*==============================================================================
* O F1 do v5_3 regride o desfecho na cauda seca de hoje e nas caudas de t+6 a t+12. Como a seca se
* acumula (a autocorrelacao do SPEI-6 e 0,17-0,22 mesmo sem meses em comum), a seca futura carrega
* informacao sobre o grau de secura de hoje. Aqui o nivel atual entra como controle.
forvalues k = 6/12 {
    capture drop sf_f`k'
    gen byte sf_f`k' = F`k'.seca_forte
}
if strpos("$RUN", " L1 ") {
capture noisily {
di _n as text "{hline 78}" _n "L1. Antecipacao: controle do nivel atual" _n "{hline 78}"
eststo clear
* (a) base, igual ao F1
qui reghdfe $Y_PRIN seca_forte sf_f6-sf_f12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo l1_a
foreach k of numlist 6/12 {
    keyres L1 "base_lead`k'" sf_f`k'
}
qui testparm sf_f6-sf_f12
keyv L1 base_conjunto sf_f6_f12 . . `=r(p)' . . `=e(N)' `=e(N_clust)' .
di as text "  (a) base:           b(seca) = " as result %7.3f _b[seca_forte] as text "; conjunto p = " as result %6.3f r(p)
* (b) + SPEI atual (linear e quadratico)
capture drop spei_q
gen double spei_q = $SPEI^2
qui reghdfe $Y_PRIN seca_forte $SPEI spei_q sf_f6-sf_f12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo l1_b
foreach k of numlist 6/12 {
    keyres L1 "spei_lead`k'" sf_f`k'
}
qui testparm sf_f6-sf_f12
keyv L1 spei_conjunto sf_f6_f12 . . `=r(p)' . . `=e(N)' `=e(N_clust)' .
di as text "  (b) + SPEI atual:   b(seca) = " as result %7.3f _b[seca_forte] as text "; conjunto p = " as result %6.3f r(p)
* (c) escada completa de hoje no lugar da cauda
qui reghdfe $Y_PRIN ib5.faixa sf_f6-sf_f12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo l1_c
foreach k of numlist 6/12 {
    keyres L1 "faixa_lead`k'" sf_f`k'
}
qui testparm sf_f6-sf_f12
keyv L1 faixa_conjunto sf_f6_f12 . . `=r(p)' . . `=e(N)' `=e(N_clust)' .
di as text "  (c) escada atual:   conjunto p = " as result %6.3f r(p)
* (d) SPEI atual e seis defasagens
qui reghdfe $Y_PRIN seca_forte $SPEI L(1/6).$SPEI sf_f6-sf_f12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo l1_d
foreach k of numlist 6/12 {
    keyres L1 "lags_lead`k'" sf_f`k'
}
qui testparm sf_f6-sf_f12
keyv L1 lags_conjunto sf_f6_f12 . . `=r(p)' . . `=e(N)' `=e(N_clust)' .
di as text "  (d) + 6 defasagens: conjunto p = " as result %6.3f r(p)
esttab l1_a l1_b l1_c l1_d using "$TEX/T_L1_antecipacao_nivel.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte sf_f6 sf_f7 sf_f8 sf_f9 sf_f10 sf_f11 sf_f12) ///
    mtitles("Base" "+ SPEI" "Ladder" "+ 6 lags") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Anticipation placebo controlling for the current drought level") ///
    addnotes("Leads: dry tail 6 to 12 months ahead. Column 3 replaces the dry tail by the SPEI-6 ladder.")
}
}

*==============================================================================
* BLOCO L2. ANTECIPACAO: PARTE NAO PREVISTA DA SECA FUTURA
*==============================================================================
* Para cada k, o SPEI-6 de t+k e regredido no SPEI de t e nas seis defasagens (com os mesmos efeitos
* fixos). O residuo e a seca futura que o clima de hoje nao anuncia; so ela pode ser um placebo limpo.
if strpos("$RUN", " L2 ") {
capture noisily {
di _n as text "{hline 78}" _n "L2. Antecipacao: seca futura nao prevista" _n "{hline 78}"
forvalues k = 6/12 {
    capture drop spei_f`k' r_f`k'
    gen double spei_f`k' = F`k'.$SPEI
    qui reghdfe spei_f`k' $SPEI L(1/6).$SPEI if amostra, absorb($ABSORB) residuals(r_f`k')
    qui summarize r_f`k'
    di as text "  k=`k': R2 do SPEI futuro sobre o presente = " as result %5.3f e(r2) as text "; dp do residuo = " as result %5.3f r(sd)
}
* Os residuos de k=6..12 sao quase colineares entre si (SPEI-6 de meses vizinhos compartilham cinco meses),
* o que travava o reghdfe ("variance matrix highly singular"). Duas saidas: tres antecipacoes espacadas
* (6, 9 e 12 meses) e um indice unico, a media dos sete residuos padronizados.
forvalues k = 6/12 {
    capture drop rz_f`k'
    qui summarize r_f`k'
    gen double rz_f`k' = (r_f`k' - r(mean))/r(sd)
}
capture drop rz_med nmiss_rz
egen byte nmiss_rz = rowmiss(rz_f6 rz_f7 rz_f8 rz_f9 rz_f10 rz_f11 rz_f12)
egen double rz_med = rowmean(rz_f6 rz_f7 rz_f8 rz_f9 rz_f10 rz_f11 rz_f12) if nmiss_rz == 0
qui summarize rz_med
replace rz_med = (rz_med - r(mean))/r(sd)
label var rz_med "Unexpected future SPEI, mean of k=6..12 (z)"
eststo clear
qui reghdfe $Y_PRIN seca_forte rz_f6 rz_f9 rz_f12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo l2_a
foreach k of numlist 6 9 12 {
    keyres L2 "resid_lead`k'" rz_f`k'
}
qui testparm rz_f6 rz_f9 rz_f12
keyv L2 resid_conjunto rz_f6_9_12 . . `=r(p)' . . `=e(N)' `=e(N_clust)' .
di as text "  seca futura nao prevista (k=6,9,12): conjunto p = " as result %6.3f r(p)
qui reghdfe $Y_PRIN seca_forte rz_med if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo l2_c
keyres L2 resid_media rz_med
di as text "  indice medio de seca futura nao prevista: b = " as result %7.3f _b[rz_med] as text " (" as result %6.3f _se[rz_med] as text ")"
* o mesmo com a cauda seca futura "inesperada" (residuo abaixo de -1 dp)
forvalues k = 6/12 {
    capture drop ru_f`k'
    qui summarize r_f`k'
    gen byte ru_f`k' = (r_f`k' < -r(sd)) if !mi(r_f`k')
}
qui reghdfe $Y_PRIN seca_forte ru_f6-ru_f12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo l2_b
foreach k of numlist 6/12 {
    keyres L2 "inesp_lead`k'" ru_f`k'
}
qui testparm ru_f6-ru_f12
keyv L2 inesp_conjunto ru_f6_ru_f12 . . `=r(p)' . . `=e(N)' `=e(N_clust)' .
di as text "  seca futura inesperada (< -1 dp): conjunto p = " as result %6.3f r(p)
esttab l2_a l2_c l2_b using "$TEX/T_L2_antecipacao_inesperada.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte rz_f* rz_med ru_f*) ///
    mtitles("Unexpected SPEI, k=6,9,12 (z)" "Unexpected SPEI, mean (z)" "Unexpected dry shock (< -1 sd)") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Anticipation placebo with the unpredictable part of future drought") ///
    addnotes("Residual of SPEI-6 at t+k on SPEI-6 at t and six lags, with the same fixed effects.")
}
}

*==============================================================================
* BLOCO L3. ESTUDO DE EVENTO COM INICIO LIMPO
*==============================================================================
* Inicio limpo: o municipio entra na cauda seca em t e nao estava em seca moderada (SPEI-6 > limiar)
* em nenhum dos seis meses anteriores. Referencia: k = -1. Controles: municipios sem inicio limpo.
if strpos("$RUN", " L3 ") {
capture noisily {
di _n as text "{hline 78}" _n "L3. Estudo de evento com inicio limpo" _n "{hline 78}"
foreach thr in 1 05 {
    local c = cond("`thr'" == "1", -1, -0.5)
    capture drop pmin on0 tcl lastcl nextcl kn kl evk evsamp hascl
    gen double pmin = min(L1.$SPEI, L2.$SPEI, L3.$SPEI, L4.$SPEI, L5.$SPEI, L6.$SPEI) if !mi(L6.$SPEI)
    gen byte on0 = (seca_forte == 1 & L1.seca_forte == 0 & pmin > `c' & !mi(pmin))
    qui count if on0
    di as text "  limiar " as result `c' as text ": inicios limpos = " as result r(N)
    gen double tcl = time_m if on0
    sort id_municipio_6 time_m
    gen double lastcl = tcl
    by id_municipio_6: replace lastcl = lastcl[_n-1] if mi(lastcl) & _n > 1
    gen double nextcl = tcl
    gsort id_municipio_6 -time_m
    by id_municipio_6: replace nextcl = nextcl[_n-1] if mi(nextcl) & _n > 1
    sort id_municipio_6 time_m
    gen double kn = time_m - nextcl
    gen double kl = time_m - lastcl
    gen double evk = .
    replace evk = kn if inrange(kn, -12, 0)
    replace evk = kl if mi(evk) & inrange(kl, 1, 6)
    bysort id_municipio_6: egen byte hascl = max(on0)
    gen byte evsamp = (!mi(evk) | hascl == 0) & amostra
    forvalues j = 2/12 {
        capture drop evm`j'
        gen byte evm`j' = (evk == -`j') if evsamp
        replace evm`j' = 0 if mi(evm`j') & evsamp
    }
    forvalues j = 0/6 {
        capture drop evp`j'
        gen byte evp`j' = (evk == `j') if evsamp
        replace evp`j' = 0 if mi(evp`j') & evsamp
    }
    qui reghdfe $Y_PRIN evm2-evm12 evp0-evp6 if evsamp, absorb($ABSORB) vce(cluster $CLUST)
    addst
    eststo l3_`thr'
    qui testparm evm2-evm12
    local pp = r(p)
    keyv L3 "pretrend_`thr'" evm2_evm12 . . `pp' . . `=e(N)' `=e(N_clust)' .
    di as text "  limiar `c': pre-tendencia (k=-12..-2) p = " as result %6.4f `pp'
    foreach j of numlist 2 3 4 5 6 8 10 12 {
        keyres L3 "ev`thr'_m`j'" evm`j'
    }
    foreach j of numlist 0 1 2 3 4 5 6 {
        keyres L3 "ev`thr'_p`j'" evp`j'
        di as text "    k=+`j': " as result %7.3f _b[evp`j'] as text " (" as result %6.3f _se[evp`j'] as text ")"
    }
}
esttab l3_1 l3_05 using "$TEX/T_L3_evento_limpo.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(evm* evp*) ///
    mtitles("Clean onset (SPEI > -1 in the prior 6 months)" "Clean onset (SPEI > -0.5)") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Event study around clean drought onsets (reference: k = -1)") ///
    addnotes("Controls: municipalities with no clean onset. FE: municipality and state x month.")
}
}

*==============================================================================
* BLOCO M1. CANAL 1: INTERNACOES POR CASO DE DDA
*==============================================================================
* Se a seca aumenta so a internacao (e nao os casos), a razao internacao/caso sobe.
if strpos("$RUN", " M1 ") {
capture noisily {
di _n as text "{hline 78}" _n "M1. Canal 1: razao internacao/caso" _n "{hline 78}"
eststo clear
qui reghdfe ratio_int_dda seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo m1_a
keyres M1 razao_int_100casos seca_forte
di as text "  internacoes por 100 casos de DDA: b = " as result %8.3f _b[seca_forte] as text " (" as result %7.3f _se[seca_forte] as text ")"
* mesma amostra do DDA: sem e com o controle de casos
qui reghdfe $Y_PRIN seca_forte if amostra & !mi(dda_casos_sem_r), absorb($ABSORB) vce(cluster $CLUST)
addst
eststo m1_b
keyres M1 A00A09_amostra_dda seca_forte
qui reghdfe $Y_PRIN seca_forte dda_casos_sem_r if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo m1_c
keyres M1 A00A09_ctrl_casos seca_forte
keyres M1 casos_dda_coef dda_casos_sem_r
qui reghdfe dda_casos_sem_r seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo m1_d
keyres M1 dda_casos seca_forte
esttab m1_a m1_b m1_c m1_d using "$TEX/T_M1_internacao_por_caso.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte dda_casos_sem_r) ///
    mtitles("Adm. per 100 DDA cases" "A00-A09 (DDA sample)" "A00-A09 + DDA control" "DDA cases") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Channel 1: admissions per diarrhea case") ///
    addnotes("Column 1 keeps municipality-months with at least 20 DDA cases and winsorizes at the 99th percentile.")
}
}

*==============================================================================
* BLOCO M2. CANAL 2: LOCAL DA INTERNACAO
*==============================================================================
* fluxo_r = internacoes ocorridas nos hospitais do municipio menos internacoes de seus residentes
* (todas as causas). Se a seca isola ou encaminha, o fluxo liquido e a fracao local mudam.
if strpos("$RUN", " M2 ") {
capture noisily {
di _n as text "{hline 78}" _n "M2. Canal 2: local da internacao" _n "{hline 78}"
eststo clear
foreach y in fluxo_r share_local {
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    eststo m2_`y'
    keyres M2 "`y'" seca_forte
    di as text "  `y': b = " as result %8.4f _b[seca_forte] as text " (" as result %7.4f _se[seca_forte] as text ")"
}
* so municipios com hospital proprio, onde a fracao local faz sentido
qui reghdfe share_local seca_forte if amostra & sem_hosp == 0, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo m2_com
keyres M2 share_local_com_hosp seca_forte
esttab m2_fluxo_r m2_share_local m2_com using "$TEX/T_M2_local_internacao.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Net inflow per 100k" "Local share" "Local share (own hospital)") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Channel 2: where admissions happen (all causes)")
}
}

*==============================================================================
* BLOCO M3. CANAL 3: MUNICIPIOS SEM ESTABELECIMENTO PROPRIO
*==============================================================================
* Municipios sem estabelecimento de saude em 2009-2012 dependem de encaminhamento. Se a seca eleva a
* internacao mais onde o acesso e mais dificil (e a incidencia nao muda), o canal e acesso.
if strpos("$RUN", " M3 ") {
capture noisily {
di _n as text "{hline 78}" _n "M3. Canal 3: sem estabelecimento proprio" _n "{hline 78}"
eststo clear
local i = 0
foreach y in $Y_PRIN dda_casos_sem_r {
    qui reghdfe `y' seca_forte x_semhosp if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo m3_`i'
    keyres M3 "`y'_seca" seca_forte
    keyres M3 "`y'_x_semhosp" x_semhosp
    di as text "  `y': seca = " as result %7.3f _b[seca_forte] as text "; x sem hospital = " as result %7.3f _b[x_semhosp] as text " (" as result %6.3f _se[x_semhosp] as text ")"
}
esttab m3_1 m3_2 using "$TEX/T_M3_sem_hospital.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte x_semhosp) ///
    mtitles("A00-A09 admissions" "DDA cases") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Channel 3: municipalities without a health facility of their own") ///
    addnotes("sem\_hosp = no facility in the municipality on average over 2009-2012 (231 of 760).")
}
}

*==============================================================================
* BLOCO M4. CANAL 4: GRAVIDADE DAS INTERNACOES POR DIARREIA
*==============================================================================
if strpos("$RUN", " M4 ") {
capture noisily {
di _n as text "{hline 78}" _n "M4. Canal 4: gravidade" _n "{hline 78}"
eststo clear
local i = 0
foreach y in perm_media valor_por_int uti_pos {
    qui reghdfe `y' seca_forte if amostra & int_infecciosas_intestinais > 0, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo m4_`i'
    keyres M4 "`y'" seca_forte
    di as text "  `y': b = " as result %9.4f _b[seca_forte] as text " (" as result %8.4f _se[seca_forte] as text ") N = " as result e(N)
}
esttab m4_* using "$TEX/T_M4_gravidade.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Length of stay (days)" "Cost per admission" "Any ICU spending") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Channel 4: severity of diarrheal admissions") ///
    addnotes("Municipality-months with at least one A00-A09 admission.")
}
}

*==============================================================================
* BLOCO M5. CANAL 5: MORTES FORA DO HOSPITAL E OFERTA
*==============================================================================
if strpos("$RUN", " M5 ") {
capture noisily {
di _n as text "{hline 78}" _n "M5. Canal 5: mortes fora do hospital e oferta" _n "{hline 78}"
eststo clear
local i = 0
foreach y in sim_menos_hosp obito_infecciosa_intestinal_r {
    qui reghdfe `y' seca_forte if amostra & ano <= 2024, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo m5_`i'
    keyres M5 "`y'" seca_forte
    di as text "  `y': b = " as result %8.4f _b[seca_forte] as text " (" as result %7.4f _se[seca_forte] as text ")"
}
qui reghdfe n_estab_reportando seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo m5_`i'
keyres M5 n_estab_reportando seca_forte
qui reghdfe n_estab_reportando seca_forte if amostra & sem_hosp == 0, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo m5_`i'
keyres M5 n_estab_com_hospital seca_forte
esttab m5_* using "$TEX/T_M5_obitos_oferta.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("SIM minus hospital deaths" "SIM intestinal deaths" "Reporting facilities" "Reporting fac. (own hospital)") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Channel 5: deaths outside hospital and supply") ///
    addnotes("SIM columns restricted to 2009-2024.")
}
}

*==============================================================================
* BLOCO N1. EL NINO COMO AGRAVANTE
*==============================================================================
* O efeito principal do El Nino (por mes) e absorvido pelo efeito fixo UF x mes. Identificados sao:
* b(seca) = efeito da seca fora do El Nino; b(x_en) = dano adicional em meses de El Nino.
if strpos("$RUN", " N1 ") {
capture noisily {
di _n as text "{hline 78}" _n "N1. El Nino como agravante" _n "{hline 78}"
capture drop x_en x_enf x_oni
gen double x_en  = seca_forte*en
gen double x_enf = seca_forte*en_forte
gen double x_oni = seca_forte*oni
label var x_en  "Dry tail x El Nino month"
label var x_enf "Dry tail x strong El Nino month"
label var x_oni "Dry tail x ONI"
eststo clear
local i = 0
foreach y in $Y_PRIN dda_casos_sem_r {
    qui reghdfe `y' seca_forte x_en if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo n1_`i'
    keyres N1 "`y'_seca" seca_forte
    keyres N1 "`y'_x_en" x_en
    keyl N1 "`y'_total_en" "seca_forte + x_en"
    di as text "  `y': seca fora do El Nino = " as result %7.3f _b[seca_forte] as text "; adicional no El Nino = " as result %7.3f _b[x_en] as text " (" as result %6.3f _se[x_en] as text ")"
}
* contagens com PPML
qui ppmlhdfe int_infecciosas_intestinais seca_forte x_en if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo n1_`i'
keyres N1 ppml_A00A09_seca seca_forte
keyres N1 ppml_A00A09_x_en x_en
qui ppmlhdfe mal_pos_inf seca_forte x_en if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
local ++i
eststo n1_`i'
keyres N1 ppml_malaria_seca seca_forte
keyres N1 ppml_malaria_x_en x_en
* intensidade (forte/muito forte) e ONI continuo
qui reghdfe $Y_PRIN seca_forte x_en x_enf if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo n1_`i'
keyres N1 A00A09_x_en_com_forte x_en
keyres N1 A00A09_x_enf x_enf
qui reghdfe $Y_PRIN seca_forte x_oni if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo n1_`i'
keyres N1 A00A09_x_oni x_oni
esttab n1_* using "$TEX/T_N1_elnino_agravante.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte x_en x_enf x_oni) ///
    mtitles("A00-A09" "DDA" "A00-A09 (PPML)" "Malaria (PPML)" "A00-A09, strong" "A00-A09, ONI") ///
    title("Does El Nino aggravate the effect of drought?") ///
    addnotes("El Nino month: ONI >= 0.5. Main effect of El Nino absorbed by state x month FE. PPML columns use population as exposure.")
* participacao da seca em meses de El Nino
qui summarize seca_forte if en == 1
local s1 = r(mean)
qui summarize seca_forte if en == 0
local s0 = r(mean)
di as text "  share of dry-tail municipality-months: El Nino " as result %5.3f `s1' as text " vs other " as result %5.3f `s0'
}
}

*==============================================================================
* BLOCO N2. SECA DENTRO E FORA DO EL NINO (SUBAMOSTRAS)
*==============================================================================
if strpos("$RUN", " N2 ") {
capture noisily {
di _n as text "{hline 78}" _n "N2. Seca dentro e fora do El Nino" _n "{hline 78}"
eststo clear
local i = 0
foreach y in $Y_PRIN dda_casos_sem_r {
    foreach e in 1 0 {
        qui reghdfe `y' seca_forte if amostra & en == `e', absorb($ABSORB) vce(cluster $CLUST)
        addst
        local ++i
        eststo n2_`i'
        keyres N2 "`y'_en`e'" seca_forte
        di as text "  `y', El Nino = `e': b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ") N = " as result e(N)
    }
}
esttab n2_* using "$TEX/T_N2_elnino_subamostras.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("A00-A09, El Nino" "A00-A09, other" "DDA, El Nino" "DDA, other") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Effect of the dry tail inside and outside El Nino months")
}
}

*==============================================================================
* BLOCO P1. FALSIFICACAO
*==============================================================================
* Placebo: eletivas. Sem canal hidrico: causas externas. Nulos esperados: respiratorias e desidratacao.
* Sinal oposto: leptospirose (doenca de enchente), com as duas caudas.
if strpos("$RUN", " P1 ") {
capture noisily {
di _n as text "{hline 78}" _n "P1. Falsificacao" _n "{hline 78}"
eststo clear
local i = 0
foreach y in $Y_PRIN int_placebo_eletivas_r int_respiratorias_r int_desidr_nutric_r int_causas_externas_r casos_lepto_r {
    qui reghdfe `y' seca_forte umida_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    qui summarize `y' if e(sample)
    estadd scalar pct_media = 100*_b[seca_forte]/r(mean)
    local ++i
    eststo p1_`i'
    keyres P1 "`y'_seca" seca_forte
    keyres P1 "`y'_umida" umida_forte
    di as text "  `y': seca = " as result %8.3f _b[seca_forte] as text " (" as result %7.3f _se[seca_forte] as text "); umida = " as result %8.3f _b[umida_forte] as text " (" as result %7.3f _se[umida_forte] as text ")"
}
esttab p1_* using "$TEX/T_P1_falsificacao.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte umida_forte) ///
    mtitles("A00-A09" "Elective" "Respiratory" "Dehydration" "External causes" "Leptospirosis") ///
    scalars("N Observations" "n_mun Municipalities" "pct_media Dry-tail effect (\% of mean)" "media_dep Mean of dep. var.") sfmt(0 0 2 3) ///
    title("Falsification outcomes: dry tail and wet tail") ///
    addnotes("Elective admissions are the placebo; external causes (S00-T98) have no water channel; leptospirosis should rise in the wet tail.")
* escadas completas para as tres principais
eststo clear
local i = 0
foreach y in int_placebo_eletivas_r int_causas_externas_r casos_lepto_r {
    qui reghdfe `y' ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo p1f_`i'
    foreach f in 1 2 3 4 6 7 8 {
        keyres P1 "`y'_faixa`f'" `f'.faixa
    }
}
esttab p1f_* using "$TEX/T_P1b_falsificacao_escada.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(*.faixa) ///
    mtitles("Elective" "External causes" "Leptospirosis") ///
    title("SPEI-6 ladder for the falsification outcomes (reference: neutral band)")
* leptospirose em contagem
qui ppmlhdfe casos_lepto seca_forte umida_forte if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
keyres P1 lepto_ppml_seca seca_forte
keyres P1 lepto_ppml_umida umida_forte
di as text "  leptospirose PPML: seca = " as result %7.3f _b[seca_forte] as text "; umida = " as result %7.3f _b[umida_forte]
}
}

postclose PF

*==============================================================================
* BLOCO TL. CONSOLIDACAO
*==============================================================================
if strpos("$RUN", " TL ") {
capture noisily {
di _n as text "{hline 78}" _n "TL. Consolidacao" _n "{hline 78}"
use "$out/resultados_chave_v5_5$TAG.dta", clear
list bloco spec term b se p n nclust, noobs sepby(bloco)
export delimited using "$out/resultados_chave_v5_5$TAG.csv", replace
}
}

log close
di as text "TCC_modelos_v5_5_canais_antecipacao.do concluido. Resultados em $out ; tabelas em $TEX"
