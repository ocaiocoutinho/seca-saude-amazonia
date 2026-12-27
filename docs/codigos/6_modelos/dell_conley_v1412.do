*==============================================================================
* Especificacoes na linha de Dell, Jones e Olken (2014), com erros de Conley
*   M  painel mensal (especificacao principal): cauda seca e escada de faixas
*   A  painel anual: meses do ano em cada faixa (Deschenes e Greenstone 2011),
*      com e sem o ano anterior
*   L  diferenca longa 2021-2025 menos 2009-2013, com e sem interacao com a
*      cobertura da rede (Censo 2010)
* Erros de Conley: nucleo uniforme no espaco (cortes de 100, 250 e 500 km,
* centroides ponderados pela populacao) e Bartlett no tempo (12 meses no painel
* mensal, 2 anos no anual), como em Hsiang (2010); implementacao propria em Mata
* sobre as variaveis ja livres dos efeitos fixos (Frisch-Waugh-Lovell).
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
log using "$outv/dell_conley_stata.log", replace text

*---------------- Mata: matriz de variancia de Conley ----------------
capture mata: mata drop conley_mata()
mata: mata set matalnum on
mata:
void conley_mata(string scalar xv, string scalar ev, string scalar gv, string scalar tv,
                 string scalar latv, string scalar lonv, real scalar cut, real scalar L,
                 string scalar touse)
{
    real matrix X, U, D, W, M, XX, Ut, Ui, Dt, Wt, a
    real colvector e, g, t, lat, lon, ulat, ulon, la, lo, tu, idx, ti
    real scalar G, k, i, j
    X   = st_data(., tokens(xv), touse)
    e   = st_data(., ev,   touse)
    g   = st_data(., gv,   touse)
    t   = st_data(., tv,   touse)
    lat = st_data(., latv, touse)
    lon = st_data(., lonv, touse)
    U = X :* e
    k = cols(X)
    G = max(g)
    ulat = J(G,1,.); ulon = J(G,1,.)
    for (i=1; i<=rows(g); i++) {
        ulat[g[i]] = lat[i]; ulon[g[i]] = lon[i]
    }
    la = ulat*pi()/180; lo = ulon*pi()/180
    a = sin((la*J(1,G,1) - J(G,1,1)*la')/2):^2 + (cos(la)*cos(la)') :* sin((lo*J(1,G,1) - J(G,1,1)*lo')/2):^2
    a = a :* (a :<= 1) + (a :> 1)
    D = 2*6371*asin(sqrt(a))
    W = (D :<= cut)
    M = J(k,k,0)
    tu = uniqrows(t)
    for (i=1; i<=rows(tu); i++) {
        idx = selectindex(t :== tu[i])
        Ut  = U[idx,.]
        M   = M + Ut' * W[g[idx], g[idx]] * Ut
    }
    if (L > 0) {
        for (j=1; j<=G; j++) {
            idx = selectindex(g :== j)
            if (rows(idx) < 2) continue
            Ui = U[idx,.]
            ti = t[idx]
            Dt = abs(ti*J(1,rows(ti),1) - J(rows(ti),1,1)*ti')
            Wt = (Dt :> 0) :* (Dt :<= L) :* (1 :- Dt/(L+1))
            M  = M + Ui' * Wt * Ui
        }
    }
    XX = invsym(cross(X,X))
    st_matrix("__Vc", XX*M*XX)
}
end

*---------------- programa: estima e grava cluster + Conley ----------------
capture program drop conleyrun
program define conleyrun
    syntax varlist(min=2 numeric ts fv) , absorb(string) id(varname) time(varname) ///
        lat(varname) lon(varname) lag(integer) spec(string)
    gettoken y xs : varlist
    tempvar s e g
    quietly reghdfe `y' `xs', absorb(`absorb') vce(cluster `id') residuals(`e')
    quietly gen byte `s' = e(sample)
    local N = e(N)
    matrix B  = e(b)
    matrix VC = e(V)
    local xt ""
    local i = 0
    foreach x of local xs {
        local ++i
        tempvar xr`i'
        quietly reghdfe `x' if `s', absorb(`absorb') residuals(`xr`i'')
        local xt "`xt' `xr`i''"
    }
    quietly egen `g' = group(`id') if `s'
    foreach c in 100 250 500 {
        mata: conley_mata("`xt'", "`e'", "`g'", "`time'", "`lat'", "`lon'", `c', `lag', "`s'")
        matrix VK`c' = __Vc
    }
    mata: conley_mata("`xt'", "`e'", "`g'", "`time'", "`lat'", "`lon'", 0, 0, "`s'")
    matrix VK0 = __Vc
    local i = 0
    foreach x of local xs {
        local ++i
        local b   = B[1,`i']
        local sc  = sqrt(VC[`i',`i'])
        local s0  = sqrt(VK0[`i',`i'])
        local s1  = sqrt(VK100[`i',`i'])
        local s2  = sqrt(VK250[`i',`i'])
        local s3  = sqrt(VK500[`i',`i'])
        post $PH ("`spec'") ("`x'") (`b') (`sc') (2*normal(-abs(`b'/`sc'))) (`s0') ///
            (`s1') (`s2') (`s3') (2*normal(-abs(`b'/`s2'))) (`N')
        di as txt "`spec' | `x': b=" %7.3f `b' "  cl=" %6.3f `sc' "  HC0=" %6.3f `s0' ///
            "  C100=" %6.3f `s1' "  C250=" %6.3f `s2' "  C500=" %6.3f `s3'
    }
end

*---------------- dados ----------------
import delimited using "$root/data/input/heterogeneity/ibge_indicators/centroides_municipio.csv", clear varnames(1)
keep id_municipio_6 lon_pw lat_pw
tempfile cent
save `cent'

use id_municipio_6 uf_num ano mes time_m int_infecciosas_intestinais_r spei_6_pw agua_rede_censo2010 ///
    using "$root/data/output/panel/dta/painel_final_v6.dta", clear
merge m:1 id_municipio_6 using `cent', keep(master match)
tab _merge
drop _merge
global Y "int_infecciosas_intestinais_r"
gen byte S   = (spei_6_pw <= -1.5)                      if !mi(spei_6_pw)
gen byte f1  = (spei_6_pw <= -2)                        if !mi(spei_6_pw)
gen byte f2  = (spei_6_pw >  -2   & spei_6_pw <= -1.5)  if !mi(spei_6_pw)
gen byte f3  = (spei_6_pw >  -1.5 & spei_6_pw <= -1)    if !mi(spei_6_pw)
gen byte f4  = (spei_6_pw >  -1   & spei_6_pw <= -0.5)  if !mi(spei_6_pw)
gen byte f6  = (spei_6_pw >=  0.5 & spei_6_pw <  1)     if !mi(spei_6_pw)
gen byte f7  = (spei_6_pw >=  1   & spei_6_pw <  1.5)   if !mi(spei_6_pw)
gen byte f8  = (spei_6_pw >=  1.5)                      if !mi(spei_6_pw)

tempname PH
global PH `PH'
postfile `PH' str40 spec str16 var double(b se_cl p_cl se_hc0 se_c100 se_c250 se_c500 p_c250) long(N) ///
    using "$outv/dell_conley_stata.dta", replace

*---------------- M: painel mensal ----------------
conleyrun $Y S, absorb(id_municipio_6 uf_num#time_m) id(id_municipio_6) time(time_m) ///
    lat(lat_pw) lon(lon_pw) lag(12) spec("M1 mensal, cauda seca")
conleyrun $Y f1 f2 f3 f4 f6 f7 f8, absorb(id_municipio_6 uf_num#time_m) id(id_municipio_6) time(time_m) ///
    lat(lat_pw) lon(lon_pw) lag(12) spec("M2 mensal, escada")

*---------------- A: painel anual ----------------
collapse (sum) Y=$Y S f1 f2 f3 f4 f6 f7 f8 (firstnm) uf_num lat_pw lon_pw agua_rede_censo2010, by(id_municipio_6 ano)
label var Y "taxa anual (soma das taxas mensais por 100 mil)"
summarize Y S
xtset id_municipio_6 ano
gen S_l1 = L.S
conleyrun Y S, absorb(id_municipio_6 uf_num#ano) id(id_municipio_6) time(ano) ///
    lat(lat_pw) lon(lon_pw) lag(2) spec("A1 anual, meses na cauda seca")
conleyrun Y S S_l1, absorb(id_municipio_6 uf_num#ano) id(id_municipio_6) time(ano) ///
    lat(lat_pw) lon(lon_pw) lag(2) spec("A2 anual, com ano anterior")
quietly reghdfe Y S S_l1, absorb(id_municipio_6 uf_num#ano) vce(cluster id_municipio_6)
lincom S + S_l1
post $PH ("A2 soma (cluster)") ("S+S_l1") (r(estimate)) (r(se)) (r(p)) (.) (.) (.) (.) (.) (e(N))
conleyrun Y f1 f2 f3 f4 f6 f7 f8, absorb(id_municipio_6 uf_num#ano) id(id_municipio_6) time(ano) ///
    lat(lat_pw) lon(lon_pw) lag(2) spec("A3 anual, escada")

*---------------- L: diferenca longa ----------------
gen byte per = 1 if ano <= 2013
replace per = 2 if ano >= 2021
keep if !mi(per)
collapse (mean) Y S (firstnm) uf_num lat_pw lon_pw agua_rede_censo2010, by(id_municipio_6 per)
reshape wide Y S, i(id_municipio_6) j(per)
gen dY = Y2 - Y1
gen dS = S2 - S1
summarize dY dS
quietly summarize agua_rede_censo2010
gen z_rede = (agua_rede_censo2010 - r(mean))/r(sd)
gen dS_z = dS * z_rede
gen byte um = 1
conleyrun dY dS, absorb(uf_num) id(id_municipio_6) time(um) ///
    lat(lat_pw) lon(lon_pw) lag(0) spec("L1 diferenca longa")
conleyrun dY dS dS_z z_rede, absorb(uf_num) id(id_municipio_6) time(um) ///
    lat(lat_pw) lon(lon_pw) lag(0) spec("L2 diferenca longa x rede")

postclose `PH'
use "$outv/dell_conley_stata.dta", clear
format b se_* p_* %9.4f
list, clean noobs
export delimited using "$outv/dell_conley_stata.csv", replace
log close
