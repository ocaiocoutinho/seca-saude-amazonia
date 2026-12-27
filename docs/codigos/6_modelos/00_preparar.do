*==============================================================================
* Prepara a pasta de trabalho e baixa o painel final
*
* Painel, dicionario e demais arquivos:
*   https://ocaiocoutinho.github.io/seca-saude-amazonia/dados.html
*
* Este arquivo e' chamado automaticamente pelos demais do-files quando o painel
* ainda nao esta no computador. Tambem pode ser executado sozinho.
*
* Por padrao, a pasta seca_saude e' criada no diretorio corrente do Stata (o que
* o comando pwd mostra). Para usar outra pasta, defina antes de executar:
*   global root "C:/minha/pasta"
*==============================================================================
version 17
if `"$root"' == "" global root "`c(pwd)'/seca_saude"
global SITE "https://ocaiocoutinho.github.io/seca-saude-amazonia"

local pasta_atual "`c(pwd)'"

* --- pastas -------------------------------------------------------------------
foreach p in "" "/data" "/data/input" "/data/input/heterogeneity" ///
    "/data/input/heterogeneity/ibge_indicators" "/data/output" ///
    "/data/output/others" "/data/output/panel" "/data/output/panel/dta" ///
    "/data/output/model_results" "/data/output/model_results/robustez" {
    capture mkdir "$root`p'"
}

* --- painel final (cerca de 42 MB compactado e 142 MB depois de extraido) ------
capture confirm file "$root/data/output/panel/dta/painel_final_v6.dta"
if _rc {
    di as text "Baixando o painel final de $SITE/dados/painel_final_v6.zip"
    copy "$SITE/dados/painel_final_v6.zip" "$root/data/output/panel/dta/painel_final_v6.zip", replace
    quietly cd "$root/data/output/panel/dta"
    unzipfile "painel_final_v6.zip", replace
    erase "painel_final_v6.zip"
    quietly cd "`pasta_atual'"
}

* --- arquivos auxiliares --------------------------------------------------------
capture confirm file "$root/data/output/others/municipio_mesorregiao.csv"
if _rc copy "$SITE/dados/municipio_mesorregiao.csv" "$root/data/output/others/municipio_mesorregiao.csv", replace
capture confirm file "$root/data/input/heterogeneity/moderadores_sus_municipio.csv"
if _rc copy "$SITE/dados/moderadores_sus_municipio.csv" "$root/data/input/heterogeneity/moderadores_sus_municipio.csv", replace
capture confirm file "$root/data/input/heterogeneity/ibge_indicators/centroides_municipio.csv"
if _rc copy "$SITE/dados/centroides_municipio.csv" "$root/data/input/heterogeneity/ibge_indicators/centroides_municipio.csv", replace

* --- pacotes --------------------------------------------------------------------
foreach pk in ftools reghdfe ppmlhdfe estout coefplot boottest {
    capture which `pk'
    if _rc {
        di as text "Instalando `pk'"
        capture noisily ssc install `pk', replace
    }
}

di as text "Pasta de trabalho: $root"
