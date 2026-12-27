*==============================================================================
* Robustez a efeitos heterogeneos e a variacao mes a mes (v1412)
* (1) DIDM de de Chaisemartin e D'Haultfoeuille (2020), sem efeitos dinamicos,
*     controles na mesma UF e mes, com placebo; ep por bootstrap por municipio
* (2) Regressoes em primeira diferenca (UF x mes), contemporanea e com 12 defasagens
* (3) Event study de de Chaisemartin e D'Haultfoeuille (did_multiplegt_dyn)
* Mesma amostra e tratamento do TCC_modelos_v6_1_principal.do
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
capture mkdir "$outv"
capture log close
log using "$outv/robustez_dcdh_stata.log", replace text

capture which did_multiplegt_dyn
if _rc ssc install did_multiplegt_dyn, replace

use id_municipio_6 uf_num time_m ano int_infecciosas_intestinais_r spei_6_pw ///
    using "$root/data/output/panel/dta/painel_final_v6.dta", clear
global Y "int_infecciosas_intestinais_r"
gen byte seca_forte = (spei_6_pw <= -1.5) if !mi(spei_6_pw)
gen long bid = id_municipio_6

tempname P
postfile `P' str48 spec double(b se p) long(N) using "$outv/robustez_dcdh_stata.dta", replace

* ---- referencia: especificacao principal ----
reghdfe $Y seca_forte, absorb(id_municipio_6 uf_num#time_m) vce(cluster id_municipio_6)
post `P' ("nivel_efeitos_fixos (principal)") (_b[seca_forte]) (_se[seca_forte]) (2*ttail(e(df_r),abs(_b[seca_forte]/_se[seca_forte]))) (e(N))

* ---- (1) DIDM ----
capture program drop didm_est
program define didm_est, rclass
    syntax , idv(varname) [PLAcebo]
    preserve
    sort `idv' time_m
    by `idv': gen double dY  = $Y - $Y[_n-1] if time_m == time_m[_n-1] + 1
    by `idv': gen byte   S1  = seca_forte[_n-1] if time_m == time_m[_n-1] + 1
    if "`placebo'" != "" {
        by `idv': gen double dYp = $Y[_n-1] - $Y[_n-2] if time_m == time_m[_n-2] + 2
        by `idv': gen byte   S2  = seca_forte[_n-2] if time_m == time_m[_n-2] + 2
        replace dY = dYp
        keep if S2 == S1
    }
    keep if !mi(dY, S1, seca_forte)
    gen byte k = 10*S1 + seca_forte
    collapse (mean) m = dY (count) n = dY, by(uf_num time_m k)
    reshape wide m n, i(uf_num time_m) j(k)
    foreach v in 0 1 10 11 {
        capture confirm variable n`v'
        if _rc gen n`v' = 0
        capture confirm variable m`v'
        if _rc gen m`v' = .
        replace n`v' = 0 if mi(n`v')
    }
    gen double dp = m1 - m0   if n1 > 0 & n0 > 0
    gen double dm = m11 - m10 if n10 > 0 & n11 > 0
    gen double num = cond(mi(dp), 0, dp*n1) + cond(mi(dm), 0, dm*n10)
    gen double den = cond(mi(dp), 0, n1)    + cond(mi(dm), 0, n10)
    quietly summarize num, meanonly
    local a = r(sum)
    quietly summarize den, meanonly
    return scalar b  = `a'/r(sum)
    return scalar sw = r(sum)
    restore
end

didm_est, idv(bid)
local sw = r(sw)
bootstrap b = r(b), reps(200) seed(1412) cluster(id_municipio_6) idcluster(bid) nodots: didm_est, idv(bid)
post `P' ("DIDM (UF x mes)") (_b[b]) (_se[b]) (2*normal(-abs(_b[b]/_se[b]))) (`sw')
replace bid = id_municipio_6
didm_est, idv(bid) placebo
local sw = r(sw)
bootstrap b = r(b), reps(200) seed(1412) cluster(id_municipio_6) idcluster(bid) nodots: didm_est, idv(bid) placebo
post `P' ("DIDM placebo (t-2 a t-1)") (_b[b]) (_se[b]) (2*normal(-abs(_b[b]/_se[b]))) (`sw')
replace bid = id_municipio_6

* ---- (2) primeira diferenca ----
xtset id_municipio_6 time_m
reghdfe D.$Y D.seca_forte, absorb(uf_num#time_m) vce(cluster id_municipio_6)
post `P' ("primeira_diferenca contemporanea") (_b[D.seca_forte]) (_se[D.seca_forte]) (2*ttail(e(df_r),abs(_b[D.seca_forte]/_se[D.seca_forte]))) (e(N))
reghdfe D.$Y L(0/12).D.seca_forte, absorb(uf_num#time_m) vce(cluster id_municipio_6)
foreach h in 3 6 12 {
    local expr "D.seca_forte"
    forvalues j = 1/`h' {
        local expr "`expr' + L`j'D.seca_forte"
    }
    lincom `expr'
    post `P' ("primeira_diferenca acumulado `h' meses") (r(estimate)) (r(se)) (r(p)) (e(N))
}

* ---- (3) event study de de Chaisemartin e D'Haultfoeuille ----
timer on 1
did_multiplegt_dyn $Y id_municipio_6 time_m seca_forte, effects(12) placebo(6) ///
    cluster(id_municipio_6) trends_nonparam(uf_num) graph_off
timer off 1
timer list 1
capture matrix list e(b)
capture {
    matrix B = e(b)
    matrix V = e(V)
    local nb = colsof(B)
    local nm : colfullnames B
    forvalues j = 1/`nb' {
        local nmj : word `j' of `nm'
        local bb = B[1,`j']
        local ss = sqrt(V[`j',`j'])
        post `P' ("dyn `nmj'") (`bb') (`ss') (2*normal(-abs(`bb'/`ss'))) (.)
    }
}

postclose `P'
use "$outv/robustez_dcdh_stata.dta", clear
format b se p %12.4f
list, clean noobs
export delimited using "$outv/robustez_dcdh_stata.csv", replace
log close
