*==============================================================================
* TCC - Seca do El Nino e custos de saude publica na Amazonia Legal
* Estimacao sobre o painel v5 (2009-2025)
* [v6: populacao = serie interpolada entre os Censos 2010 e 2022; populacao_ibge = serie original; todas as taxas recalculadas]
* PAINEL v5: painel_final_v6.dta = v4 restrito a 2009-2025 (760 municipios x 204 meses = 155.040 obs.)
* mais as variaveis do SIVEP-DDA (dda_*) e do SIVEP-Malaria (mal_*). 2008 sai porque o SIH esta
* truncado ate nov/2008. Resultados em $root/data/output/model_results/v6.
*
* Arquivo NOVO. Nao substitui TCC_analise_final.do.
* Le painel_final_v2.dta e nao reconstroi nada: toda a montagem esta nos
* notebooks 06 e 07, que ja rodaram suas proprias verificacoes.
*
* Estrutura
*   1  Configuracao (unico bloco a editar)
*   2  Preparo: faixas, moderadores padronizados, amostras
*   3  T1  Descritivas e SUPORTE COMUM
*   4  T2  Especificacao principal (funcao escada)
*   5  T3  Cauda seca e testes de forma funcional
*   6  T4  Horse race das heterogeneidades
*   7  T5  Mecanismo do fogo (o nulo respiratorio)
*   8  T6  Oferta: incidencia ou acesso?
*   9  T7  Custo hospitalar por causa, e calibracao do custo por El Nino
*  10  T8  Robustez
*  11  Figuras
*
* Este arquivo nao depende de coefplot, marginsplot nem boottest: nenhum dos
* tres esta instalado nesta maquina. As figuras sao montadas com twoway do
* Stata oficial. Se coefplot for instalado depois, nada quebra.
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
global figs  "$FIG"

* --- escolhas de especificacao ------------------------------------------------
global SPEI   "spei_6_pw"                        // indice de seca
global ABSORB "id_municipio_6 uf_num#time_m"     // efeitos fixos
global CLUST  "id_municipio_6"                   // cluster

* Desfechos. A ordem importa: o primeiro e' o principal.
global Y_PRIN "int_infecciosas_intestinais_r"
global Y_SEC  "int_desidr_nutric_r int_respiratorias_r valor_real_r obitos_hospitalares_r"
global Y_FALS "casos_lepto_r"                    // falsificacao: doenca de enchente
global Y_PLAC "int_placebo_eletivas_r"           // placebo: eletivas
global Y_TODOS "$Y_PRIN $Y_SEC $Y_FALS $Y_PLAC"

* Moderadores do horse race.
* NAO usar /// dentro de aspas: o Stata nao trata /// como continuacao dentro
* de uma string, entao a aspa nunca fecha e o global falha com "invalid
* syntax". Para quebrar a linha, some ao global em duas atribuicoes.
global MODS  "pct_floresta z_secura_base log_pib_pc_pre2008 pct_agua_rede"
global MODS  "$MODS pct_area_ti_consolidada cobertura_esf_pct"

* Janela de base dos moderadores.
* Dois dos moderadores VARIAM NO TEMPO (cobertura_esf_pct e leitos_sus_100k) e
* respondem ao proprio choque - o bloco T6 testa exatamente isso. Usa-los em
* nivel contemporaneo como moderador seria bad control. A solucao e fixar cada
* moderador na media de uma janela anterior a qualquer El Nino do periodo.
* Para os moderadores invariantes no tempo a media da janela devolve o proprio
* valor, entao a mesma regra serve para todos.
global BASE0 2009      // v5: o painel comeca em 2009 (antes: 2008)
global BASE1 2012

* Ano-base dos valores reais. Tem de ser igual ao ANO_BASE_DEFLATOR do
* notebook 06, que gerou fator_real - aqui a variavel serve so para rotular as
* tabelas de custo, mas um rotulo errado num numero em reais e' um erro caro.
global ANO_BASE 2026

capture log close
log using "$out/log_modelos_v2.txt", replace text

* --- pacotes ------------------------------------------------------------------
* reghdfe e estout sao obrigatorios; os demais degradam com aviso.
foreach pk in reghdfe estout {
    capture which `pk'
    if _rc {
        di as error "Pacote obrigatorio ausente: `pk'"
        di as error "  ssc install `pk', replace"
        exit 199
    }
}
global TEM_PPML = 0
capture which ppmlhdfe
if !_rc global TEM_PPML = 1
global TEM_BOOT = 0
capture which boottest
if !_rc global TEM_BOOT = 1
global TEM_CPLOT = 0
capture which coefplot
if !_rc global TEM_CPLOT = 1
di as text "  opcionais: ppmlhdfe=$TEM_PPML boottest=$TEM_BOOT coefplot=$TEM_CPLOT"
di as text "  (ausentes nao quebram nada; para instalar: ssc install <nome>)"

*==============================================================================
* 2. PREPARO
*==============================================================================

use "$data/painel_final_v6.dta", clear

* --- guardas: falhar alto e cedo, nunca em silencio --------------------------
foreach v in $SPEI id_municipio_6 uf_num time_m populacao ano mes {
    capture confirm variable `v'
    if _rc {
        di as error "Variavel obrigatoria ausente: `v'"
        exit 111
    }
}

qui count
di as text "Painel carregado: " as result r(N) as text " observacoes"

* painel declarado. Refazer isso depois de CADA merge e' regra, nao zelo:
* os operadores L. e F. dependem da ordenacao e ela se perde em silencio.
sort id_municipio_6 time_m
xtset id_municipio_6 time_m
assert !mi($SPEI)

* --- funcao escada -----------------------------------------------------------
* Categorias de 0,5 desvio-padrao do SPEI. A referencia e' a faixa neutra (5).
* Impor linearidade a um efeito concentrado na cauda o dilui ate o zero: com
* 3,3% das observacoes em seca extrema, uma inclinacao constante e' uma media
* entre um efeito grande e raro e um efeito nulo e frequente.
capture drop faixa
gen byte faixa = .
replace faixa = 1 if $SPEI <= -2                     & !mi($SPEI)
replace faixa = 2 if $SPEI >  -2   & $SPEI <= -1.5
replace faixa = 3 if $SPEI >  -1.5 & $SPEI <= -1
replace faixa = 4 if $SPEI >  -1   & $SPEI <= -0.5
replace faixa = 5 if $SPEI >  -0.5 & $SPEI <   0.5
replace faixa = 6 if $SPEI >=  0.5 & $SPEI <   1
replace faixa = 7 if $SPEI >=  1   & $SPEI <   1.5
replace faixa = 8 if $SPEI >=  1.5                   & !mi($SPEI)
assert !mi(faixa) if !mi($SPEI)

label define lfaixa 1 "SPEI<=-2 (extrema)"  2 "(-2,-1.5] (severa)" ///
                    3 "(-1.5,-1] (moderada)" 4 "(-1,-0.5] (leve)"  ///
                    5 "(-0.5,0.5) neutro"  6 "[0.5,1)"             ///
                    7 "[1,1.5)"            8 ">=1.5 (muito umido)", replace
label values faixa lfaixa

* indicador de cauda seca, usado nas interacoes
capture drop seca_forte
gen byte seca_forte = (faixa <= 2) if !mi(faixa)
label var seca_forte "Seca severa ou extrema (SPEI <= -1,5)"

* --- moderadores: valor de base e padronizacao -------------------------------
* Duas decisoes, ambas deliberadas:
*
* (1) BASE PRE-TRATAMENTO. Cada moderador e' fixado na media $BASE0-$BASE1.
*     Para pct_floresta, z_secura_base, log_pib_pc_pre2008, pct_agua_rede e
*     pct_area_ti_consolidada isso nao muda nada - sao invariantes no tempo.
*     Para cobertura_esf_pct muda tudo: a variavel responde ao choque, e usar
*     o valor contemporaneo como moderador seria condicionar num desfecho.
*
* (2) PADRONIZACAO ENTRE MUNICIPIOS, nao entre observacoes: senao municipios
*     com mais meses pesam mais na media e no desvio, e o coeficiente da
*     interacao deixa de ser "por desvio-padrao entre municipios".
*
* A variavel gerada chama-se zb_<nome> (z de base). No caso de z_secura_base o
* resultado e' zb_z_secura_base: o indice ja vinha padronizado do passo 01, e
* repadronizar e' um reescalonamento inocuo mantido por uniformidade.
capture drop _prim
bysort id_municipio_6 (time_m): gen byte _prim = (_n == 1)

global ZMODS ""
foreach m of global MODS {
    capture confirm variable `m'
    if _rc {
        di as error "Moderador ausente: `m' - remova-o de MODS"
        exit 111
    }
    capture drop _base zb_`m'
    bysort id_municipio_6: egen double _base = ///
        mean(cond(inrange(ano, $BASE0, $BASE1), `m', .))
    qui summarize _base if _prim
    if r(sd) == 0 | r(N) == 0 {
        di as error "Moderador sem variacao entre municipios: `m'"
        exit 111
    }
    gen double zb_`m' = (_base - r(mean)) / r(sd)
    label var zb_`m' "`m' na base $BASE0-$BASE1, padronizado entre municipios"
    global ZMODS "$ZMODS zb_`m'"
    qui count if _prim & mi(_base)
    if r(N) > 0 di as text "  `m': " as result r(N) as text " municipios sem valor de base"
    drop _base
}

* --- amostra de estimacao ----------------------------------------------------
* Um municipio so contribui para a identificacao se variar de faixa. Municipios
* sempre neutros nao ajudam e inflam artificialmente o N.
* nvals() vem do egenmore (SSC) e nao do Stata oficial. Contando na mao:
capture drop tag_faixa n_faixas amostra
bysort id_municipio_6 faixa: gen byte tag_faixa = (_n == 1) if !mi(faixa)
bysort id_municipio_6: egen n_faixas = total(tag_faixa)
drop tag_faixa
gen byte amostra = (n_faixas >= 2)

* bysort reordenou os dados; devolver a ordem do painel antes de qualquer
* operador de serie temporal
sort id_municipio_6 time_m
xtset id_municipio_6 time_m

qui count if amostra
di as text "Municipio-meses na amostra de estimacao: " as result r(N)
qui levelsof id_municipio_6 if !amostra, local(semvar)
if "`semvar'" != "" di as text "Municipios sem variacao de faixa: `: word count `semvar''"

* --- amostra comum do horse race ---------------------------------------------
* pct_agua_rede tem ~20% de missing. Sem uma amostra comum, as regressoes de um
* moderador por vez (T4a) rodam em amostras diferentes entre si E diferentes da
* regressao conjunta (T4b) - e ai a comparacao "o coeficiente sobreviveu?"
* confunde mudanca de especificacao com mudanca de amostra.
capture drop amostra_hr
gen byte amostra_hr = amostra
foreach z of global ZMODS {
    replace amostra_hr = 0 if mi(`z')
}
qui count if amostra
local n_a = r(N)
qui count if amostra_hr
di as text "Amostra do horse race: " as result r(N) as text " de `n_a' " ///
   as text "(" as result %4.1f 100*r(N)/`n_a' as text "% - o corte e' pct_agua_rede)"

*==============================================================================
* 3. T1 - DESCRITIVAS E SUPORTE COMUM
*==============================================================================

di _n(2) as text "{hline 78}"
di as text "T1. Descritivas"
di as text "{hline 78}"

estpost summarize $Y_TODOS $SPEI populacao if amostra, detail
esttab using "$out/T1a_descritivas.rtf", replace ///
    cells("mean(fmt(2)) sd(fmt(2)) p50(fmt(2)) min(fmt(2)) max(fmt(2)) count(fmt(0))") ///
    label nonumber title("Tabela 1a. Estatisticas descritivas")

tabulate faixa if amostra

* --- SUPORTE COMUM -----------------------------------------------------------
* O teste decisivo do desenho. Se municipios com muita floresta nunca sofrem
* seca severa, a interacao floresta x seca nao e' identificada - ela seria
* extrapolacao, nao comparacao. A tabela abaixo tem de ir para o texto.
di _n as text "{hline 78}"
di as text "T1b. SUPORTE COMUM: distribuicao de faixas por tercil de moderador"
di as text "{hline 78}"

tempname sup
postfile `sup' str32 moder tercil pct_extrema pct_severa n_munic_com_seca ///
    using "$out/T1b_suporte_comum.dta", replace

foreach m of global MODS {
    * Os tercis vem do MESMO valor de base usado nas interacoes (zb_`m'), nao
    * do valor contemporaneo no primeiro mes. Se a tabela de suporte comum
    * descrevesse um moderador e o horse race usasse outro, ela nao serviria
    * para julgar a identificacao do horse race.
    capture drop terc_`m' _tt
    xtile _tt = zb_`m' if _prim, nq(3)
    bysort id_municipio_6: egen byte terc_`m' = max(_tt)
    drop _tt

    * xtile com massa concentrada num valor NAO devolve 3 grupos iguais.
    * pct_area_ti_consolidada tem 65% de municipios em zero e cobertura_esf_pct
    * tem teto em 100: os cortes coincidem e o resultado sai com grupos
    * degenerados - as vezes so dois, as vezes tres com um deles minusculo.
    * Um "tercil" que na verdade e' outra coisa muda a leitura da tabela, entao
    * o script avisa e percorre apenas os niveis que existem de fato.
    qui levelsof terc_`m', local(niv)
    local nniv : word count `niv'
    qui count if _prim & !mi(terc_`m')
    local nmun = r(N)
    local menor = .
    foreach t of local niv {
        qui count if _prim & terc_`m' == `t'
        if r(N) < `menor' local menor = r(N)
    }
    if `nniv' < 3 {
        di _n as error "  ATENCAO: `m' rende so `nniv' grupos (`niv'), nao 3."
        di as error "  Ha massa concentrada num valor unico. Leia a linha abaixo" ///
                    " como comparacao entre `nniv' grupos."
    }
    else if `menor' < 0.10*`nmun' {
        di _n as error "  ATENCAO: `m' tem grupo com so `menor' de `nmun' municipios."
        di as error "  Os tercis sao muito desiguais - a massa concentrada num" ///
                    " valor empurra os cortes."
    }

    di _n as text "--- `m' ---"
    tabulate terc_`m' faixa if amostra, row nofreq

    foreach t of local niv {
        qui count if terc_`m' == `t' & amostra
        local den = r(N)
        if `den' > 0 {
            qui count if terc_`m' == `t' & faixa == 1 & amostra
            local pe = 100*r(N)/`den'
            qui count if terc_`m' == `t' & faixa == 2 & amostra
            local ps = 100*r(N)/`den'
            qui levelsof id_municipio_6 if terc_`m' == `t' & seca_forte == 1, local(mm)
            post `sup' ("`m'") (`t') (`pe') (`ps') (`: word count `mm'')
        }
    }
}
postclose `sup'

preserve
    use "$out/T1b_suporte_comum.dta", clear
    list, sepby(moder) noobs
    export delimited using "$out/T1b_suporte_comum.csv", replace
restore

*==============================================================================
* 4. T2 - ESPECIFICACAO PRINCIPAL (FUNCAO ESCADA)
*==============================================================================

di _n(2) as text "{hline 78}"
di as text "T2. Funcao escada - efeito por faixa de SPEI"
di as text "{hline 78}"

* Nomear a estimativa com o nome do desfecho estoura o limite do Stata: o
* nome interno leva o prefixo _est_, e "_est_m_int_infecciosas_intestinais_r"
* tem 36 caracteres contra o maximo de 32. Dai o erro "invalid name". Por isso
* as estimativas sao numeradas e o nome do desfecho vai para o titulo da coluna.
eststo clear
local i = 0
local titulos ""
foreach y of global Y_TODOS {
    capture confirm variable `y'
    if _rc {
        di as error "  desfecho ausente, pulando: `y'"
        continue
    }
    qui reghdfe `y' ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
    qui summarize `y' if e(sample)
    estadd scalar media_dep = r(mean)
    local ++i
    eststo m`i'
    local titulos `"`titulos' "`y'""'
    di as text "  `y': N = " as result e(N) as text ", media = " as result %6.2f r(mean)
}

esttab using "$out/T2_escada.rtf", replace ///
    b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) ///
    keep(*.faixa) label mtitles(`titulos') ///
    scalars("media_dep Media do desfecho") ///
    title("Tabela 2. Efeito da seca por faixa de SPEI (referencia: faixa neutra)") ///
    addnotes("EF: municipio e UF x mes. Erros agrupados por municipio.")

esttab, b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) keep(*.faixa) label

*==============================================================================
* 5. T3 - CAUDA SECA E FORMA FUNCIONAL
*==============================================================================

di _n(2) as text "{hline 78}"
di as text "T3. Cauda seca e testes de forma funcional"
di as text "{hline 78}"

eststo clear
local i = 0
local titulos ""
foreach y of global Y_TODOS {
    capture confirm variable `y'
    if _rc continue

    * (a) efeito medio da cauda seca
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    qui summarize `y' if e(sample)
    local md = r(mean)
    estadd scalar media_dep = `md'
    estadd scalar pct_media = 100*_b[seca_forte]/`md'
    local ++i
    eststo t`i'
    local titulos `"`titulos' "`y'""'

    di as text "  `y': b = " as result %8.3f _b[seca_forte] ///
       as text " (" as result %5.1f 100*_b[seca_forte]/`md' as text "% da media)" ///
       as text ", p = " as result %5.3f (2*ttail(e(df_r), abs(_b[seca_forte]/_se[seca_forte])))

    * (b) LINEARIDADE. O teste correto poe as duas formas na MESMA regressao e
    * pergunta se as faixas acrescentam algo alem da inclinacao linear.
    * Rodar testparm i.faixa sem o termo linear testaria outra hipotese - "a
    * seca tem algum efeito" - que nao e' o que interessa aqui.
    qui reghdfe `y' c.$SPEI ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
    qui testparm i.faixa
    di as text "     escada acrescenta sobre o linear: F = " as result %6.2f r(F) ///
       as text ", p = " as result %5.3f r(p)

    * (c) gradiente DENTRO da cauda seca: extrema difere de severa?
    qui reghdfe `y' ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
    qui test 1.faixa = 2.faixa
    di as text "     extrema vs severa: F = " as result %6.2f r(F) ///
       as text ", p = " as result %5.3f r(p)
}

esttab using "$out/T3_cauda_seca.rtf", replace ///
    b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) keep(seca_forte) label mtitles(`titulos') ///
    scalars("media_dep Media do desfecho" "pct_media Efeito em % da media") ///
    title("Tabela 3. Efeito medio da cauda seca (SPEI <= -1,5)")

*==============================================================================
* 6. T4 - HORSE RACE DAS HETEROGENEIDADES
*==============================================================================

di _n(2) as text "{hline 78}"
di as text "T4. Horse race: qual moderador sobrevive aos demais?"
di as text "{hline 78}"
di as text "Todas as interacoes entram JUNTAS, e na MESMA amostra das regressoes"
di as text "isoladas. Um moderador que so aparece sozinho provavelmente esta"
di as text "capturando outro."

* Interacoes construidas a mao, em vez de c.seca_forte##c.zb_`m'.
*
* Motivo: com ## e varios moderadores, o Stata repete o efeito principal de
* seca_forte em cada termo e ainda inclui os efeitos principais dos
* moderadores - que sao TODOS invariantes no tempo (fixados na janela
* $BASE0-$BASE1) e portanto colineares com o efeito fixo de municipio. Eles
* saem da regressao como 0.000 com erro-padrao (.), e na tabela viram linhas
* vazias que nem coeflabels() consegue rotular, porque o nome interno do termo
* omitido nao e' o mesmo do termo estimado. Com a interacao explicita cada
* coluna tem um nome proprio, curto e legivel, e nada e' descartado em
* silencio.
foreach m of global MODS {
    capture drop x_`m'
    gen double x_`m' = seca_forte * zb_`m'
    label var x_`m' "seca forte x `m'"
}
local KP ""
foreach m of global MODS {
    local KP "`KP' x_`m'"
}

* --- (a) uma interacao por vez, na amostra comum -----------------------------
eststo clear
foreach m of global MODS {
    qui reghdfe $Y_PRIN seca_forte x_`m' if amostra_hr, ///
        absorb($ABSORB) vce(cluster $CLUST)
    eststo s_`m'
    di as text "  isolado - `m': b(interacao) = " ///
       as result %8.3f _b[x_`m'] ///
       as text ", p = " as result %5.3f ///
       (2*ttail(e(df_r), abs(_b[x_`m']/_se[x_`m'])))
}
esttab using "$out/T4a_interacoes_isoladas.rtf", replace ///
    b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(seca_forte `KP') mtitles($MODS) ///
    title("Tabela 4a. Heterogeneidade, um moderador por vez (amostra comum)") ///
    addnotes("Desfecho: $Y_PRIN. Moderadores fixados na media $BASE0-$BASE1.")

* --- (b) todos simultaneamente ----------------------------------------------
local termos "seca_forte `KP'"

eststo clear
local i = 0
local titulos ""
foreach y of global Y_TODOS {
    capture confirm variable `y'
    if _rc continue
    qui reghdfe `y' `termos' if amostra_hr, absorb($ABSORB) vce(cluster $CLUST)
    local ++i
    eststo h`i'
    local titulos `"`titulos' "`y'""'
}
esttab using "$out/T4b_horse_race.rtf", replace ///
    b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(seca_forte `KP') mtitles(`titulos') ///
    title("Tabela 4b. Horse race - todas as interacoes simultaneas") ///
    addnotes("Cada coeficiente de interacao e' o efeito diferencial da cauda seca" ///
             "por desvio-padrao do moderador, condicional aos demais moderadores." ///
             "Moderadores fixados na media $BASE0-$BASE1." ///
             "Os efeitos principais dos moderadores nao entram: sao invariantes" ///
             "no tempo e ja estao no efeito fixo de municipio.")

esttab, b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(seca_forte `KP')

* --- (c) efeito da seca por tercil de floresta, em niveis --------------------
* Mais legivel que o coeficiente da interacao para quem le o texto.
*
* NAO usar margins aqui. Depois de reghdfe, "margins terc, dydx(seca_forte)"
* devolve _rc = 0 mas com todas as estimativas MISSING - o guard "if !_rc"
* passa e o script imprimiria pontos no lugar dos coeficientes. lincom sobre a
* combinacao linear funciona e devolve ep e p corretos.
di _n as text "Efeito da cauda seca por tercil de cobertura florestal:"
qui reghdfe $Y_PRIN ib1.terc_pct_floresta##c.seca_forte if amostra, ///
    absorb($ABSORB) vce(cluster $CLUST)
qui levelsof terc_pct_floresta, local(nivf)
foreach t of local nivf {
    if `t' == 1 capture lincom _b[seca_forte]
    else        capture lincom _b[seca_forte] + _b[`t'.terc_pct_floresta#c.seca_forte]
    if !_rc {
        di as text "  tercil `t': " as result %8.3f r(estimate) ///
           as text " (ep " as result %6.3f r(se) ///
           as text ", p " as result %5.3f r(p) as text ")"
    }
    else di as error "  tercil `t': lincom falhou (rc=`_rc')"
}

*==============================================================================
* 7. T5 - MECANISMO DO FOGO
*==============================================================================

di _n(2) as text "{hline 78}"
di as text "T5. O nulo respiratorio e a fumaca"
di as text "{hline 78}"
di as text "Hipotese: a seca nao agride o pulmao diretamente. Ela seca a"
di as text "biomassa, o fogo se propaga, e a fumaca viaja. Se for isso, o"
di as text "efeito respiratorio aparece na fumaca REGIONAL, nao no fogo local."

capture confirm variable fumaca_idw250
if _rc {
    di as error "  fumaca_idw250 ausente - bloco T5 pulado"
}
else {
    * primeiro estagio conceitual: a seca aumenta o fogo?
    eststo clear
    foreach y in log1p_focos_mun log1p_fumaca_idw250 {
        capture confirm variable `y'
        if _rc continue
        qui reghdfe `y' ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
        eststo f_`y'
        di as text "  seca -> `y': b(extrema) = " as result %8.3f _b[1.faixa] ///
           as text ", b(severa) = " as result %8.3f _b[2.faixa]
    }
    esttab using "$out/T5a_seca_para_fogo.rtf", replace ///
        b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) keep(*.faixa) label ///
        title("Tabela 5a. Da seca ao fogo e a fumaca")

    * a fumaca explica o desfecho respiratorio?
    * Leitura com cuidado: fumaca nao e' aleatoria e responde ao mesmo tempo
    * seco que a faixa de SPEI. Estas colunas sao DECOMPOSICAO DE MECANISMO,
    * nao efeito causal da fumaca - o coeficiente da fumaca herda tudo o que
    * seca e fumaca compartilham.
    eststo clear
    qui reghdfe int_respiratorias_r ib5.faixa if amostra, ///
        absorb($ABSORB) vce(cluster $CLUST)
    eststo r_base
    qui reghdfe int_respiratorias_r c.log1p_fumaca_idw250 if amostra, ///
        absorb($ABSORB) vce(cluster $CLUST)
    eststo r_fumaca
    qui reghdfe int_respiratorias_r ib5.faixa c.log1p_fumaca_idw250 if amostra, ///
        absorb($ABSORB) vce(cluster $CLUST)
    eststo r_ambos
    qui reghdfe int_respiratorias_r ib5.faixa c.log1p_fumaca_idw250 ///
        c.log1p_focos_mun if amostra, absorb($ABSORB) vce(cluster $CLUST)
    eststo r_local

    esttab r_base r_fumaca r_ambos r_local using "$out/T5b_fumaca_respiratorio.rtf", ///
        replace b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) label ///
        mtitles("So faixas" "So fumaca" "Faixas+fumaca" "+ fogo local") ///
        title("Tabela 5b. Internacoes respiratorias: seca, fumaca regional e fogo local") ///
        addnotes("Se a fumaca regional e' significante e o fogo local nao, o canal" ///
                 "e' transporte atmosferico, nao queimada no proprio municipio." ///
                 "Decomposicao de mecanismo: a fumaca nao e' exogena.")

    esttab r_base r_fumaca r_ambos r_local, b(3) se(3) ///
        star(* 0.10 ** 0.05 *** 0.01) label

    * o mesmo para o desfecho principal: a diarreia NAO deve responder a fumaca
    qui reghdfe $Y_PRIN ib5.faixa c.log1p_fumaca_idw250 if amostra, ///
        absorb($ABSORB) vce(cluster $CLUST)
    di as text "  placebo do canal: fumaca -> diarreia, b = " ///
       as result %8.4f _b[c.log1p_fumaca_idw250] ///
       as text ", p = " as result %5.3f ///
       (2*ttail(e(df_r), abs(_b[c.log1p_fumaca_idw250]/_se[c.log1p_fumaca_idw250])))
}

*==============================================================================
* 8. T6 - INCIDENCIA OU ACESSO?
*==============================================================================

di _n(2) as text "{hline 78}"
di as text "T6. Internacao mede doenca ou mede oferta?"
di as text "{hline 78}"
di as text "Internacao so acontece se houver leito. Se a oferta muda junto com"
di as text "a seca, o coeficiente confunde incidencia com capacidade instalada."

eststo clear

* a oferta responde a seca? (se responder, e' bad control - so diagnostico)
* E' este teste que justifica usar os moderadores de oferta em valor de BASE
* ($BASE0-$BASE1) e nao contemporaneo no bloco T4.
foreach y in leitos_sus_100k cobertura_esf_pct n_estab_reportando {
    capture confirm variable `y'
    if _rc continue
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    di as text "  seca -> `y': b = " as result %8.3f _b[seca_forte] ///
       as text ", p = " as result %5.3f ///
       (2*ttail(e(df_r), abs(_b[seca_forte]/_se[seca_forte])))
}

* heterogeneidade por oferta, com a oferta fixada na base.
* Interacao explicita pelo mesmo motivo do bloco T4: o efeito principal do
* moderador e' invariante no tempo e ja esta no efeito fixo de municipio.
qui reghdfe $Y_PRIN seca_forte x_cobertura_esf_pct if amostra, ///
    absorb($ABSORB) vce(cluster $CLUST)
eststo o_esf

capture confirm variable leitos_sus_100k
if !_rc {
    capture drop _base zb_leitos x_leitos
    bysort id_municipio_6: egen double _base = ///
        mean(cond(inrange(ano, $BASE0, $BASE1), leitos_sus_100k, .))
    qui summarize _base if _prim
    gen double zb_leitos = (_base - r(mean))/r(sd)
    label var zb_leitos "Leitos SUS por 100 mil na base $BASE0-$BASE1, padronizado"
    drop _base
    gen double x_leitos = seca_forte * zb_leitos
    label var x_leitos "seca forte x leitos SUS por 100 mil (base)"
    qui reghdfe $Y_PRIN seca_forte x_leitos if amostra, ///
        absorb($ABSORB) vce(cluster $CLUST)
    eststo o_leitos
}

* desfechos que NAO dependem de leito: DDA (SIVEP-DDA, diarreia leve) e malaria (SIVEP-Malaria)
foreach y in dda_casos_sem_r mal_pos_inf_r {
    capture confirm variable `y'
    if _rc continue
    qui reghdfe `y' seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    eststo inc_`y'
    di as text "  incidencia (nao depende de leito) - `y': b = " ///
       as result %8.4f _b[seca_forte] as text ", p = " as result %5.3f ///
       (2*ttail(e(df_r), abs(_b[seca_forte]/_se[seca_forte])))
}

esttab using "$out/T6_oferta.rtf", replace ///
    b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) label ///
    title("Tabela 6. Oferta de servicos e o que ela faz com a estimativa")

*==============================================================================
* 9. T7 - CUSTO HOSPITALAR DA CAUSA AFETADA
*==============================================================================
* O gasto TOTAL da AIH da nulo ruidoso, e isso era previsivel: as causas
* sensiveis a seca respondem por cerca de 2% do gasto hospitalar da regiao.
* Um efeito concentrado nelas se dilui a zero no agregado. Estimar sobre o
* gasto DA CAUSA AFETADA troca um nulo sobre o agregado por uma estimativa
* direta sobre o que o choque de fato move - e transforma o custo de
* calibracao em resultado.

di _n(2) as text "{hline 78}"
di as text "T7. Custo hospitalar por causa"
di as text "{hline 78}"

* --- amostra: exclui anos com cobertura truncada do SIH ----------------------
* A tabela aihs_reduzidas da Base dos Dados nao tem competencia 2008: comeca
* em 2009. O que aparece em 2008 no painel sao AIHs de competencia 2009 cuja
* data de internacao caiu em 2008 - ou seja, so as de faturamento tardio, que
* nao sao amostra aleatoria (o atraso correlaciona com gravidade e permanencia).
* Sao ~115 mil internacoes contra ~1,5 milhao nos demais anos.
capture drop sih_ok
gen byte sih_ok = 1
capture confirm variable sih_cobertura_parcial
if !_rc {
    replace sih_ok = (sih_cobertura_parcial == 0)
    qui levelsof ano if sih_cobertura_parcial == 1, local(anos_ruins)
    qui count if amostra & !sih_ok
    di as error "  SIH truncado em: `anos_ruins' - " r(N) " linhas fora desta secao"
}

global Y_CUSTO "valor_real_infec_intest_r valor_real_desidr_nutric_r"
global Y_CUSTO "$Y_CUSTO valor_real_respirat_r valor_real_eletivas_r"
global Y_CUSTO "$Y_CUSTO valor_real_urgencia_r valor_real_r"

eststo clear
local i = 0
local titulos ""
foreach y of global Y_CUSTO {
    capture confirm variable `y'
    if _rc {
        di as error "  ausente, pulando: `y'"
        continue
    }
    qui reghdfe `y' seca_forte if amostra & sih_ok, absorb($ABSORB) vce(cluster $CLUST)
    qui summarize `y' if e(sample)
    local md = r(mean)
    estadd scalar media_dep = `md'
    estadd scalar pct_media = 100*_b[seca_forte]/`md'
    local ++i
    eststo c`i'
    local titulos `"`titulos' "`y'""'
    di as text "  `y': b = " as result %10.2f _b[seca_forte] ///
       as text " (" as result %6.1f 100*_b[seca_forte]/`md' as text "% da media)" ///
       as text ", p = " as result %5.3f ///
       (2*ttail(e(df_r), abs(_b[seca_forte]/_se[seca_forte])))
}

esttab using "$out/T7_custo_por_causa.rtf", replace ///
    b(2) se(2) star(* 0.10 ** 0.05 *** 0.01) keep(seca_forte) label ///
    mtitles(`titulos') scalars("media_dep Media do desfecho" "pct_media Efeito em % da media") ///
    title("Tabela 7. Gasto hospitalar por causa, R$ de $ANO_BASE por 100 mil habitantes") ///
    addnotes("Amostra exclui anos com cobertura truncada do SIH." ///
             "Deflacionado pela mesma serie que valor_real.")

esttab, b(2) se(2) star(* 0.10 ** 0.05 *** 0.01) keep(seca_forte) ///
    mtitles(`titulos') scalars("pct_media Efeito em % da media")

* --- escada no gasto da causa afetada ----------------------------------------
capture confirm variable valor_real_infec_intest_r
if !_rc {
    qui reghdfe valor_real_infec_intest_r ib5.faixa if amostra & sih_ok, ///
        absorb($ABSORB) vce(cluster $CLUST)
    eststo esc_custo
    esttab esc_custo using "$out/T7b_escada_custo.rtf", replace ///
        b(2) se(2) star(* 0.10 ** 0.05 *** 0.01) keep(*.faixa) label ///
        title("Tabela 7b. Gasto com diarreia por faixa de SPEI")
}

* --- CALIBRACAO: quanto custa um El Nino ao SUS ------------------------------
* Multiplica o efeito por 100 mil habitantes pela populacao de cada
* municipio-mes em cauda seca. O resultado e' o gasto hospitalar EXTRA
* atribuivel, em reais constantes - a grandeza que o texto precisa para dizer
* se o custo fiscal e' grande ou desprezivel.
capture confirm variable valor_real_infec_intest_r
if !_rc {
    qui reghdfe valor_real_infec_intest_r seca_forte if amostra & sih_ok, ///
        absorb($ABSORB) vce(cluster $CLUST)
    local b_custo = _b[seca_forte]
    local se_custo = _se[seca_forte]

    capture drop _atrib _atrib_lo _atrib_hi
    gen double _atrib    = `b_custo'                  * populacao/100000 ///
        if seca_forte == 1 & amostra & sih_ok
    gen double _atrib_lo = (`b_custo' - 1.96*`se_custo') * populacao/100000 ///
        if seca_forte == 1 & amostra & sih_ok
    gen double _atrib_hi = (`b_custo' + 1.96*`se_custo') * populacao/100000 ///
        if seca_forte == 1 & amostra & sih_ok

    di _n as text "Gasto hospitalar extra com diarreia atribuivel a cauda seca"
    di as text "(R$ de $ANO_BASE, milhoes, por ano):"
    di as text "  {c |}   ano {c |}   estimado {c |}  IC95 inferior {c |}  IC95 superior"
    qui levelsof ano if sih_ok, local(anos)
    foreach a of local anos {
        qui summarize _atrib if ano == `a', meanonly
        local e = r(sum)/1e6
        qui summarize _atrib_lo if ano == `a', meanonly
        local l = r(sum)/1e6
        qui summarize _atrib_hi if ano == `a', meanonly
        local h = r(sum)/1e6
        di as text "  {c |} " as result `a' as text " {c |} " ///
           as result %10.2f `e' as text " {c |} " as result %14.2f `l' ///
           as text " {c |} " as result %14.2f `h'
    }

    * agregados por evento El Nino
    foreach ev in "2015 2016" "2023 2024" {
        local a0 : word 1 of `ev'
        local a1 : word 2 of `ev'
        qui summarize _atrib if inrange(ano, `a0', `a1'), meanonly
        local e = r(sum)/1e6
        qui summarize _atrib_lo if inrange(ano, `a0', `a1'), meanonly
        local l = r(sum)/1e6
        qui summarize _atrib_hi if inrange(ano, `a0', `a1'), meanonly
        local h = r(sum)/1e6
        di _n as text "El Nino `a0'-`a1': R$ " as result %8.2f `e' ///
           as text " milhoes (IC95 " as result %6.2f `l' as text " a " ///
           as result %6.2f `h' as text ")"
    }

    * a mesma grandeza como fracao do gasto hospitalar total da regiao,
    * que e' a comparacao que decide se o custo fiscal e' ou nao o argumento
    qui summarize _atrib if sih_ok, meanonly
    local total_atrib = r(sum)
    qui summarize valor_real if amostra & sih_ok, meanonly
    local total_sus = r(sum)
    di _n as text "No periodo todo: R$ " as result %8.1f `total_atrib'/1e6 ///
       as text " milhoes de " as result %10.1f `total_sus'/1e6 ///
       as text " milhoes de gasto hospitalar total = " ///
       as result %6.4f 100*`total_atrib'/`total_sus' as text "%"
    di as text "  (fracao do gasto hospitalar do SUS na Amazonia Legal)"

    drop _atrib _atrib_lo _atrib_hi
}

*==============================================================================
* 10. T8 - ROBUSTEZ
*==============================================================================

di _n(2) as text "{hline 78}"
di as text "T8. Robustez do resultado principal"
di as text "{hline 78}"

eststo clear

* (1) baseline
qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
estadd local spec "Baseline"
eststo r1

* (2) indice alternativo de seca
capture confirm variable spei_12_pw
if !_rc {
    capture drop seca12
    gen byte seca12 = (spei_12_pw <= -1.5) if !mi(spei_12_pw)
    qui reghdfe $Y_PRIN seca12 if amostra, absorb($ABSORB) vce(cluster $CLUST)
    estadd local spec "SPEI-12"
    eststo r2
}

* (3) ponderacao por area em vez de populacao
capture confirm variable spei_6_aw
if !_rc {
    capture drop seca_aw
    gen byte seca_aw = (spei_6_aw <= -1.5) if !mi(spei_6_aw)
    qui reghdfe $Y_PRIN seca_aw if amostra, absorb($ABSORB) vce(cluster $CLUST)
    estadd local spec "Ponderado por area"
    eststo r3
}

* (4) efeitos fixos mais frouxos
qui reghdfe $Y_PRIN seca_forte if amostra, ///
    absorb(id_municipio_6 time_m) vce(cluster $CLUST)
estadd local spec "EF municipio + mes"
eststo r4

* (5) tendencia especifica por municipio
qui reghdfe $Y_PRIN seca_forte if amostra, ///
    absorb(id_municipio_6 uf_num#time_m id_municipio_6#c.time_m) vce(cluster $CLUST)
estadd local spec "+ tendencia municipal"
eststo r5

* (6) contagem com Poisson: a taxa tem 59% de zeros, e log(0) nao existe.
* Chen e Roth (2024) mostram que log(1+y) nao resolve - o coeficiente vira
* funcao da unidade de medida. PPML estima a elasticidade sem transformar.
if $TEM_PPML {
    qui ppmlhdfe int_infecciosas_intestinais seca_forte if amostra, ///
        absorb($ABSORB) vce(cluster $CLUST) exposure(populacao)
    estadd local spec "PPML (contagem)"
    eststo r6
}
else di as text "  ppmlhdfe nao instalado: ssc install ppmlhdfe"

* (7) exclui capitais - o efeito nao pode ser so Manaus e Belem
capture drop capital
gen byte capital = inlist(id_municipio_6, 130260, 150140, 110020, 160030, ///
                          140010, 510340, 211130, 172100, 120040)
qui reghdfe $Y_PRIN seca_forte if amostra & !capital, ///
    absorb($ABSORB) vce(cluster $CLUST)
estadd local spec "Sem capitais"
eststo r7

* (7b) [v5] removido: o painel ja comeca em 2009, entao a linha 'Sem 2008' coincide com a base.

* (8) exclui 2020-2021: a pandemia reorganizou toda a internacao
qui reghdfe $Y_PRIN seca_forte if amostra & !inrange(ano, 2020, 2021), ///
    absorb($ABSORB) vce(cluster $CLUST)
estadd local spec "Sem 2020-21"
eststo r8

* (9) exclui a janela 2015-2021: a identificacao passa a vir do El Nino de
* 2023-24, tendo 2009-2014 como periodo de comparacao. Nao e' "so 2023-24" -
* o contrafactual continua sendo o inicio do painel.
qui reghdfe $Y_PRIN seca_forte if amostra & (ano <= 2014 | ano >= 2022), ///
    absorb($ABSORB) vce(cluster $CLUST)
estadd local spec "Sem 2015-21 (El Nino 23-24)"
eststo r9

* (10) cluster por bacia hidrografica: a seca e' espacialmente correlacionada
* ao longo da rede de drenagem, nao dentro das fronteiras municipais.
capture confirm variable cobacia
if !_rc {
    capture drop bacia_num
    capture egen bacia_num = group(cobacia)
    if !_rc {
        capture qui reghdfe $Y_PRIN seca_forte if amostra, ///
            absorb($ABSORB) vce(cluster bacia_num)
        if !_rc {
            estadd local spec "Cluster por bacia"
            eststo r10
        }
        else di as error "  cluster por bacia falhou (rc=`_rc')"
    }
}

* (11) inferencia por wild bootstrap
if $TEM_BOOT {
    qui reghdfe $Y_PRIN seca_forte if amostra, absorb($ABSORB) vce(cluster $CLUST)
    capture boottest seca_forte, reps(999) nograph
    if !_rc di as text "  wild bootstrap p = " as result %5.3f r(p)
}
else di as text "  boottest nao instalado: ssc install boottest"

esttab using "$out/T8_robustez.rtf", replace ///
    b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) ///
    keep(seca_forte seca12 seca_aw) label nomtitle ///
    scalars("spec Especificacao") ///
    title("Tabela 8. Robustez do efeito sobre internacoes por diarreia")

esttab, b(3) se(3) star(* 0.10 ** 0.05 *** 0.01) ///
    keep(seca_forte seca12 seca_aw) scalars("spec Especificacao") label

*==============================================================================
* 10. FIGURAS
*==============================================================================
* Montadas com twoway do Stata oficial: coefplot e marginsplot nao estao
* instalados nesta maquina, e um "graph export" que falha derruba o do-file
* antes do log close.

di _n(2) as text "{hline 78}"
di as text "Figuras"
di as text "{hline 78}"

* --- rotina: guarda os coeficientes da escada num arquivo para plotar --------
capture program drop _escada
program define _escada
    syntax , salvar(string)
    tempname pf
    postfile `pf' faixa b lo hi using "`salvar'", replace
    forvalues k = 1/8 {
        if `k' == 5 {
            post `pf' (5) (0) (0) (0)
        }
        else {
            capture lincom _b[`k'.faixa]
            if !_rc post `pf' (`k') (r(estimate)) ///
                (r(estimate) - 1.96*r(se)) (r(estimate) + 1.96*r(se))
        }
    }
    postclose `pf'
end

* F1 - a escada, desfecho principal
qui reghdfe $Y_PRIN ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
tempfile f1
_escada, salvar("`f1'")
preserve
    use "`f1'", clear
    label define lf 1 "<=-2" 2 "(-2,-1.5]" 3 "(-1.5,-1]" 4 "(-1,-0.5]" ///
                    5 "neutro" 6 "[0.5,1)" 7 "[1,1.5)" 8 ">=1.5", replace
    label values faixa lf
    twoway (rcap hi lo faixa, lcolor(navy)) ///
           (connected b faixa, lcolor(navy) mcolor(navy) msymbol(D)), ///
        yline(0, lpattern(dash) lcolor(gs8)) ///
        xlabel(1(1)8, valuelabel angle(45)) ///
        xtitle("Faixa de SPEI-6") ytitle("Efeito sobre internacoes por 100 mil") ///
        title("Internacoes por doenca diarreica") ///
        subtitle("Efeito por faixa de seca, referencia = faixa neutra") ///
        note("EF: municipio e UF x mes. IC de 95%, erros agrupados por municipio.") ///
        legend(off) graphregion(color(white)) plotregion(color(white))
    graph export "$figs/F1_escada_diarreia.png", replace width(2000)
restore

* F2 - a escada para a falsificacao (sinal deve inverter)
capture confirm variable $Y_FALS
if !_rc {
    qui reghdfe $Y_FALS ib5.faixa if amostra, absorb($ABSORB) vce(cluster $CLUST)
    tempfile f2
    _escada, salvar("`f2'")
    preserve
        use "`f2'", clear
        label define lf2 1 "<=-2" 2 "(-2,-1.5]" 3 "(-1.5,-1]" 4 "(-1,-0.5]" ///
                         5 "neutro" 6 "[0.5,1)" 7 "[1,1.5)" 8 ">=1.5", replace
        label values faixa lf2
        twoway (rcap hi lo faixa, lcolor(maroon)) ///
               (connected b faixa, lcolor(maroon) mcolor(maroon) msymbol(D)), ///
            yline(0, lpattern(dash) lcolor(gs8)) ///
            xlabel(1(1)8, valuelabel angle(45)) ///
            xtitle("Faixa de SPEI-6") ytitle("Efeito sobre casos por 100 mil") ///
            title("Leptospirose (falsificacao)") ///
            subtitle("Doenca de enchente: o sinal deve se inverter") ///
            legend(off) graphregion(color(white)) plotregion(color(white))
        graph export "$figs/F2_escada_lepto.png", replace width(2000)
    restore
}

* F3 - heterogeneidade por floresta, via lincom (nao margins)
qui reghdfe $Y_PRIN ib1.terc_pct_floresta##c.seca_forte if amostra, ///
    absorb($ABSORB) vce(cluster $CLUST)
tempname pf3
tempfile f3
postfile `pf3' tercil b lo hi using "`f3'", replace
qui levelsof terc_pct_floresta, local(nivf)
foreach t of local nivf {
    if `t' == 1 capture lincom _b[seca_forte]
    else        capture lincom _b[seca_forte] + _b[`t'.terc_pct_floresta#c.seca_forte]
    if !_rc post `pf3' (`t') (r(estimate)) ///
        (r(estimate) - 1.96*r(se)) (r(estimate) + 1.96*r(se))
}
postclose `pf3'
preserve
    use "`f3'", clear
    twoway (rcap hi lo tercil, lcolor(dkgreen)) ///
           (connected b tercil, lcolor(dkgreen) mcolor(dkgreen) msymbol(D)), ///
        yline(0, lpattern(dash) lcolor(gs8)) xlabel(1(1)3) ///
        xtitle("Tercil de cobertura florestal pre-2008") ///
        ytitle("Efeito da seca severa") ///
        title("O efeito da seca cai onde ha mais floresta?") ///
        legend(off) graphregion(color(white)) plotregion(color(white))
    graph export "$figs/F3_heterogeneidade_floresta.png", replace width(2000)
restore

* F4 - fumaca e seca ao longo do tempo
capture confirm variable fumaca_idw250
if !_rc {
    preserve
        collapse (mean) $SPEI fumaca_idw250 if amostra, by(ano mes)
        gen tm = ym(ano, mes)
        format tm %tm
        twoway (line $SPEI tm, yaxis(1) lcolor(navy)) ///
               (line fumaca_idw250 tm, yaxis(2) lcolor(orange)), ///
            ytitle("SPEI-6 medio", axis(1)) ///
            ytitle("Fumaca (IDW 250 km)", axis(2)) ///
            xtitle("") title("Seca e fumaca na Amazonia Legal") ///
            legend(order(1 "SPEI-6" 2 "Fumaca")) ///
            graphregion(color(white)) plotregion(color(white))
        graph export "$figs/F4_seca_e_fumaca.png", replace width(2000)
    restore
}

*==============================================================================
* ENCERRAMENTO
*==============================================================================

capture drop _prim

di _n(2) as text "{hline 78}"
di as text "Concluido."
di as text "  Tabelas: $out"
di as text "  Figuras: $figs"
di as text "{hline 78}"
di _n as text "Leitura sugerida dos resultados:"
di as text "  T1b  suporte comum - se um tercil nao tem seca severa, a"
di as text "       heterogeneidade correspondente e' extrapolacao"
di as text "  T2   a escada deve mostrar efeito concentrado nas faixas 1-2"
di as text "  T3b  se a escada nao acrescenta sobre o linear, use o linear"
di as text "  T4b  horse race - o que sobrevive e' o achado; o que some"
di as text "       estava capturando outro moderador"
di as text "  T5b  se a fumaca regional e' significante e o fogo local nao,"
di as text "       o canal respiratorio e' transporte atmosferico"
di as text "  T6   se a oferta responde a seca, discuta acesso versus incidencia"
di as text "  T7   custo da causa afetada; a calibracao ao final da o numero"
di as text "       em milhoes de reais por evento El Nino"
di as text "  T8   linha 'Sem 2008' - se o coeficiente se mover, o baseline"
di as text "       deve passar a excluir 2008"

log close
