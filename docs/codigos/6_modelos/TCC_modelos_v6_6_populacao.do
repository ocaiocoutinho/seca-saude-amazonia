*==============================================================================
* TCC - Seca do El Nino e saude na Amazonia Legal
* Estimacao v6 (parte 6): ROBUSTEZ A SERIE DE POPULACAO
*
* No painel v6, populacao = serie interpolada no tempo entre as ancoras de 2010 e 2022
* (log-linear, crescimento constante em cada municipio), com as estimativas do IBGE de
* 2024 e 2025 (ancoradas no Censo 2022) depois disso. populacao_ibge = serie anual original,
* que tem uma queda de 6,2% em 2022, repete 2022 em 2023 e salta 6,4% em 2024.
* Este arquivo reestima o resultado principal com a serie original e com outras tres formas
* de tratar a populacao. Os resultados vao para a tabela de robustez do Cap. Resultados.
*
* Pacotes: reghdfe ppmlhdfe (obrigatorios).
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
global res    "$root/data/output/model_results/v6"
if "$DRY" == "1" global res "st\dry"
global out    "$res/resultados"
global LOG    "$res/logs"
cap mkdir "$res"
cap mkdir "$out"
cap mkdir "$LOG"

global SPEI   "spei_6_pw"
global ABSORB "id_municipio_6 uf_num#time_m"
global CLUST  "id_municipio_6"
global Y_PRIN "int_infecciosas_intestinais_r"

foreach pk in reghdfe ppmlhdfe {
    capture which `pk'
    if _rc {
        di as error "Pacote obrigatorio ausente: `pk'  (ssc install `pk')"
        exit 199
    }
}

capture log close
log using "$LOG/log_modelos_v6_6.txt", replace text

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

use "$data/painel_final_v6.dta", clear

foreach v in $SPEI id_municipio_6 uf_num time_m populacao populacao_ibge ano mes ///
             int_infecciosas_intestinais int_infecciosas_intestinais_r mal_pos_inf {
    capture confirm variable `v'
    if _rc {
        di as error "Variavel obrigatoria ausente: `v'"
        exit 111
    }
}

sort id_municipio_6 time_m
xtset id_municipio_6 time_m
qui count
assert r(N) == 155040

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

capture drop tag_faixa n_faixas amostra
bysort id_municipio_6 faixa: gen byte tag_faixa = (_n == 1) if !mi(faixa)
bysort id_municipio_6: egen n_faixas = total(tag_faixa)
drop tag_faixa
gen byte amostra = (n_faixas >= 2)
sort id_municipio_6 time_m
xtset id_municipio_6 time_m

* variantes da populacao
gen double y_ibge = 1e5*int_infecciosas_intestinais/populacao_ibge
capture drop pop2010
bysort id_municipio_6: egen double pop2010 = max(cond(ano == 2010, populacao_ibge, .))
gen double y_p2010 = 1e5*int_infecciosas_intestinais/pop2010
qui summarize time_m
gen double tt = (time_m - r(mean))/12
gen double pop2010t = (pop2010/1e5)*tt
gen double lpop2010t = ln(pop2010)*tt

postfile PF str12 bloco str40 spec str40 term double(b se p lo hi n nclust ymean) ///
    using "$out/resultados_chave_v6_6.dta", replace

di _n as text "{hline 78}" _n "Q1. Populacao: serie principal (interpolada) e alternativas" _n "{hline 78}"

* (1) principal: serie interpolada
qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "interpolada" seca_forte
di as text "  interpolada:              b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ")"

* (2) serie original do IBGE no denominador
qui reghdfe y_ibge seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "ibge_original" seca_forte
di as text "  serie original do IBGE:   b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ")"

* (3) populacao fixa em 2010
qui reghdfe y_p2010 seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "fixa_2010" seca_forte
di as text "  populacao fixa em 2010:   b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ")"

* (4) controle de populacao de 2010 x tendencia linear (como em relatorios com desfecho em contagem)
qui reghdfe $Y_PRIN seca_forte pop2010t if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "ctrl_pop2010_x_t" seca_forte
qui reghdfe y_ibge seca_forte pop2010t if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "ibge_ctrl_pop2010_x_t" seca_forte
di as text "  IBGE + pop2010 x t:       b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ")"

* (5) contagem bruta, sem denominador
qui reghdfe int_infecciosas_intestinais seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "contagem_bruta" seca_forte
di as text "  contagem bruta:           b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ")"

* (6) ponderado pela populacao: interpolada e original
qui reghdfe $Y_PRIN seca_forte if amostra [aw=populacao], absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "pond_interpolada" seca_forte
di as text "  ponderado, interpolada:   b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ")"
qui reghdfe y_ibge seca_forte if amostra [aw=populacao_ibge], absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "pond_ibge" seca_forte
di as text "  ponderado, IBGE:          b = " as result %7.3f _b[seca_forte] as text " (" as result %6.3f _se[seca_forte] as text ")"

* (7) PPML com exposure
qui ppmlhdfe int_infecciosas_intestinais seca_forte if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
keyres Q1 "ppml_interpolada" seca_forte
di as text "  PPML, interpolada:        b = " as result %7.4f _b[seca_forte] as text " (" as result %6.4f _se[seca_forte] as text ")"
qui ppmlhdfe int_infecciosas_intestinais seca_forte if amostra, absorb($ABSORB) exposure(populacao_ibge) vce(cluster $CLUST)
keyres Q1 "ppml_ibge" seca_forte
di as text "  PPML, IBGE:               b = " as result %7.4f _b[seca_forte] as text " (" as result %6.4f _se[seca_forte] as text ")"

* (8) malaria, PPML com as duas series
qui ppmlhdfe mal_pos_inf seca_forte if amostra, absorb($ABSORB) exposure(populacao) vce(cluster $CLUST)
keyres Q1 "mal_ppml_interpolada" seca_forte
qui ppmlhdfe mal_pos_inf seca_forte if amostra, absorb($ABSORB) exposure(populacao_ibge) vce(cluster $CLUST)
keyres Q1 "mal_ppml_ibge" seca_forte
di as text "  malaria PPML, IBGE:       b = " as result %7.4f _b[seca_forte] as text " (" as result %6.4f _se[seca_forte] as text ")"

* (9) escada com as duas series (faixas extrema e severa)
qui reghdfe $Y_PRIN ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "escada_interp_f1" 1.faixa
keyres Q1 "escada_interp_f2" 2.faixa
qui reghdfe y_ibge ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
keyres Q1 "escada_ibge_f1" 1.faixa
keyres Q1 "escada_ibge_f2" 2.faixa

postclose PF
use "$out/resultados_chave_v6_6.dta", clear
list spec term b se p n, noobs
export delimited using "$out/resultados_chave_v6_6.csv", replace

log close
di as text "TCC_modelos_v6_6_populacao.do concluido. Resultados em $out"
