*==============================================================================
* TCC - Seca do El Nino e internacoes na Amazonia Legal
* Estimacao v5 (parte 3): cota de rio + mecanismo (Blocos F, G, I, TJ; SIA removido)
* [v6: populacao = serie interpolada entre os Censos 2010 e 2022; populacao_ibge = serie original; todas as taxas recalculadas]
* PAINEL v5: painel_final_v6.dta = v4 restrito a 2009-2025 (760 municipios x 204 meses = 155.040 obs.)
* mais as variaveis do SIVEP-DDA (dda_*) e do SIVEP-Malaria (mal_*). 2008 sai porque o SIH esta
* truncado ate nov/2008. Resultados em $root/data/output/model_results/v6.
*
* Arquivo NOVO. Nao substitui TCC_modelos_v3.do; reaproveita seus globals,
* a funcao escada e a definicao de amostra. Le painel_final_v6.dta
* (164.160 linhas x 402 colunas: v3 + cota do rio (ANA/SNIRH) + SIA/SUS).
*
* Blocos (selecione com global RUN; padrao = todos)
*   F1  placebo de antecipacao com janelas disjuntas (k=6..12)
*   F2  EF de bacia agregada (bacia2/bacia3 x mes), sem cobacia#time_m
*   F3  duracao: SPEI-6/12/24 e defasagens de def_pw
*   G1  validacao externa do SPEI pela cota (capitulo de dados)
*   G2  escada de cota
*   G3  corrida SPEI x cota
*   G4  isolamento prolongado (z_cota_min6m / z_cota_media6m)
*   G5  interacoes de isolamento
*   G6  falsificacao com a cota (leptospirose, vetoriais, eletivas)
*   I1  tabela principal de mecanismo (exposicao)
*   I2  carga e fonte juntas
*   I3  qualidade da conexao
*   TJ  consolidacao (log resumo + dataset de resultados-chave)
*
* Pacotes: reghdfe estout (obrigatorios); ppmlhdfe nao e usado neste arquivo.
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

global RUN " F1 F2 F3 G1 G2 G3 G4 G5 G6 I1 I2 I3 TJ "

* --- mesmas convencoes do v3 -------------------------------------------------
global SPEI   "spei_6_pw"
global ABSORB "id_municipio_6 uf_num#time_m"
global CLUST  "id_municipio_6"
global Y_PRIN "int_infecciosas_intestinais_r"
global Y_SEC  "int_desidr_nutric_r int_respiratorias_r valor_real_r obitos_hospitalares_r"
global Y_FALS "casos_lepto_r"
global Y_PLAC "int_placebo_eletivas_r"
global Y_TODOS "$Y_PRIN $Y_SEC $Y_FALS $Y_PLAC"
global ANO_BASE 2026
global STAR "star(* 0.10 ** 0.05 *** 0.01)"

foreach pk in reghdfe estout {
    capture which `pk'
    if _rc {
        di as error "Pacote obrigatorio ausente: `pk'  (ssc install `pk')"
        exit 199
    }
}

capture log close
log using "$out/log_modelos_v6.txt", replace text

*==============================================================================
* 2. PROGRAMAS AUXILIARES (identicos ao v3)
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

* mesmo consertador de q-values do v3 (nao usado neste arquivo, mantido por paridade)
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

foreach v in $SPEI id_municipio_6 uf_num time_m populacao ano mes cobacia ///
             z_cota z_cota_min6m z_cota_media6m cota_baixa cota_muito_baixa ///
             dist_estacao_km estacao_e_2a_opcao estacao_area_dren_use cota_n_dias ///
             mal_pos_inf_r dda_casos_sem_r {
    capture confirm variable `v'
    if _rc {
        di as error "Variavel obrigatoria ausente: `v'"
        exit 111
    }
}

* mesorregiao (IBGE), reaproveitada do v3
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

* funcao escada e cauda seca (identicas ao v3)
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

* --- escada simetrica para z_cota (F2/G2), mesmos cortes do SPEI ------------
capture drop faixa_cota
gen byte faixa_cota = .
replace faixa_cota = 1 if z_cota <= -2 & !mi(z_cota)
replace faixa_cota = 2 if z_cota >  -2   & z_cota <= -1.5
replace faixa_cota = 3 if z_cota >  -1.5 & z_cota <= -1
replace faixa_cota = 4 if z_cota >  -1   & z_cota <= -0.5
replace faixa_cota = 5 if z_cota >  -0.5 & z_cota <   0.5
replace faixa_cota = 6 if z_cota >=  0.5 & z_cota <   1
replace faixa_cota = 7 if z_cota >=  1   & z_cota <   1.5
replace faixa_cota = 8 if z_cota >=  1.5 & !mi(z_cota)
label values faixa_cota lfaixa

* --- amostra da cota (Bloco G): estacao proxima e com boa cobertura mensal --
capture drop amostra_cota amostra_cota50
gen byte amostra_cota   = amostra & dist_estacao_km <  100 & !mi(dist_estacao_km) & cota_n_dias >= 15 & !mi(cota_n_dias)
gen byte amostra_cota50 = amostra & dist_estacao_km <   50 & !mi(dist_estacao_km) & cota_n_dias >= 15 & !mi(cota_n_dias)
qui count if amostra_cota
di as text "Amostra de cota (<100km): " as result r(N)
qui count if amostra_cota50
di as text "Amostra de cota (<50km): " as result r(N)

* --- moderadores padronizados usados no bloco I que nao vem prontos --------
capture confirm variable z_agua_poco_raso_censo2022
if _rc mkz agua_poco_raso_censo2022
capture confirm variable z_agua_rede_interna_censo2010
if _rc mkz agua_rede_interna_censo2010

global STAR "star(* 0.10 ** 0.05 *** 0.01)"
postfile PF str12 bloco str40 spec str40 term double(b se p lo hi n nclust ymean) ///
    using "$out/resultados_chave_v5.dta", replace

*==============================================================================
* BLOCO F1. PLACEBO DE ANTECIPACAO COM JANELAS DISJUNTAS
*==============================================================================
if strpos("$RUN", " F1 ") {
capture noisily {
di _n as text "{hline 78}" _n "F1. Placebo de antecipacao (janelas disjuntas, k=6..12)" _n "{hline 78}"

sort id_municipio_6 time_m
forvalues k = 6/12 {
    capture drop sf_f`k'
    by id_municipio_6: gen sf_f`k' = seca_forte[_n+`k']
}
qui reghdfe $Y_PRIN seca_forte sf_f6-sf_f12 if amostra, ///
    absorb($ABSORB) vce(cluster $CLUST)
eststo clear
eststo f1_main
addst
foreach k of numlist 6/12 {
    keyres F1 lead`k' sf_f`k'
    di as text "  lead k=`k': b=" as result %7.3f _b[sf_f`k'] as text " (" as result %6.3f _se[sf_f`k'] as text ")"
}
qui testparm sf_f6-sf_f12
local pjoint = r(p)
di as text "Teste conjunto (k=6..12): F=" as result %7.3f r(F) as text " p=" as result %6.4f `pjoint'
keyv F1 joint_test sf_f6_f12 . . `pjoint' . . `=e(N)' `=e(N_clust)' .

esttab f1_main using "$TEX/T_F1_placebo_disjunto.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte sf_f6 sf_f7 sf_f8 sf_f9 sf_f10 sf_f11 sf_f12) ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Placebo de antecipacao com lideranças de janela disjunta (k=6 a 12)") ///
    addnotes("Teste conjunto sf\_f6-sf\_f12: p=" + string(`pjoint', "%5.3f") + "." ///
             "FE: municipio e UF x mes. EP clusterizado por municipio.")

* pre-tendencias do event study apenas para k <= -6 (usa a construcao de onset do v3)
capture drop tclean lastcl nextcl kl kn evk evsamp hascl lastons prevons clean tcl
gen double tclean = time_m if onset == 1
sort id_municipio_6 time_m
gen double lastons = tclean
by id_municipio_6: replace lastons = lastons[_n-1] if mi(lastons) & _n > 1
gen double prevons = .
by id_municipio_6: replace prevons = lastons[_n-1] if _n > 1
gen byte clean = (onset == 1) & (mi(prevons) | (time_m - prevons > 12))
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
replace evk = kn if inrange(kn, -12, 0)
replace evk = kl if mi(evk) & inrange(kl, 1, 12)
bysort id_municipio_6: egen byte hascl = max(clean)
gen byte evsamp = (!mi(evk) | hascl == 0) & amostra
forvalues j = 6/12 {
    capture drop evm`j'
    gen byte evm`j' = (evk == -`j') if evsamp
    replace evm`j' = 0 if mi(evm`j') & evsamp
}
qui reghdfe $Y_PRIN evm6-evm12 if evsamp, absorb($ABSORB) vce(cluster $CLUST)
qui testparm evm6-evm12
di as text "Pre-tendencias k<=-6 (event study, janela disjunta): p=" as result %6.4f r(p)
keyv F1 pretrend_k6_12 evm6_evm12 . . `=r(p)' . . `=e(N)' `=e(N_clust)' .

* figura de autocorrelacao: SPEI-6 e cauda seca, k=-12 a 12, sombra |k|<=5
preserve
    sort id_municipio_6 time_m
    tempname AC
    tempfile acdat
    postfile `AC' k corr_spei corr_tail using `acdat', replace
    forvalues k = -12/12 {
        capture drop spei_lead
        capture drop spei_lag
        capture drop tail_lead
        capture drop tail_lag
        if `k' >= 0 {
            by id_municipio_6: gen double spei_lead = $SPEI[_n+`k']
            by id_municipio_6: gen double tail_lead = seca_forte[_n+`k']
            qui corr $SPEI spei_lead
            local cs = r(rho)
            qui corr seca_forte tail_lead
            local ct = r(rho)
        }
        else {
            local kk = -`k'
            by id_municipio_6: gen double spei_lag = $SPEI[_n-`kk']
            by id_municipio_6: gen double tail_lag = seca_forte[_n-`kk']
            qui corr $SPEI spei_lag
            local cs = r(rho)
            qui corr seca_forte tail_lag
            local ct = r(rho)
        }
        post `AC' (`k') (`cs') (`ct')
    }
    postclose `AC'
    use `acdat', clear
    twoway (rarea corr_spei corr_spei k if inrange(k,-5,5), color(navy%15) lwidth(none)) ///
           (line corr_spei k, lcolor(navy) lwidth(medthick)) ///
           (line corr_tail k, lcolor(maroon) lpattern(dash) lwidth(medthick)), ///
        yline(0, lcolor(gs10)) xline(-5.5 5.5, lpattern(dash) lcolor(gs12)) ///
        xtitle("Defasagem k (meses)") ytitle("Autocorrelacao") ///
        legend(order(2 "corr(SPEI-6_t, SPEI-6_t+k)" 3 "corr(cauda seca_t, cauda seca_t+k)") size(small)) ///
        graphregion(color(white))
    graph export "$FIG/F_autocorr_spei_v5.png", replace width(2000)
    export delimited using "$out/F1_autocorr.csv", replace
restore
}
}

*==============================================================================
* BLOCO F2. EF DE BACIA AGREGADA
*==============================================================================
if strpos("$RUN", " F2 ") {
capture noisily {
di _n as text "{hline 78}" _n "F2. Estrutura de EF: bacia agregada" _n "{hline 78}"

capture drop ottob2 ottob3 bacia2 bacia3
gen str2 ottob2 = substr(string(cobacia), 1, 2)
gen str3 ottob3 = substr(string(cobacia), 1, 3)
egen bacia2 = group(ottob2)
egen bacia3 = group(ottob3)
qui tab bacia2
di as text "bacia2: " as result r(r) as text " grupos"
qui tab bacia3
di as text "bacia3: " as result r(r) as text " grupos"

eststo clear
local i = 0
local nfull = 0
foreach spec in "time_m" "uf_num#time_m" "meso_id#time_m" "bacia2#time_m" "bacia3#time_m" {
    capture noisily {
        qui reghdfe $Y_PRIN seca_forte if amostra, absorb(id_municipio_6 `spec') vce(cluster $CLUST)
        if `i' == 0 local nfull = e(N)
        local pctloss = 100*(1 - e(N)/`nfull')
        addst
        local ++i
        estadd local fe "id_municipio_6 `spec'"
        estadd scalar pct_loss = `pctloss'
        eststo f2_`i'
        keyres F2 "`spec'" seca_forte
        di as text "  `spec': b=" as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] ///
           as text ") N=" as result e(N) as text " clusters=" as result e(N_clust) ///
           as text " perda=" as result %5.1f `pctloss' as text "%"
    }
}
esttab f2_* using "$TEX/T_F2_estrutura_EF.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte) ///
    mtitles("Mes" "UF x mes (baseline)" "Mesorregiao x mes" "Bacia2 x mes" "Bacia3 x mes") ///
    scalars("N Observations" "n_mun Municipalities" "pct_loss Sample loss vs. col.1 (\%)" "media_dep Mean of dep. var.") sfmt(0 0 1 3) ///
    title("Dry-tail effect under progressively finer space-time fixed effects") ///
    addnotes("cobacia\#time\_m (572 basins) is degenerate (up to 123,552 cells, N drops to 65,880, 305 clusters," ///
             "60\% singletons) and is not reported. bacia2/bacia3 aggregate the first 2/3 digits of the ottocode.")
}
}

*==============================================================================
* BLOCO F3. DURACAO: JANELA DE ACUMULACAO E DEFASAGENS DE DEF_PW
*==============================================================================
if strpos("$RUN", " F3 ") {
capture noisily {
di _n as text "{hline 78}" _n "F3. Duracao do choque hidrologico" _n "{hline 78}"

* (1) variando a janela de acumulacao: mesma faixa aplicada a spei_6/12/24
eststo clear
local i = 0
foreach s in spei_6_pw spei_12_pw spei_24_pw {
    capture drop faixa_`s' seca_forte_`s'
    gen byte faixa_`s' = .
    replace faixa_`s' = 1 if `s' <= -2 & !mi(`s')
    replace faixa_`s' = 2 if `s' >  -2   & `s' <= -1.5
    replace faixa_`s' = 3 if `s' >  -1.5 & `s' <= -1
    replace faixa_`s' = 4 if `s' >  -1   & `s' <= -0.5
    replace faixa_`s' = 5 if `s' >  -0.5 & `s' <   0.5
    replace faixa_`s' = 6 if `s' >=  0.5 & `s' <   1
    replace faixa_`s' = 7 if `s' >=  1   & `s' <   1.5
    replace faixa_`s' = 8 if `s' >=  1.5 & !mi(`s')
    gen byte seca_forte_`s' = (faixa_`s' <= 2) if !mi(faixa_`s')
    qui reghdfe $Y_PRIN seca_forte_`s' if amostra, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo f3_`i'
    keyres F3 "`s'" seca_forte_`s'
    di as text "  `s': b=" as result %7.3f _b[seca_forte_`s'] as text " (" as result %6.3f _se[seca_forte_`s'] as text ")"
}
esttab f3_1 f3_2 f3_3 using "$TEX/T_F3_horizonte.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte_spei_6_pw seca_forte_spei_12_pw seca_forte_spei_24_pw) ///
    mtitles("SPEI-6" "SPEI-12" "SPEI-24") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Effect by accumulation window: duration of the hydrological shock") ///
    addnotes("Same tail cutoff (<=-1.5 SD) applied to each SPEI window. FE: municipality and state x month.")

* (2) defasando o deficit mensal (nao se sobrepoe), com acumulado via lincom
capture drop z_def_pw
mkz def_pw
forvalues k = 1/12 {
    capture drop def_l`k'
    gen double def_l`k' = L`k'.z_def_pw
}
qui reghdfe $Y_PRIN z_def_pw def_l1-def_l12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
eststo f3_def
addst
tempname LG
tempfile lagdat
postfile `LG' k b lo hi cb clo chi using `lagdat', replace
local cum "z_def_pw"
post `LG' (0) (_b[z_def_pw]) (_b[z_def_pw]-1.96*_se[z_def_pw]) (_b[z_def_pw]+1.96*_se[z_def_pw]) ///
    (_b[z_def_pw]) (_b[z_def_pw]-1.96*_se[z_def_pw]) (_b[z_def_pw]+1.96*_se[z_def_pw])
forvalues j = 1/12 {
    local cum "`cum' + def_l`j'"
    qui lincom `cum'
    post `LG' (`j') (_b[def_l`j']) (_b[def_l`j']-1.96*_se[def_l`j']) (_b[def_l`j']+1.96*_se[def_l`j']) ///
        (r(estimate)) (r(estimate)-1.96*r(se)) (r(estimate)+1.96*r(se))
    if `j' == 12 {
        di as text "def_pw (padronizado): efeito acumulado 0-12m = " as result %7.3f r(estimate) ///
           as text " (" as result %6.3f r(se) as text ")"
        keyv F3 def_pw_acumulado cum_0_12 `=r(estimate)' `=r(se)' ///
            `=2*normal(-abs(r(estimate)/r(se)))' `=r(estimate)-1.96*r(se)' `=r(estimate)+1.96*r(se)' `=e(N)' `=e(N_clust)' .
    }
}
postclose `LG'
preserve
    use `lagdat', clear
    twoway (rarea chi clo k, color(navy%20) lwidth(none)) (line cb k, lcolor(navy)), ///
        yline(0, lcolor(gs10)) xtitle("Horizonte (meses)") ytitle("Efeito acumulado (def\_pw padronizado)") ///
        legend(off) graphregion(color(white))
    graph export "$FIG/F_horizonte_spei_v5.png", replace width(2000)
    export delimited using "$out/F3_def_pw_lags.csv", replace
restore

* medida alternativa: deficit climatologico maximo acumulado
qui reghdfe $Y_PRIN seca_forte z_mcwdpet_norm_pw if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo f3_mcwd
keyres F3 mcwdpet z_mcwdpet_norm_pw
di as text "  z_mcwdpet_norm_pw (junto com seca_forte): b=" as result %7.3f _b[z_mcwdpet_norm_pw] ///
   as text " (" as result %6.3f _se[z_mcwdpet_norm_pw] as text ")"

esttab f3_def using "$TEX/T_F3_horizonte.tex", append tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    keep(z_def_pw def_l1 def_l2 def_l3 def_l4 def_l5 def_l6 def_l7 def_l8 def_l9 def_l10 def_l11 def_l12) ///
    mtitles("Monthly deficit, lag profile") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    addnotes("def\_pw standardized across municipalities. Coefficients are month-specific (not cumulative);" ///
             "cumulative effect via lincom reported in text and F\_horizonte\_spei\_v5.")
}
}

*==============================================================================
* BLOCO G1. VALIDACAO EXTERNA DO SPEI (cota vs SPEI)
*==============================================================================
if strpos("$RUN", " G1 ") {
capture noisily {
di _n as text "{hline 78}" _n "G1. Validacao externa: z_cota x SPEI-6" _n "{hline 78}"

qui corr z_cota $SPEI if amostra_cota
local c_all = r(rho)
local n_all = r(N)
di as text "Painel inteiro (amostra_cota): corr = " as result %6.3f `c_all' as text " N=" as result `n_all'

capture matrix drop G1UF
local rn ""
levelsof uf_num if amostra_cota, local(ufs)
foreach u of local ufs {
    qui corr z_cota $SPEI if amostra_cota & uf_num == `u'
    if r(N) >= 30 {
        mrow G1UF `u' `=r(rho)' `=r(N)'
        local rn "`rn' uf`u'"
    }
}
matrix rownames G1UF = `rn'
matrix colnames G1UF = UF Corr N

capture matrix drop G1DIST
local rn2 ""
local i = 0
foreach lim in 25 50 100 999 {
    local ++i
    local lo = cond(`i'==1, 0, cond(`i'==2,25,cond(`i'==3,50,100)))
    qui corr z_cota $SPEI if amostra & inrange(dist_estacao_km, `lo', `lim'-0.001) & !mi(z_cota)
    mrow G1DIST `lo' `lim' `=r(rho)' `=r(N)'
    local rn2 "`rn2' faixa`i'"
}
matrix rownames G1DIST = `rn2'
matrix colnames G1DIST = KmMin KmMax Corr N

qui corr z_cota $SPEI if amostra & ribeirinho == 1 & !mi(z_cota)
local c_rib = r(rho)
local n_rib = r(N)
di as text "Ribeirinhos: corr = " as result %6.3f `c_rib' as text " N=" as result `n_rib'

qui count if amostra_cota & estacao_e_2a_opcao == 1
local n_2a_mun = .
qui levelsof id_municipio_6 if amostra_cota & estacao_e_2a_opcao == 1
local n_2a_mun : word count `r(levels)'
qui corr z_cota $SPEI if amostra_cota & estacao_e_2a_opcao == 1
local c_2a = r(rho)
qui corr z_cota $SPEI if amostra_cota & estacao_e_2a_opcao == 0
local c_1a = r(rho)
di as text "Municipios com 2a opcao de estacao: " as result `n_2a_mun' ///
   as text "; corr = " as result %6.3f `c_2a' as text " (1a opcao: " as result %6.3f `c_1a' as text ")"

esttab matrix(G1DIST, fmt(0 0 3 0)) using "$TEX/T_G1_validacao_cota.tex", replace tex substitute(_ \_) ///
    title("External validation: correlation between z\_cota and SPEI-6 by distance to gauge station") ///
    mlabels(none) nonumbers ///
    addnotes("Overall correlation (dist<100km, n\_dias>=15): " + string(`c_all',"%5.3f") + ///
             ". Riverine municipalities: " + string(`c_rib',"%5.3f") + ///
             ". Second-choice station (" + string(`n_2a_mun',"%3.0f") + " municipalities): " + string(`c_2a',"%5.3f") + ///
             " vs. first choice " + string(`c_1a',"%5.3f") + ".")
esttab matrix(G1UF, fmt(0 3 0)) using "$TEX/T_G1_validacao_cota_uf.tex", replace tex substitute(_ \_) ///
    title("External validation: correlation between z\_cota and SPEI-6 by state") ///
    mlabels(none) nonumbers

keyv G1 corr_geral corr `c_all' . . . . `n_all' . .
keyv G1 corr_ribeirinho corr `c_rib' . . . . `n_rib' . .
}
}

*==============================================================================
* BLOCO G2. ESCADA DE COTA
*==============================================================================
if strpos("$RUN", " G2 ") {
capture noisily {
di _n as text "{hline 78}" _n "G2. Escada de cota" _n "{hline 78}"
eststo clear
qui reghdfe $Y_PRIN ib5.faixa_cota if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo g2_100
foreach f in 1 2 3 4 6 7 8 {
    keyres G2 "faixa`f'_100km" `f'.faixa_cota
}
qui reghdfe $Y_PRIN ib5.faixa_cota if amostra_cota50, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo g2_50
foreach f in 1 2 3 4 6 7 8 {
    capture keyres G2 "faixa`f'_50km" `f'.faixa_cota
}
esttab g2_* using "$TEX/T_G2_escada_cota.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(*.faixa_cota) ///
    mtitles("Dist<100km" "Dist<50km") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("River-gauge ladder (reference: neutral band, same cutoffs as the SPEI ladder)") ///
    addnotes("Prediction: convex response, since concentration c=L/V(s) is convex in the volume deficit" ///
             " and the gauge is a more direct measure of V than SPEI.")

* figura: escada de cota ao lado da escada de SPEI, mesmo eixo
qui reghdfe $Y_PRIN ib5.faixa if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
tempname MS
matrix `MS' = J(8,3,0)
forvalues f = 1/8 {
    if `f' != 5 {
        matrix `MS'[`f',1] = _b[`f'.faixa]
        matrix `MS'[`f',2] = _b[`f'.faixa] - 1.96*_se[`f'.faixa]
        matrix `MS'[`f',3] = _b[`f'.faixa] + 1.96*_se[`f'.faixa]
    }
}
qui reghdfe $Y_PRIN ib5.faixa_cota if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
tempname MC
matrix `MC' = J(8,3,0)
forvalues f = 1/8 {
    if `f' != 5 {
        matrix `MC'[`f',1] = _b[`f'.faixa_cota]
        matrix `MC'[`f',2] = _b[`f'.faixa_cota] - 1.96*_se[`f'.faixa_cota]
        matrix `MC'[`f',3] = _b[`f'.faixa_cota] + 1.96*_se[`f'.faixa_cota]
    }
}
preserve
    clear
    svmat `MS', names(s)
    svmat `MC', names(c)
    gen f = _n
    twoway (rcap s3 s2 f, lcolor(navy)) (scatter s1 f, mcolor(navy) msymbol(O)) ///
           (rcap c3 c2 f, lcolor(maroon) lpattern(dash)) (scatter c1 f, mcolor(maroon) msymbol(D)), ///
        yline(0, lcolor(gs10)) ///
        xlabel(1 "<=-2" 2 "-2/-1.5" 3 "-1.5/-1" 4 "-1/-.5" 5 "ref" 6 ".5/1" 7 "1/1.5" 8 ">=1.5", labsize(small) angle(30)) ///
        xtitle("Band (SD)") ytitle("Effect vs. neutral band") ///
        legend(order(2 "SPEI-6" 4 "River gauge (z\_cota)") size(small)) graphregion(color(white))
    graph export "$FIG/F_escada_cota_v5.png", replace width(2400)
restore
}
}

*==============================================================================
* BLOCO G3. CORRIDA ENTRE SPEI E COTA
*==============================================================================
if strpos("$RUN", " G3 ") {
capture noisily {
di _n as text "{hline 78}" _n "G3. Corrida SPEI x cota" _n "{hline 78}"
eststo clear
qui reghdfe $Y_PRIN ib5.faixa if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
eststo g3_spei
qui reghdfe $Y_PRIN ib5.faixa_cota if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
eststo g3_cota
qui reghdfe $Y_PRIN ib5.faixa ib5.faixa_cota if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo g3_both
foreach f in 1 2 3 4 6 7 8 {
    keyres G3 "spei_faixa`f'" `f'.faixa
    keyres G3 "cota_faixa`f'" `f'.faixa_cota
}
di as text "  SPEI faixa1 (so): " as result %7.3f _b[1.faixa]
esttab g3_* using "$TEX/T_G3_corrida_spei_cota.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(*.faixa *.faixa_cota) ///
    mtitles("SPEI only" "River gauge only" "Both channels") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Horse race: rainfall deficit (SPEI-6) vs river gauge") ///
    addnotes("If both survive jointly, dilution and isolation are separate, additive channels.")
}
}

*==============================================================================
* BLOCO G4. ISOLAMENTO PROLONGADO
*==============================================================================
if strpos("$RUN", " G4 ") {
capture noisily {
di _n as text "{hline 78}" _n "G4. Isolamento prolongado" _n "{hline 78}"
eststo clear
qui reghdfe $Y_PRIN z_cota if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo g4_1
keyres G4 z_cota z_cota
qui reghdfe $Y_PRIN z_cota_min6m if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo g4_2
keyres G4 z_cota_min6m z_cota_min6m
qui reghdfe $Y_PRIN z_cota_media6m if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo g4_3
keyres G4 z_cota_media6m z_cota_media6m
esttab g4_* using "$TEX/T_G4_isolamento_prolongado.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(z_cota z_cota_min6m z_cota_media6m) ///
    mtitles("Contemporaneous" "6-month minimum" "6-month mean") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Prolonged low-gauge episodes vs. contemporaneous gauge") ///
    addnotes("If the 6-month minimum binds harder than the contemporaneous gauge, it is direct evidence" ///
             " for the isolation channel rather than the dilution channel.")
qui estimates restore g4_1
local b_cont = _b[z_cota]
qui estimates restore g4_2
local b_min6 = _b[z_cota_min6m]
di as text "  contemporanea: b=" as result %7.3f `b_cont'
di as text "  min 6m:        b=" as result %7.3f `b_min6'
}
}

*==============================================================================
* BLOCO G5. INTERACOES DE ISOLAMENTO
*==============================================================================
if strpos("$RUN", " G5 ") {
capture noisily {
di _n as text "{hline 78}" _n "G5. Interacoes de isolamento" _n "{hline 78}"
eststo clear
local i = 0

capture drop xc_ribeirinho
gen double xc_ribeirinho = cota_muito_baixa * ribeirinho
label var xc_ribeirinho "Very-low gauge x riverine"
qui reghdfe $Y_PRIN cota_muito_baixa xc_ribeirinho if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo g5_`i'
keyres G5 ribeirinho xc_ribeirinho

mkz dist_rio_navegavel_km
capture drop xc_distrio
gen double xc_distrio = cota_muito_baixa * z_dist_rio_navegavel_km
label var xc_distrio "Very-low gauge x distance to navigable river (z)"
qui reghdfe $Y_PRIN cota_muito_baixa xc_distrio if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo g5_`i'
keyres G5 dist_rio_navegavel xc_distrio

capture drop xc_aguasup
gen double xc_aguasup = cota_muito_baixa * z_agua_superficial_censo2022
label var xc_aguasup "Very-low gauge x surface-water share 2022 (z)"
qui reghdfe $Y_PRIN cota_muito_baixa xc_aguasup if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo g5_`i'
keyres G5 agua_superficial xc_aguasup

capture drop log_area_dren
gen double log_area_dren = log(estacao_area_dren_use)
capture drop xc_areadren
gen double xc_areadren = cota_muito_baixa * log_area_dren
label var xc_areadren "Very-low gauge x log(drainage area)"
qui reghdfe $Y_PRIN cota_muito_baixa xc_areadren if amostra_cota & !mi(log_area_dren), ///
    absorb($ABSORB) vce(cluster $CLUST)
addst
local ++i
eststo g5_`i'
keyres G5 area_drenagem xc_areadren

esttab g5_* using "$TEX/T_G5_interacoes_isolamento.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    keep(cota_muito_baixa xc_ribeirinho xc_distrio xc_aguasup xc_areadren) ///
    mtitles("Riverine" "Dist. navigable river" "Surface water" "Drainage area") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Isolation-channel interactions with very-low river gauge") ///
    addnotes("Predictions: riverine amplifies; distance to navigable river attenuates;" ///
             " surface-water exposure amplifies; drainage area amplifies (navigable reaches).")

* especificacao que separa os dois mecanismos de uma vez
qui reghdfe $Y_PRIN c.seca_forte##c.z_agua_superficial_censo2022 ///
                    c.cota_muito_baixa##c.ribeirinho ///
    if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo g5_joint
keyres G5 joint_dilution seca_forte
keyres G5 joint_isolation cota_muito_baixa
esttab g5_joint using "$TEX/T_G5_interacoes_isolamento.tex", append tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    mtitles("Both mechanisms jointly") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3)
}
}

*==============================================================================
* BLOCO G6. FALSIFICACAO COM A COTA
*==============================================================================
if strpos("$RUN", " G6 ") {
capture noisily {
di _n as text "{hline 78}" _n "G6. Falsificacao com a cota" _n "{hline 78}"
eststo clear
local i = 0
foreach y in casos_lepto_r int_vetoriais_r mal_pos_inf_r int_placebo_eletivas_r {
    qui reghdfe `y' ib5.faixa_cota if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo g6_`i'
    foreach f in 1 2 3 4 6 7 8 {
        keyres G6 "`y'_faixa`f'" `f'.faixa_cota
    }
    di as text "  `y': faixa 8 (cota alta) = " as result %7.3f _b[8.faixa_cota] ///
       as text "; faixa 1 (cota baixa) = " as result %7.3f _b[1.faixa_cota]
}
esttab g6_* using "$TEX/T_G6_falsificacao_cota.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(*.faixa_cota) ///
    mtitles("Leptospirosis" "Vector-borne adm." "Malaria (SIVEP)" "Elective placebo") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Falsification with the river-gauge ladder") ///
    addnotes("Leptospirosis should respond to high water (opposite tail), not to low gauge; electives should be null.")
}
}

* [v5] Blocos H1-H4 (SIA) removidos: o SIA sai da monografia; a incidencia leve passa a ser medida pelo SIVEP-DDA (v5_4).

*==============================================================================
* BLOCO I1. TABELA PRINCIPAL DE MECANISMO (EXPOSICAO)
*==============================================================================
if strpos("$RUN", " I1 ") {
capture noisily {
di _n as text "{hline 78}" _n "I1. Mecanismo por exposicao a fonte ambiental" _n "{hline 78}"
foreach m in z_agua_superficial_censo2022 z_cad_carga_bruta_pre z_cad_lixo_rio_pre ///
             ribeirinho z_agua_rede_censo2010 z_agua_poco_raso_censo2022 {
    mkx `m'
}
eststo clear
local i = 0
foreach m in z_agua_superficial_censo2022 z_cad_carga_bruta_pre z_cad_lixo_rio_pre ///
             ribeirinho z_agua_rede_censo2010 z_agua_poco_raso_censo2022 {
    qui reghdfe $Y_PRIN seca_forte x_`m' if amostra & !mi(`m'), absorb($ABSORB) vce(cluster $CLUST)
    addst
    local ++i
    eststo i1_`i'
    keyres I1 "`m'" x_`m'
    di as text "  `m': b(int)=" as result %7.3f _b[x_`m'] as text " (" as result %6.3f _se[x_`m'] ///
       as text ") N=" as result e(N)
}
esttab i1_* using "$TEX/T_I1_mecanismo_exposicao.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs keep(seca_forte x_*) order(seca_forte x_*) ///
    mtitles("Surface water 2022" "Gross discharge" "Litter in river" "Riverine" "Network coverage 2010" "Shallow well 2022") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Mechanism reorganized by exposure to the environmental source") ///
    addnotes("Predictions: positive for surface water, discharge, litter, riverine, shallow well; negative (theory)" ///
             " but null (data) for network coverage -- the null is informative, not a failed test.")

* figura caterpillar dos coeficientes de interacao, ordenados
preserve
    tempname CI
    tempfile cidat
    postfile `CI' str30 nome b lo hi using `cidat', replace
    local i = 0
    foreach m in z_agua_superficial_censo2022 z_cad_carga_bruta_pre z_cad_lixo_rio_pre ///
                 ribeirinho z_agua_rede_censo2010 z_agua_poco_raso_censo2022 {
        local ++i
        qui reghdfe $Y_PRIN seca_forte x_`m' if amostra & !mi(`m'), absorb($ABSORB) vce(cluster $CLUST)
        post `CI' ("`m'") (_b[x_`m']) (_b[x_`m']-1.96*_se[x_`m']) (_b[x_`m']+1.96*_se[x_`m'])
    }
    postclose `CI'
    use `cidat', clear
    gen order = _n
    sort b
    replace order = _n
    twoway (rcap hi lo order, horizontal lcolor(navy)) (scatter order b, mcolor(navy)), ///
        xline(0, lcolor(gs10)) ylabel(1/6, valuelabel angle(0)) ///
        ytitle("") xtitle("Dry tail x moderator interaction coefficient") ///
        legend(off) graphregion(color(white))
    graph export "$FIG/F_mecanismo_exposicao_v5.png", replace width(2200)
restore
}
}

*==============================================================================
* BLOCO I2. AS DUAS METADES DE C = L/V(S) JUNTAS
*==============================================================================
if strpos("$RUN", " I2 ") {
capture noisily {
di _n as text "{hline 78}" _n "I2. Carga e fonte juntas" _n "{hline 78}"
eststo clear
qui reghdfe $Y_PRIN c.seca_forte##c.z_cad_carga_bruta_pre ///
                    c.seca_forte##c.z_agua_superficial_censo2022 ///
    if amostra, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo i2_joint
keyres I2 carga c.seca_forte#c.z_cad_carga_bruta_pre
keyres I2 fonte c.seca_forte#c.z_agua_superficial_censo2022
esttab i2_joint using "$TEX/T_I2_carga_e_fonte.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("The two halves of c = L/V(s) jointly: pollutant load and source exposure") ///
    addnotes("If load and exposure both survive jointly, the theoretical model is identified in both its components.")
}
}

*==============================================================================
* BLOCO I3. QUALIDADE DA CONEXAO
*==============================================================================
if strpos("$RUN", " I3 ") {
capture noisily {
di _n as text "{hline 78}" _n "I3. Por que a cobertura formal nao protege" _n "{hline 78}"
eststo clear

* (1) medida exigente: rede canalizada dentro do domicilio
mkx z_agua_rede_interna_censo2010
qui reghdfe $Y_PRIN seca_forte x_z_agua_rede_interna_censo2010 if amostra & !mi(z_agua_rede_interna_censo2010), ///
    absorb($ABSORB) vce(cluster $CLUST)
addst
eststo i3_1
keyres I3 rede_interna x_z_agua_rede_interna_censo2010
mkx z_agua_rede_censo2010
qui reghdfe $Y_PRIN seca_forte x_z_agua_rede_censo2010 if amostra & !mi(z_agua_rede_interna_censo2010), ///
    absorb($ABSORB) vce(cluster $CLUST)
addst
eststo i3_2
keyres I3 rede_frouxa_mesma_amostra x_z_agua_rede_censo2010

* (2) interacao a tres com a cota
qui reghdfe $Y_PRIN c.seca_forte##c.z_agua_rede_censo2010##c.cota_muito_baixa ///
    if amostra_cota, absorb($ABSORB) vce(cluster $CLUST)
addst
eststo i3_3
keyres I3 tripla_rede_cota c.seca_forte#c.z_agua_rede_censo2010#c.cota_muito_baixa

esttab i3_1 i3_2 i3_3 using "$TEX/T_I3_qualidade_conexao.tex", replace tex ///
    b(3) se(3) $STAR label nonotes noobs ///
    mtitles("Internal connection (strict)" "General network (loose, same sample)" "x low gauge (triple)") ///
    scalars("N Observations" "n_mun Municipalities" "media_dep Mean of dep. var.") sfmt(0 0 3) ///
    title("Why formal coverage does not protect: connection quality") ///
    addnotes("If attenuation shows with the strict measure but not the loose one, the explanation is connection" ///
             " quality. The triple interaction tests whether coverage stops protecting when the source gauge is low.")

* item 3: checar se o SNIS bruto 2006-2010 tem intermitencia/perdas
capture confirm file "$root/data/raw_moderadores/snis_bruto_2006_2010.csv"
if !_rc {
    preserve
        import delimited "$root/data/input/heterogeneity/water/sinisa_infrastructure/snis_bruto_2006_2010.csv", clear varnames(1) case(preserve)
        di as text "Colunas do SNIS bruto 2006-2010:"
        describe, varlist
        unab todas : *
        local candidatas ""
        foreach v of local todas {
            if strpos(lower("`v'"), "intermit") | strpos(lower("`v'"), "perda") ///
                | strpos(lower("`v'"), "in013") | strpos(lower("`v'"), "in049") {
                local candidatas "`candidatas' `v'"
            }
        }
        di as text "Variaveis candidatas a intermitencia/perdas: `candidatas'"
    restore
}
else {
    di as text "SNIS bruto 2006-2010 nao encontrado em data/raw_moderadores/; item I3.3 (coleta pendente) nao executado."
}

* D2 reescrito como inconclusivo por falta de poder, com MDE
qui reghdfe $Y_PRIN seca_forte x_z_agua_rede_censo2010 if amostra, absorb($ABSORB) vce(cluster $CLUST)
local b0 = _b[seca_forte]
local bi = _b[x_z_agua_rede_censo2010]
qui lincom _b[seca_forte] + 100*_b[x_z_agua_rede_censo2010]
local est = r(estimate)
local se  = r(se)
local df  = e(df_r)
local lo  = `est' - invttail(`df',0.025)*`se'
local hi  = `est' + invttail(`df',0.025)*`se'
local mde = invttail(`df',0.025)*`se' + invttail(`df',0.20)*`se'
di as text "D2 revisitado: efeito previsto a 100% cobertura = " as result %7.3f `est' ///
   as text " IC[" as result %6.3f `lo' as text "," as result %6.3f `hi' as text "]; MDE (80% poder) = " as result %6.3f `mde'
keyv I3 D2_revisitado effect_at_100 `est' `se' . `lo' `hi' `=e(N)' `=e(N_clust)' .
keyv I3 D2_MDE mde `mde' . . . . . . .
}
}

postclose PF

*==============================================================================
* BLOCO TJ. CONSOLIDACAO
*==============================================================================
if strpos("$RUN", " TJ ") {
capture noisily {
di _n as text "{hline 78}" _n "TJ. Consolidacao" _n "{hline 78}"

capture file close fh
file open fh using "$LOG/cota_resumo.md", write replace
file write fh "# Resumo (v5)" _n _n
file write fh "Gerado por TCC_modelos_v5_3_cota_mecanismo.do. Ver $out/resultados_chave_v5.dta para os numeros completos." _n _n
file write fh "| Bloco | Especificacao | Numero principal | N | Amostra | Leitura |" _n
file write fh "|---|---|---|---|---|---|" _n
file close fh

di as text "Log de resumo iniciado em $LOG/cota_resumo.md -- preencha as linhas apos revisar" ///
   as text " $out/resultados_chave_v5.dta (bloco, spec, termo, b, ep, p, IC, N, municipios, media)."
di as text "TJ concluido: preencher manualmente a coluna 'confirma/refuta/inconclusivo' apos inspecao dos coeficientes."

* checagem rapida do dataset de resultados-chave
use "$out/resultados_chave_v5.dta", clear
list bloco spec term b se p n nclust, noobs sepby(bloco)
}
}

log close
di as text "TCC_modelos_v5_3_cota_mecanismo.do concluido. Resultados em $out ; tabelas em $TEX ; figuras em $FIG"
