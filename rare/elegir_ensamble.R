# =============================================================================
# elegir_ensamble.R - eleccion final de la entrega (criterio acordado con Rodrigo el 8/12, ANTES de ver epicsin12)
#
# Criterio: seguir al profesor ("Lo que realmente funciona", 7/12): sacar internet, lags 1 y 2 sin 12 (= epicsin12),
# y entregar un ENSAMBLE de distintos LightGBM. Para no elegir la mejor de cientos de combinaciones por suerte:
#   1. Candidatos: ensambles (promedio de probabilidades, mismo peso por modelo) de 2 o mas modelos entre
#      epicsin12, epic, sin3b2 y sin3, que incluyan el modelo base. Base = epicsin12 si llego a tiempo (5 corridas de
#      experimento y al menos 3 producciones); si no, base = epic.
#   2. Se elige el de mayor ganancia media en 202106 (5 semillas, ganancia maxima suavizada como en WF_RARE.R).
#   3. Control con el segundo mes: si en 202104 (prueba m04) epic + sin3b2 sale peor que epic solo en promedio, se
#      descartan los candidatos que incluyen sin3b2. Se usa si hay al menos 3 semillas con las dos corridas.
#   4. Corte: el medio de la zona a menos de 1 M del maximo de la curva promedio del ensamble elegido en 202106,
#      redondeado a 100. [9/12] Con --corte N se usa N: Rodrigo eligio 10.250, el que menos pierde en promedio entre
#      junio (ensamble) y abril (epic solo, prueba m04).
#   5. Entrega: promedio de las producciones de cada modelo del ensamble (prob_202108), mismo peso por modelo,
#      top N en palpa.csv (un numero_de_cliente por linea, sin encabezado).
#
# Uso: Rscript elegir_ensamble.R <carpeta_resultados> [<carpeta_resultados> ...]
#      (las de competencia2 de las dos cuentas y las de competencia2_m04 de las dos cuentas)
# =============================================================================
suppressMessages(library(data.table))
raices <- commandArgs(TRUE)
CORTE_FIJO <- NA_integer_; CORTE_DOSMESES <- FALSE
if ("--corte" %in% raices) {   # [9/12] corte: un numero fijo, o "dosmeses" (el que menos pierde en promedio entre junio
  i <- which(raices == "--corte")   # con el ensamble elegido y abril con epic solo, de la prueba m04; asi salio 10.250)
  if (raices[i + 1] == "dosmeses") CORTE_DOSMESES <- TRUE else CORTE_FIJO <- as.integer(raices[i + 1])
  raices <- raices[-c(i, i + 1)]
}
if (length(raices) == 0) stop("uso: Rscript elegir_ensamble.R <carpeta> [<carpeta> ...] [--corte N]")
N_SEM <- 5L
MODELOS <- c(epicsin12 = "N", epic = "E", sin3b2 = "T", sin3 = "S")   # letra del prefijo R?_ / PR?_
GAN_POS <- 1072500; GAN_NEG <- -27500

dirs <- unlist(lapply(raices, list.dirs, recursive = TRUE))
buscar <- function(pref, mes) {
  d <- dirs[grepl(paste0("/", pref, "_[0-9]+$"), dirs) & file.exists(file.path(dirs, paste0("prob_", mes, "_ensamble.csv.gz")))]
  d <- d[!duplicated(basename(d))]
  setNames(d, sub("^.*_", "", basename(d)))
}
leer <- function(d, mes) fread(file.path(d, paste0("prob_", mes, "_ensamble.csv.gz")))[, .(numero_de_cliente, clase_ternaria, prob)]
gan_max <- function(prob, clase) {
  g <- ifelse(clase == "BAJA+2", GAN_POS, GAN_NEG)[order(-prob)]
  max(frollmean(cumsum(g), 1001, align = "center", na.rm = TRUE), na.rm = TRUE) / 1e6
}

# ---- disponibilidad
exp06 <- lapply(MODELOS, function(l) buscar(paste0("R", l), 202106))
prod08 <- lapply(MODELOS, function(l) buscar(paste0("PR", l), 202108))
disp <- data.table(modelo = names(MODELOS), corridas_202106 = sapply(exp06, length), producciones_202108 = sapply(prod08, length))
cat("==== Disponibilidad ====\n"); print(disp)
base <- if (length(exp06$epicsin12) >= N_SEM && length(prod08$epicsin12) >= 3) "epicsin12" else "epic"
cat("\nModelo base:", base, if (base == "epic") "(epicsin12 no llego: faltan corridas o producciones)" else "", "\n")
usables <- disp[corridas_202106 >= N_SEM & producciones_202108 >= 1, modelo]
if (!base %in% usables) stop("El modelo base no tiene sus corridas o producciones")
if (base == "epic") usables <- setdiff(usables, "epicsin12")
otros <- setdiff(usables, base)
candidatos <- unlist(lapply(seq_along(otros), function(k) combn(otros, k, function(x) paste(c(base, x), collapse = "+"))))
cat("Candidatos (", length(candidatos), "):", paste(candidatos, collapse = " | "), "\n")

# ---- 202106: ganancia por semilla de cada candidato (y de cada modelo solo, como referencia)
semillas <- Reduce(intersect, lapply(exp06[usables], names))
stopifnot(length(semillas) >= N_SEM)
p06 <- lapply(usables, function(m) rbindlist(lapply(semillas, function(s) leer(exp06[[m]][[s]], 202106)[, sem := s])))
names(p06) <- usables
prob_ens <- function(mods, s) {
  l <- lapply(mods, function(m) setnames(p06[[m]][sem == s, .(numero_de_cliente, clase_ternaria, prob)], "prob", paste0("p_", m)))
  x <- l[[1]]
  for (k in seq_along(l)[-1]) x <- merge(x, l[[k]][, -"clase_ternaria"], by = "numero_de_cliente")
  stopifnot(nrow(x) == nrow(l[[1]]))
  data.table(numero_de_cliente = x$numero_de_cliente, clase_ternaria = x$clase_ternaria,
             prob = rowMeans(as.matrix(x[, paste0("p_", mods), with = FALSE])))
}
evaluar <- c(candidatos, usables)
tab <- rbindlist(lapply(evaluar, function(e) {
  mods <- strsplit(e, "+", fixed = TRUE)[[1]]
  rbindlist(lapply(semillas, function(s) { x <- prob_ens(mods, s); data.table(ensamble = e, sem = s, gan = gan_max(x$prob, x$clase_ternaria)) }))
}))
w <- dcast(tab, ensamble ~ sem, value.var = "gan")
w[, media_202106 := rowMeans(.SD), .SDcols = semillas]
ref_base <- w[ensamble == base, unlist(.SD), .SDcols = semillas]
w[, gana_a_base := apply(.SD, 1, function(r) sum(r > ref_base)), .SDcols = semillas]
w[, es_candidato := ensamble %in% candidatos]
setorder(w, -es_candidato, -media_202106)
cat("\n==== 202106: ganancia por semilla (M) de candidatos y de cada modelo solo ====\n")
print(w[, c(list(ensamble = ensamble, candidato = es_candidato), lapply(.SD, round, 2), list(gana_a_base = gana_a_base)),
        .SDcols = c(semillas, "media_202106")])

# ---- control 202104 (prueba m04): epic + sin3b2 contra epic solo
m4e <- buscar("RE", 202104); m4t <- buscar("RT", 202104)
s4 <- intersect(names(m4e), names(m4t))
descartar_sin3b2 <- FALSE
if (length(s4) >= 3) {
  c4 <- rbindlist(lapply(s4, function(s) {
    e <- leer(m4e[[s]], 202104); t <- leer(m4t[[s]], 202104)
    x <- merge(e, t[, .(numero_de_cliente, prob_t = prob)], by = "numero_de_cliente"); stopifnot(nrow(x) == nrow(e))
    data.table(sem = s, epic = gan_max(x$prob, x$clase_ternaria), epic_sin3b2 = gan_max((x$prob + x$prob_t) / 2, x$clase_ternaria))
  }))
  c4[, dif := epic_sin3b2 - epic]
  cat("\n==== Control 202104: epic + sin3b2 contra epic solo (", nrow(c4), "semillas) ====\n"); print(c4[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 2) else v)])
  cat(sprintf("Dif media: %+.2f M | gana en %d de %d\n", mean(c4$dif), sum(c4$dif > 0), nrow(c4)))
  descartar_sin3b2 <- mean(c4$dif) <= 0
  cat(if (descartar_sin3b2) "-> en 202104 sale peor: se DESCARTAN los candidatos con sin3b2\n" else "-> en 202104 no sale peor: los candidatos con sin3b2 siguen\n")
  fwrite(c4, "control_202104_epic_sin3b2.csv")
} else cat("\nAVISO: la prueba de 202104 tiene", length(s4), "semillas completas (hacen falta 3): el control no se aplica\n")

finalistas <- w[es_candidato == TRUE]
if (descartar_sin3b2) finalistas <- finalistas[!grepl("sin3b2", ensamble)]
if (nrow(finalistas) == 0) stop("No quedan candidatos")
elegido <- finalistas[1, ensamble]
mods <- strsplit(elegido, "+", fixed = TRUE)[[1]]
cat("\n######## ENSAMBLE ELEGIDO:", elegido, sprintf("(media 202106: %.2f M) ########\n", finalistas[1, media_202106]))

# ---- [9/12] regla trad (fijada antes de correrlo): el LightGBM tradicional (RD_/PRD_) se suma al ensamble elegido si
# elegido + trad le gana a elegido en al menos 4 de 5 semillas en 202106 y con mayor ganancia media
trad_exp <- buscar("RD", 202106); trad_prod <- buscar("PRD", 202108)
cat("\ntrad:", length(trad_exp), "corridas en 202106 y", length(trad_prod), "producciones\n")
if (length(trad_exp) >= N_SEM && length(trad_prod) >= 3 && all(semillas %in% names(trad_exp))) {
  p06$trad <- rbindlist(lapply(semillas, function(s) leer(trad_exp[[s]], 202106)[, sem := s]))
  prod08$trad <- trad_prod
  g_de <- function(m) sapply(semillas, function(s) { x <- prob_ens(m, s); gan_max(x$prob, x$clase_ternaria) })
  rt <- data.table(sem = semillas, elegido = g_de(mods), con_trad = g_de(c(mods, "trad")), trad_solo = g_de("trad"))
  rt[, dif := con_trad - elegido]
  cat("==== Regla trad:", elegido, "+ trad contra", elegido, "en 202106 ====\n")
  print(rt[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 2) else v)])
  cat(sprintf("trad solo: media %.2f | con trad: media %.2f | dif media %+.2f | gana %d de %d\n",
              mean(rt$trad_solo), mean(rt$con_trad), mean(rt$dif), sum(rt$dif > 0), nrow(rt)))
  fwrite(rt, "regla_trad.csv")
  if (sum(rt$dif > 0) >= 4 && mean(rt$dif) > 0) {
    mods <- c(mods, "trad"); elegido <- paste(mods, collapse = "+")
    cat("-> trad ENTRA. Ensamble final:", elegido, "\n")
  } else cat("-> trad no entra\n")
} else cat("trad no llego (faltan corridas o producciones): no se evalua\n")

# ---- corte: curva del promedio de las 5 semillas del ensamble elegido
pe <- rbindlist(lapply(semillas, function(s) prob_ens(mods, s)[, sem := s]))
pe <- pe[, .(prob = mean(prob), clase_ternaria = first(clase_ternaria)), by = numero_de_cliente][order(-prob)]
acum <- cumsum(ifelse(pe$clase_ternaria == "BAJA+2", GAN_POS, GAN_NEG))
suave <- frollmean(acum, 1001, align = "center", na.rm = TRUE)
zona <- range(which(suave >= max(suave, na.rm = TRUE) - 1e6))
N <- as.integer(round(mean(zona) / 100) * 100)
if (!is.na(CORTE_FIJO)) {
  cat(sprintf("Corte del criterio (solo junio): %d. Se usa el corte fijado: %d\n", N, CORTE_FIJO))
  N <- CORTE_FIJO
}
if (CORTE_DOSMESES) {
  m4 <- buscar("RE", 202104)
  if (length(m4) >= 3) {
    a4 <- rbindlist(lapply(m4, function(d) leer(d, 202104)))[, .(prob = mean(prob), clase_ternaria = first(clase_ternaria)), by = numero_de_cliente][order(-prob)]
    s4 <- frollmean(cumsum(ifelse(a4$clase_ternaria == "BAJA+2", GAN_POS, GAN_NEG)), 1001, align = "center", na.rm = TRUE)
    ks <- seq(8000L, 12000L, by = 250L)
    tc <- data.table(envios = ks, perdida_junio = (max(suave, na.rm = TRUE) - suave[ks]) / 1e6,
                     perdida_abril = (max(s4, na.rm = TRUE) - s4[ks]) / 1e6)
    tc[, perdida_media := (perdida_junio + perdida_abril) / 2]
    fwrite(tc, "corte_dos_meses.csv")
    cat(sprintf("Corte dos meses (junio con el ensamble, abril con epic, %d semillas): criterio solo junio = %d -> se usa %d\n",
                length(m4), N, tc[which.min(perdida_media), envios]))
    N <- tc[which.min(perdida_media), envios]
  } else cat("AVISO: no hay prueba m04 de epic: queda el corte de junio\n")
}
cat(sprintf("\nCorte: maximo suavizado %.2f M en %d envios; zona a menos de 1 M: %d a %d -> N = %d (ganancia suavizada ahi: %.2f M)\n",
            max(suave, na.rm = TRUE) / 1e6, which.max(suave), zona[1], zona[2], N, suave[N] / 1e6))
if (N < 8500 || N > 14000) cat("ATENCION: el corte queda fuera de 8.500-14.000, el rango que espera el profesor\n")

# ---- entrega: promedio de producciones por modelo, mismo peso por modelo
prom_mod <- lapply(mods, function(m) {
  l <- lapply(prod08[[m]], function(d) fread(file.path(d, "prob_202108_ensamble.csv.gz"))[, .(numero_de_cliente, prob)])
  x <- rbindlist(l)[, .(prob = mean(prob), n = .N), by = numero_de_cliente]
  stopifnot(all(x$n == length(l)))
  cat(sprintf("Produccion de %s: %d corridas (%s), %d clientes\n", m, length(l), paste(names(prod08[[m]]), collapse = " "), nrow(x)))
  setnames(x[, .(numero_de_cliente, prob)], "prob", paste0("p_", m))
})
fin <- prom_mod[[1]]
for (k in seq_along(prom_mod)[-1]) fin <- merge(fin, prom_mod[[k]], by = "numero_de_cliente")
stopifnot(nrow(fin) == nrow(prom_mod[[1]]))
fin[, prob := rowMeans(as.matrix(.SD)), .SDcols = paste0("p_", mods)]
setorder(fin, -prob)
envio <- fin[1:N, numero_de_cliente]
stopifnot(!anyDuplicated(envio), !anyNA(envio))
fwrite(data.table(numero_de_cliente = envio), "palpa.csv", col.names = FALSE)
writeLines(c(paste("ensamble:", elegido), paste("envios:", N), paste("base:", base),
             paste("descarta_sin3b2_por_202104:", descartar_sin3b2)), "eleccion_final.txt")
fwrite(w, "candidatos_202106.csv")
cat("\nEscrito palpa.csv con", length(envio), "clientes de 202108 (ensamble", elegido, ")\n")
