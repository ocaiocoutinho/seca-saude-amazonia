# Contas das notas de estudo. R básico, sem pacotes ou dados externos.
# Execute no R ou no RStudio. O Overleaf compila apenas os capítulos em LaTeX.
# As tabelas usam números impressos, sem acesso aos microdados originais.

# 1. Taxas e efeitos fixos no painel didático
dados <- data.frame(cidade = c("A","A","B","B"),
                    mes = c(1,2,1,2), S = c(0,1,0,0), Y = c(18,24,10,12))
tirar_ef <- function(z) residuals(lm(z ~ cidade + factor(mes), data = dados))
s <- tirar_ef(dados$S)
y <- tirar_ef(dados$Y)
print(cbind(dados, s, y))
phi <- sum(s*y)/sum(s*s)
print(phi)
stopifnot(abs(phi-4) < 1e-8)

# 2. Teste bilateral e intervalos
ic <- function(b, ep) b + c(-1,1)*1.96*ep
print(c(t = 1.528/.512, p_normal = 2*pnorm(-abs(1.528/.512))))
print(ic(1.528,.512))
print(100*expm1(c(.04,ic(.04,.045))))
# Contagens didáticas. Com offset as taxas ajustadas se relacionam por 1,5.
ex <- data.frame(internacoes=c(9,11,8,7), pop=c(100000,100000,50000,50000),
                 seca=c(0,0,1,1))
reg <- glm(internacoes ~ seca + offset(log(pop)), family=poisson(), data=ex)
print(coef(reg))
stopifnot(abs(exp(coef(reg)[["seca"]])-1.5) < 1e-6)

# 3. Dois estágios de BKY. Em rodada(), p deve estar em ordem crescente.
rodada <- function(p, Q) {
  M <- length(p)
  i <- seq_along(p)
  u <- Q / (1 + Q)
  k <- function(n) max(c(0L, i[p <= i * u / n]))
  r1 <- k(M)
  if (r1 == 0L || r1 == M) return(r1)
  k(M - r1)
}
q_agucado <- function(p) {
  stopifnot(length(p)>0, all(is.finite(p)), all(p>=0 & p<=1))
  o <- order(p)
  ps <- p[o]
  qs <- rep(1,length(ps))
  for (Q in (1000:1)/1000) {
    r <- rodada(ps,Q)
    if (r>0) qs[seq_len(r)] <- Q
  }
  # Devolva as decisões à ordem original de entrada
  out <- numeric(length(p))
  out[o] <- qs
  out
}
stopifnot(rodada(c(.006,.021,.028,.080,.650),.05) == 4)
p <- c(.019,.060,.093,.125,.387,.431,.477,.529,.668,.687,.967)
relatado <- c(.265,.499,.517,.526,rep(1,7))
q <- q_agucado(p)
print(data.frame(p,relatado,q,BH = p.adjust(p,method="BH")))
stopifnot(abs(q[1]-.265)<1e-10, abs(q[2]-.429)<1e-10, all(q>.10))
# Limites superiores sob arredondamento convencional a três casas
print(q_agucado(p+.0005))

# 4. Exemplo de escolha ótima
s <- c(0,.25,1,2,4)
a <- pmax(0,2*sqrt(s)-1)
doenca <- 4*s/(1+a)
print(data.frame(s,a,doenca,TC=a+doenca))


# 5. Limite da Tabela 15 (secao 7.6). Oito entradas iguais a 1 sao
# um cenario conservador hipotetico, nao uma reconstrucao da familia.
quatro <- c(renda=.004, planos=.010, snis=.019, ribeirinho=.020)
p_max <- c(quatro + .0005, rep(1, 8))
Q <- .060
u <- Q/(1+Q)
stopifnot(min(p_max) < u/12, max(p_max[1:4]) < 4*u/11)
stopifnot(rodada(sort(p_max), Q) >= 4)
print(q_agucado(p_max)[1:4])

# 6. Fracao adicional da variacao da fumaca absorvida por UF e mes.
# Recebe um data.frame com colunas numericas fumaca e peso e identificadores
# municipio, uf e mes (data ano-mes). Use a amostra efetiva da regressao.
# A funcao utiliza alternancia de medias de grupo para evitar matrizes densas.
parcela_fumaca <- function(d, tol=1e-10, maxit=5000) {
  if (is.null(d$peso)) d$peso <- rep(1,nrow(d))
  nm <- c("municipio","uf","mes","fumaca","peso")
  stopifnot(nrow(d)>0, all(nm %in% names(d)), !anyNA(d[nm]),
            all(is.finite(d$fumaca)), all(is.finite(d$peso)), all(d$peso>0))
  g <- factor(d$municipio)
  h <- interaction(d$uf,d$mes,drop=TRUE)
  w <- d$peso
  centrar <- function(x, f) x - ave(x*w,f,FUN=sum)/ave(w,f,FUN=sum)
  x <- centrar(d$fumaca,g)
  s0 <- sum(w*x*x)
  if (s0<=0) stop("Sem variacao dentro dos municipios")
  for (it in seq_len(maxit)) {
    y <- centrar(centrar(x,h),g)
    if (sum(w*(y-x)^2) < tol^2*s0) return(1-sum(w*y*y)/s0)
    x <- y
  }
  stop("Rever convergencia")
}
painel_ficticio <- data.frame(municipio=c(1,1,2,2),uf="A",
                              mes=c(1,2,1,2),fumaca=c(0,4,0,2))
stopifnot(abs(parcela_fumaca(painel_ficticio)-.9)<1e-8)
