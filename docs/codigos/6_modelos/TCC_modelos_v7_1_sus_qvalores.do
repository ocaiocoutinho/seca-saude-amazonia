*==============================================================================
* TCC - Seca do El Nino e internacoes na Amazonia Legal
* v7_1: moderadores de dependencia do SUS (renda e planos) + q-values sem vetores/malaria
*
* PAINEL: painel_final_v6.dta (populacao interpolada) + moderadores_sus_municipio.csv
*         (data\input\heterogeneity), unidos por id_municipio_6 (merge m:1).
* RESULTADOS: $root/data/output/model_results/v7/resultados/
*
* Hipotese (escrita antes de olhar o resultado): onde a populacao depende mais do SUS
* (mais baixa renda, menos planos privados), a seca eleva mais as internacoes registradas
* no SIH, que so contam hospitalizacoes do SUS. Sinais previstos:
*    baixa renda (z_pct_ate_meio_sm_2010)  -> interacao POSITIVA
*    planos privados (z_ln_plano_2010)     -> interacao NEGATIVA
* Sao hipoteses EXPLORATORIAS (entram na familia de moderadores com q-value).
*
* Blocos (global RUN):
*   S1  interacao de cada moderador novo, um por vez (amostra propria e amostra comum)
*   S2  horse race: 6 moderadores originais + renda + planos
*   S3  efeito da cauda seca por tercil de cada moderador novo
*   S4  q-values: familia de desfechos SEM vetoriais e malaria (11) e familia de moderadores (15)
*
* Pacote obrigatorio: reghdfe. Nenhum esttab: as tabelas saem de resultados_chave_v7.dta
* e dos CSVs, e sao montadas fora do Stata.
*==============================================================================

clear all
set more off
set linesize 200
version 17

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
global het    "$root/data/input/heterogeneity"
global res    "$root/data/output/model_results/v7"
if "$DRY" == "1" global res "$DRYDIR"
global out    "$res/resultados"
global LOG    "$res/logs"
cap mkdir "$root/data/output/model_results"
cap mkdir "$res"
cap mkdir "$out"
cap mkdir "$LOG"

global RUN " S1 S2 S3 S4 "
global SPEI   "spei_6_pw"
global ABSORB "id_municipio_6 uf_num#time_m"
global CLUST  "id_municipio_6"
global Y_PRIN "int_infecciosas_intestinais_r"
global Y_SEC  "int_desidr_nutric_r int_respiratorias_r valor_real_r obitos_hospitalares_r"
global Y_FALS "casos_lepto_r"
global Y_PLAC "int_placebo_eletivas_r"
global BASE0 2009
global BASE1 2012
global MODS  "pct_floresta z_secura_base log_pib_pc_pre2008 pct_agua_rede"
global MODS  "$MODS pct_area_ti_consolidada cobertura_esf_pct"

capture log close
log using "$out/log_modelos_v7_1.txt", replace text

capture which reghdfe
if _rc {
    di as error "Pacote obrigatorio ausente: reghdfe (ssc install reghdfe)"
    exit 199
}

*==============================================================================
* PROGRAMAS AUXILIARES (iguais aos do v6)
*==============================================================================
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
    label var x_`v' "Dry tail x `v'"
end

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
* PREPARO
*==============================================================================
* --- moderadores novos (um registro por municipio) -----------------------------
preserve
    import delimited "$het/moderadores_sus_municipio.csv", clear varnames(1) encoding("utf-8")
    keep id_municipio_6 pct_ate_meio_sm_2010 pct_ate_meio_sm_2022 media_2010 ///
         pct_plano_2008 pct_plano_2010 pct_plano_2010_w99 ln_plano_2010
    destring pct_ate_meio_sm_2010 pct_ate_meio_sm_2022 media_2010 pct_plano_2008 ///
         pct_plano_2010 pct_plano_2010_w99 ln_plano_2010, replace force
    tempfile novos
    save `novos'
restore

use "$data/painel_final_v6.dta", clear
merge m:1 id_municipio_6 using `novos', keep(master match) nogenerate

foreach v in $SPEI id_municipio_6 uf_num time_m populacao ano mes {
    capture confirm variable `v'
    if _rc {
        di as error "Variavel obrigatoria ausente: `v'"
        exit 111
    }
}
sort id_municipio_6 time_m
xtset id_municipio_6 time_m

* escada e cauda seca (identicas ao v6)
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

capture drop sim_menos_hosp
gen double sim_menos_hosp = obitos_sim_total_r - obitos_hospitalares_r
label var sim_menos_hosp "SIM total deaths minus in-hospital deaths (rate)"

* variaveis derivadas das coberturas (escolhas para a sanidade dos dados)
*  - renda: parcela de domicilios com renda per capita ate 1/2 SM (Censo 2010, pre-determinada)
*  - planos: ln(1 + % da populacao com plano de assistencia medica, dez/2010); a serie crua e
*    muito assimetrica (mediana 0,8%; p90 6,3%) e tem valores implausiveis em municipios pequenos
capture drop ln_media_2010 ln_plano_2008 out_plano
gen double ln_media_2010 = ln(media_2010)
gen double ln_plano_2008 = ln(1 + pct_plano_2008)
gen byte out_plano = (pct_plano_2010 > 40) if !mi(pct_plano_2010)
qui count if _prim & out_plano == 1
di as text "Municipios com plano > 40% em 2010 (excluidos na robustez): " as result r(N)

foreach v in pct_ate_meio_sm_2010 pct_ate_meio_sm_2022 ln_media_2010 ln_plano_2010 ///
             ln_plano_2008 pct_plano_2010_w99 {
    mkz `v'
}
* moderadores que o v6_2 padronizava no preparo (z_pct_floresta nao existia no v6 e continua fora da familia)
mkz pct_agua_rede
mkz dist_rio_navegavel_km
mkz pct_area_ti_consolidada
qui count if _prim & mi(z_pct_ate_meio_sm_2010)
di as text "Municipios sem renda 2010: " as result r(N)

* moderadores originais na base pre-tratamento (identico ao v6_1)
global ZMODS ""
foreach m of global MODS {
    capture confirm variable `m'
    if _rc {
        di as error "Moderador ausente: `m'"
        exit 111
    }
    capture drop _base zb_`m'
    bysort id_municipio_6: egen double _base = mean(cond(inrange(ano, $BASE0, $BASE1), `m', .))
    qui summarize _base if _prim
    gen double zb_`m' = (_base - r(mean)) / r(sd)
    global ZMODS "$ZMODS zb_`m'"
    drop _base
}
sort id_municipio_6 time_m
xtset id_municipio_6 time_m

* amostra comum do horse race: original (6 moderadores) e ampliada (+ renda e planos)
capture drop amostra_hr amostra_hr8
gen byte amostra_hr = amostra
foreach z of global ZMODS {
    replace amostra_hr = 0 if mi(`z')
}
gen byte amostra_hr8 = amostra_hr & !mi(z_pct_ate_meio_sm_2010) & !mi(z_ln_plano_2010)
qui count if amostra_hr
di as text "Horse race original: " as result r(N)
qui count if amostra_hr8
di as text "Horse race ampliado: " as result r(N)

* correlacoes entre municipios (so para conferencia)
corr z_pct_ate_meio_sm_2010 z_ln_plano_2010 zb_pct_agua_rede zb_log_pib_pc_pre2008 zb_cobertura_esf_pct if _prim

postfile PF str12 bloco str40 spec str40 term double(b se p lo hi n nclust ymean) ///
    using "$out/resultados_chave_v7.dta", replace

*==============================================================================
* S1. UM MODERADOR NOVO POR VEZ
*==============================================================================
if strpos("$RUN", " S1 ") {
capture noisily {
di _n as text "{hline 78}" _n "S1. Renda e planos, um por vez" _n "{hline 78}"
foreach m in z_pct_ate_meio_sm_2010 z_ln_media_2010 z_pct_ate_meio_sm_2022 ///
             z_ln_plano_2010 z_pct_plano_2010_w99 z_ln_plano_2008 {
    mkx `m'
    qui reghdfe $Y_PRIN seca_forte x_`m' if amostra & !mi(`m'), absorb($ABSORB) vce(cluster $CLUST)
    keyres S1 "`m'" x_`m'
    di as text "  `m': b(seca)=" as result %7.3f _b[seca_forte] as text "  b(int)=" as result %7.3f _b[x_`m'] ///
       as text "  p=" as result %5.3f 2*ttail(e(df_r), abs(_b[x_`m']/_se[x_`m'])) as text "  N=" as result e(N)
}
* planos sem os municipios com mais de 40%
mkx z_ln_plano_2010
qui reghdfe $Y_PRIN seca_forte x_z_ln_plano_2010 if amostra & out_plano == 0, absorb($ABSORB) vce(cluster $CLUST)
keyres S1 "plano_sem_outliers" x_z_ln_plano_2010
* renda e planos juntos, amostra propria
mkx z_pct_ate_meio_sm_2010
qui reghdfe $Y_PRIN seca_forte x_z_pct_ate_meio_sm_2010 x_z_ln_plano_2010 if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres S1 "renda_e_plano_r" x_z_pct_ate_meio_sm_2010
keyres S1 "renda_e_plano_p" x_z_ln_plano_2010
* na amostra comum do horse race (mesmas observacoes das colunas de S2)
foreach m in z_pct_ate_meio_sm_2010 z_ln_plano_2010 {
    qui reghdfe $Y_PRIN seca_forte x_`m' if amostra_hr8, absorb($ABSORB) vce(cluster $CLUST)
    keyres S1 "comum_`m'" x_`m'
}
}
}

*==============================================================================
* S2. HORSE RACE: ORIGINAIS + RENDA + PLANOS
*==============================================================================
if strpos("$RUN", " S2 ") {
capture noisily {
di _n as text "{hline 78}" _n "S2. Horse race ampliado" _n "{hline 78}"
local KP ""
foreach m of global MODS {
    capture drop x_zb_`m'
    gen double x_zb_`m' = seca_forte * zb_`m'
    local KP "`KP' x_zb_`m'"
}
mkx z_pct_ate_meio_sm_2010
mkx z_ln_plano_2010

* col1: seis originais (reproduz T4b na amostra comum ampliada)
qui reghdfe $Y_PRIN seca_forte `KP' if amostra_hr8, absorb($ABSORB) vce(cluster $CLUST)
keyres S2 "col1_main" seca_forte
foreach m of global MODS {
    keyres S2 "col1_`m'" x_zb_`m'
}
* col2: + renda
qui reghdfe $Y_PRIN seca_forte `KP' x_z_pct_ate_meio_sm_2010 if amostra_hr8, absorb($ABSORB) vce(cluster $CLUST)
keyres S2 "col2_main" seca_forte
foreach m of global MODS {
    keyres S2 "col2_`m'" x_zb_`m'
}
keyres S2 "col2_renda" x_z_pct_ate_meio_sm_2010
* col3: + planos
qui reghdfe $Y_PRIN seca_forte `KP' x_z_ln_plano_2010 if amostra_hr8, absorb($ABSORB) vce(cluster $CLUST)
keyres S2 "col3_main" seca_forte
foreach m of global MODS {
    keyres S2 "col3_`m'" x_zb_`m'
}
keyres S2 "col3_plano" x_z_ln_plano_2010
* col4: + renda + planos
qui reghdfe $Y_PRIN seca_forte `KP' x_z_pct_ate_meio_sm_2010 x_z_ln_plano_2010 if amostra_hr8, absorb($ABSORB) vce(cluster $CLUST)
keyres S2 "col4_main" seca_forte
foreach m of global MODS {
    keyres S2 "col4_`m'" x_zb_`m'
}
keyres S2 "col4_renda" x_z_pct_ate_meio_sm_2010
keyres S2 "col4_plano" x_z_ln_plano_2010
di as text "  col4: renda=" as result %7.3f _b[x_z_pct_ate_meio_sm_2010] as text "  plano=" as result %7.3f _b[x_z_ln_plano_2010]
* col5: so renda e planos (sem os originais)
qui reghdfe $Y_PRIN seca_forte x_z_pct_ate_meio_sm_2010 x_z_ln_plano_2010 if amostra_hr8, absorb($ABSORB) vce(cluster $CLUST)
keyres S2 "col5_main" seca_forte
keyres S2 "col5_renda" x_z_pct_ate_meio_sm_2010
keyres S2 "col5_plano" x_z_ln_plano_2010
}
}

*==============================================================================
* S3. EFEITO DA CAUDA SECA POR TERCIL
*==============================================================================
if strpos("$RUN", " S3 ") {
capture noisily {
di _n as text "{hline 78}" _n "S3. Efeito por tercil" _n "{hline 78}"
foreach m in z_pct_ate_meio_sm_2010 z_ln_plano_2010 {
    capture drop terc_`m' _tt
    xtile _tt = `m' if _prim, nq(3)
    bysort id_municipio_6: egen byte terc_`m' = max(_tt)
    drop _tt
    sort id_municipio_6 time_m
    xtset id_municipio_6 time_m
    qui levelsof terc_`m', local(niv)
    di as text "  `m': niveis = `niv'"
    qui reghdfe $Y_PRIN ib1.terc_`m'##c.seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    local n = e(N)
    local nc = e(N_clust)
    qui summarize $Y_PRIN if e(sample)
    local ym = r(mean)
    foreach t of local niv {
        if `t' == 1 capture lincom _b[seca_forte]
        else        capture lincom _b[seca_forte] + _b[`t'.terc_`m'#c.seca_forte]
        if !_rc {
            keyv S3 "`m'_terc`t'" "lincom" `=r(estimate)' `=r(se)' `=r(p)' `=r(lb)' `=r(ub)' `n' `nc' `ym'
            di as text "    tercil `t': " as result %8.3f r(estimate) as text " (ep " as result %6.3f r(se) as text ", p " as result %5.3f r(p) as text ")"
        }
        else di as error "    tercil `t': lincom falhou (rc=`_rc')"
    }
}
}
}

*==============================================================================
* S4. q-VALUES (BKY, Anderson 2008)
*==============================================================================
if strpos("$RUN", " S4 ") {
capture noisily {
di _n as text "{hline 78}" _n "S4. q-values" _n "{hline 78}"
* --- familia (a): 11 desfechos secundarios, SEM vetoriais e malaria ---------------
tempname PQ
tempfile pqa
postfile `PQ' str40 hip double(b se p) using `pqa', replace
foreach y in $Y_SEC $Y_FALS $Y_PLAC dda_casos_sem_r ///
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
    count
    if r(N) != 11 di as error "ATENCAO: familia (a) com " r(N) " desfechos, esperado 11"
    sharpq pval
    sort pval
    list hip b se pval qval, noobs
    export delimited using "$out/D12_qvalues_desfechos_v7.csv", replace
restore

* --- familia (b): moderadores (uma interacao por vez), 13 do v6 + renda + planos ----
tempname PM
tempfile pqb
postfile `PM' str40 hip double(b se p) using `pqb', replace
foreach m in z_pct_agua_rede z_agua_rede_censo2010 z_agua_rede_best z_cad_agua_rede_pre z_agua_superficial_censo2022 ///
             z_cad_esg_inadequado_pre z_cad_carga_bruta_pre z_cad_lixo_rio_pre ribeirinho z_dist_rio_navegavel_km ///
             tem_ti z_pct_area_ti_consolidada z_pct_floresta ///
             z_pct_ate_meio_sm_2010 z_ln_plano_2010 {
    capture confirm variable `m'
    if _rc {
        di as error "  moderador ausente: `m'"
        continue
    }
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
    export delimited using "$out/D12_qvalues_moderadores_v7.csv", replace
restore
}
}

postclose PF
di _n as text "Fim v7_1. Resultados em $out"
log close
