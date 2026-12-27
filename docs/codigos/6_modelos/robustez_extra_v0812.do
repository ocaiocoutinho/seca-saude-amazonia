*==============================================================================
* Robustez extra para a Tabela 5.4 (v0812) e conferencia do custo atribuivel
* Mesma especificacao do TCC_modelos_v6_1_principal.do (T8)
*==============================================================================
clear all
set more off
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
capture mkdir "$root/data/output/model_results"
global outv "$root/data/output/model_results/robustez"
capture mkdir "$outv"
capture log close
log using "$outv/robustez_extra_stata.log", replace text

use "$root/data/output/panel/dta/painel_final_v6.dta", clear
global Y "int_infecciosas_intestinais_r"
global ABSORB "id_municipio_6 uf_num#time_m"
capture drop seca_forte
gen byte seca_forte = (spei_6_pw <= -1.5) if !mi(spei_6_pw)

tempname P
postfile `P' str40 spec double(b se p) long(N) using "$outv/robustez_extra_stata.dta", replace

reghdfe $Y seca_forte, absorb($ABSORB) vce(cluster id_municipio_6)
post `P' ("base") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r),abs(_b[seca_forte]/_se[seca_forte]))) (e(N))

reghdfe $Y seca_forte if !inlist(ano,2015,2016,2023,2024), absorb($ABSORB) vce(cluster id_municipio_6)
post `P' ("sem_2015_16_2023_24") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r),abs(_b[seca_forte]/_se[seca_forte]))) (e(N))

reghdfe $Y seca_forte if ano <= 2016, absorb($ABSORB) vce(cluster id_municipio_6)
post `P' ("so_2009_2016") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r),abs(_b[seca_forte]/_se[seca_forte]))) (e(N))

reghdfe $Y seca_forte if ano >= 2017, absorb($ABSORB) vce(cluster id_municipio_6)
post `P' ("so_2017_2025") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r),abs(_b[seca_forte]/_se[seca_forte]))) (e(N))

gen byte sf_post17 = seca_forte * (ano >= 2017)
reghdfe $Y seca_forte sf_post17, absorb($ABSORB) vce(cluster id_municipio_6)
post `P' ("diferenca_post2017") (_b[sf_post17]) (_se[sf_post17]) (2*ttail(e(df_r),abs(_b[sf_post17]/_se[sf_post17]))) (e(N))

capture confirm string variable uf_sigla
if !_rc {
    reghdfe $Y seca_forte if uf_sigla != "MA", absorb($ABSORB) vce(cluster id_municipio_6)
}
else {
    reghdfe $Y seca_forte if uf_num != 21, absorb($ABSORB) vce(cluster id_municipio_6)
}
post `P' ("sem_maranhao") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r),abs(_b[seca_forte]/_se[seca_forte]))) (e(N))

* custo atribuivel
reghdfe valor_real_infec_intest_r seca_forte, absorb($ABSORB) vce(cluster id_municipio_6)
local bc = _b[seca_forte]
post `P' ("custo_valor_real_infec_intest_r") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r),abs(_b[seca_forte]/_se[seca_forte]))) (e(N))
gen double _atrib = `bc' * populacao/100000 * seca_forte
quietly summarize _atrib, meanonly
local atrib = r(sum)
quietly summarize valor_real, meanonly
local total = r(sum)
post `P' ("custo_atribuivel_reais") (`atrib') (`total') (100*`atrib'/`total') (_N)
quietly summarize _atrib if inlist(ano,2015,2016), meanonly
post `P' ("custo_2015_2016_reais") (r(sum)) (.) (.) (.)
quietly summarize _atrib if inlist(ano,2023,2024), meanonly
post `P' ("custo_2023_2024_reais") (r(sum)) (.) (.) (.)

postclose `P'
use "$outv/robustez_extra_stata.dta", clear
format b se %20.6f
list, clean noobs
export delimited using "$outv/robustez_extra_stata.csv", replace
log close
