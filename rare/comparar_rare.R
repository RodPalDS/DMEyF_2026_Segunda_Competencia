# comparar_rare.R -- compara los brazos de WF_RARE.R contra el baseline y prueba ensambles de brazos.
#
# Uso:  Rscript comparar_rare.R <carpeta_exp> [<carpeta_exp_2> ...]
#   Cada carpeta contiene subcarpetas RB_<semilla>, RS_<semilla>, RF_<semilla>, RC_<semilla>, RL_<semilla>, RT_<semilla>,
#   RE_<semilla>
#   (por ejemplo, lo que juntar_resultados.sh trae de cada cuenta).
#
# Reglas fijadas ANTES de ver los resultados (acordadas el 4/12/2026; R1 corregida el mismo 4/12, antes de mirar
# la comparacion, porque con Holm no podia dar positivo nunca; control de 202104 y R3 en 5 de 5 agregados el 5/12,
# antes de ver lag12 y antes de mirar 202104 en ningun brazo):
#   R1. Cada variante sola (sin3, fe, lag12, sin3b2) contra el baseline, pareada por semilla primigenia: PASA si le gana
#       en las 5 de 5 semillas. Equivale a Wilcoxon pareado a una cola SIN ajustar, p = 1/32 = 0,031.
#       El p de Wilcoxon y el p con correccion de Holm se calculan y se muestran como INFORMATIVOS, pero no
#       deciden: con 5 semillas y Holm entre 2 o mas brazos, el p ajustado minimo es 0,0625 y nada pasaria.
#   R2. El combinado (sin3 + fe) entra como candidato solo si le gana a la MEJOR de esas dos (por mediana de la
#       diferencia contra el baseline) en al menos 4 de 5 semillas.
#   CONTROL 202104. Todas las decisiones miran un solo mes (202106), y las 5 semillas comparten ese mes. Como segundo
#       mes se usa la validacion de la busqueda: ganancia_validacion_BO_M de resumen.csv, la ganancia suavizada en
#       202104 de la mejor prueba de la busqueda (modelo entrenado hasta 202102). Es optimista, pero todos los brazos
#       siguen el mismo procedimiento, asi que la comparacion pareada entre brazos es justa.
#       Cada candidata (las que pasan R1 y el combinado si pasa R2) se compara con el baseline en 202104, pareada por
#       semilla. ALARMA si le gana en MENOS DE LA MITAD de las semillas (2 o menos de 5).
#   ELECCION. Entre las candidatas SIN alarma, la de MAYOR GANANCIA MEDIA en 202106. Si todas tienen alarma, igual se
#       elige la de mayor ganancia media, con un aviso. Si no hay candidatas, queda el baseline.
#   R3. Un ensamble de brazos (promedio de probabilidades de 202106) entra solo si le gana a lo elegido en las
#       5 de 5 semillas (antes 4 de 5: los ensambles dan ganancias chicas y no hay control de 202104 para ellos).
#   sin3b2 (agregado el 6/12, antes de correrlo): sin3 con clase positiva solo BAJA+2. Compite en R1 y en el control de
#       202104 como cualquier variante, y su ensamble con sin3 (promedio de probabilidades) entra por R3 (5 de 5).
#   REGLA EPIC (agregada el 6/12, antes de correrlo): epic = workflow Epic del profesor + sin3. No compite en R1: junta
#       piezas ya probadas (sin3, lag 12 y los ajustes del profesor), como el combinado de R2. Despues de la eleccion,
#       epic REEMPLAZA a lo elegido si le gana en al menos 4 de 5 semillas en 202106 y su ganancia media es mayor.
#       El control de 202104 no se aplica a epic: su busqueda usa todas las filas y 18 pruebas, asi que su
#       ganancia_validacion_BO_M sale mas optimista que la de los otros brazos y no es comparable (se muestra igual).
#       Los ensambles con epic entran por R3, contra lo que quede elegido.
#   REGLA EPICSIN12 (agregada el 8/12, antes de correrlo): epicsin12 = epic sin lag/delta 12 (un solo cambio). Misma
#       regla que epic, aplicada DESPUES de la de epic: reemplaza a lo elegido (normalmente epic) si le gana en al menos
#       4 de 5 semillas en 202106 y su ganancia media es mayor. Tampoco se le aplica el control de 202104. Sus
#       ensambles (por ejemplo epic + epicsin12) entran por R3, contra lo que quede elegido.
#   La ganancia es siempre la maxima de la curva suavizada (media movil de 1001 envios), igual que el baseline.
suppressMessages(library(data.table))

carpetas <- commandArgs(trailingOnly = TRUE)
if (!length(carpetas)) carpetas <- "."
GAN_ACIERTO <- 1072500
GAN_ERROR <- -27500
N_SEMILLAS <- 5L
BRAZOS <- c(RB = "baseline", RS = "sin3", RF = "fe", RC = "combinado", RL = "lag12", RT = "sin3b2", RE = "epic",
            RN = "epicsin12")
VARIANTES_R1 <- c("sin3", "fe", "lag12", "sin3b2")   # compiten en R1; el combinado entra por R2 y epic por su regla
SOLAS_R2 <- c("sin3", "fe")                # las que forman el combinado

ganancia_suave_max <- function(gan_ordenada) {
  suave <- frollmean(cumsum(gan_ordenada), n = 1001, align = "center", na.rm = TRUE)
  i <- which.max(suave)
  c(ganancia = suave[i], envios = i)
}
redondear <- function(dt) dt[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 4) else x)]

#### ---- corridas disponibles ----
corridas <- rbindlist(lapply(carpetas, function(base) {
  d <- list.dirs(base, recursive = FALSE)
  d <- d[grepl("^R[BSFCLTEN]_[0-9]+$", basename(d))]
  if (!length(d)) return(NULL)
  data.table(dir = d, prefijo = sub("_.*$", "", basename(d)), semilla = as.integer(sub("^.*_", "", basename(d))))
}))
if (!nrow(corridas)) stop("No encontre carpetas RB_/RS_/RF_/RC_/RL_/RT_/RE_/RN_<semilla> en: ", paste(carpetas, collapse = ", "))
corridas[, brazo := BRAZOS[prefijo]]
corridas[, completa := file.exists(file.path(dir, "resumen.csv")) & file.exists(file.path(dir, "prob_202106_ensamble.csv.gz"))]
corridas <- unique(corridas[completa == TRUE], by = c("prefijo", "semilla"))
cat("Corridas completas por brazo:\n"); print(corridas[, .N, by = brazo])

res <- rbindlist(lapply(seq_len(nrow(corridas)), function(i) {
  r <- fread(file.path(corridas$dir[i], "resumen.csv")); r[, dir := corridas$dir[i]]; r
}), fill = TRUE)
res[, ganancia_M := ganancia_maxima / 1e6]
if (!"ganancia_validacion_BO_M" %in% names(res)) stop("resumen.csv no tiene ganancia_validacion_BO_M")

tabla <- dcast(res, semilla_primigenia ~ brazo, value.var = "ganancia_M")
cat("\nGanancia maxima suavizada del ensamble en 202106 (M), por semilla primigenia:\n")
print(tabla[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 2) else x)])
fwrite(tabla, "comparacion_ganancia_por_semilla.csv")

tabla04 <- dcast(res, semilla_primigenia ~ brazo, value.var = "ganancia_validacion_BO_M")
cat("\nControl 202104: ganancia suavizada de la validacion de la busqueda (M), por semilla primigenia:\n")
cat("(mejor prueba de la busqueda, modelo entrenado hasta 202102: optimista, sirve para comparar brazos entre si)\n")
print(tabla04[, lapply(.SD, function(x) if (is.numeric(x)) round(x, 2) else x)])
fwrite(tabla04, "comparacion_202104_por_semilla.csv")

#### ---- R1: cada variante sola contra el baseline ----
comparar <- function(x, y) {  # x retador, y referencia, pareados
  ok <- !is.na(x) & !is.na(y)
  d <- x[ok] - y[ok]
  p <- if (sum(ok) >= 2 && any(d != 0)) suppressWarnings(wilcox.test(x[ok], y[ok], paired = TRUE, alternative = "greater", exact = TRUE)$p.value) else NA_real_
  data.table(n = sum(ok), gana = sum(d > 0), media_M = mean(x[ok]), mediana_dif_M = median(d), media_dif_M = mean(d),
             p_unilateral = p)
}
cat("\n==== R1: cada variante sola contra el baseline en 202106 (pareado por semilla) ====\n")
cat("Pasa si gana en", N_SEMILLAS, "de", N_SEMILLAS, "semillas (p sin ajustar = 0,031). p_holm es solo informativo.\n")
if (!"baseline" %in% names(tabla)) stop("Falta el baseline")
r1 <- rbindlist(lapply(setdiff(intersect(BRAZOS, names(tabla)), "baseline"), function(b)
  cbind(data.table(brazo = b), comparar(tabla[[b]], tabla[["baseline"]]))))
if (nrow(r1)) {
  r1[, p_holm_informativo := p.adjust(p_unilateral, method = "holm")]
  r1[, pasa_R1 := brazo %in% VARIANTES_R1 & n >= N_SEMILLAS & gana == n]
  print(redondear(r1))
  fwrite(r1, "R1_brazos_vs_baseline.csv")
}

#### ---- control 202104: cada brazo contra el baseline en la validacion de la busqueda ----
control04 <- rbindlist(lapply(setdiff(intersect(BRAZOS, names(tabla04)), "baseline"), function(b)
  cbind(data.table(brazo = b), comparar(tabla04[[b]], tabla04[["baseline"]]))))
if (nrow(control04)) {
  cat("\n==== Control 202104: cada brazo contra el baseline en la validacion de la busqueda ====\n")
  if (any(c("epic", "epicsin12") %in% control04$brazo))
    cat("(epic y epicsin12 se muestran, pero no se usan: su busqueda no es comparable)\n")
  print(redondear(control04))
  fwrite(control04, "control_202104_vs_baseline.csv")
}

#### ---- R2: combinado contra la mejor de sin3 y fe ----
solas <- intersect(SOLAS_R2, names(tabla))
mejor_sola <- if (length(solas)) solas[which.max(sapply(solas, function(b) median(tabla[[b]] - tabla[["baseline"]], na.rm = TRUE)))] else NA
candidatas <- if (nrow(r1)) r1[pasa_R1 == TRUE, list(brazo, media_M, via = "R1")] else data.table(brazo = character(), media_M = numeric(), via = character())
cat("\nPasan R1:", if (nrow(candidatas)) paste(candidatas$brazo, collapse = ", ") else "ninguna", "| mejor de sin3 y fe por mediana:", mejor_sola, "\n")
if ("combinado" %in% names(tabla) && !is.na(mejor_sola)) {
  r2 <- comparar(tabla[["combinado"]], tabla[[mejor_sola]])
  cat("\n==== R2: combinado contra", mejor_sola, "====\n"); print(r2)
  fwrite(cbind(data.table(contra = mejor_sola), r2), "R2_combinado.csv")
  if (r2$n >= N_SEMILLAS && r2$gana >= 4) {
    candidatas <- rbind(candidatas, data.table(brazo = "combinado", media_M = r2$media_M, via = "R2"))
    cat("-> el combinado entra como candidato\n")
  } else cat("-> el combinado no entra\n")
}

#### ---- eleccion: control 202104 y mayor ganancia media ----
elegido <- "baseline"
if (nrow(candidatas)) {
  c04 <- if (nrow(control04)) control04[, list(brazo, n_202104 = n, gana_202104 = gana, media_dif_202104_M = media_dif_M)] else
    data.table(brazo = character(), n_202104 = integer(), gana_202104 = integer(), media_dif_202104_M = numeric())
  candidatas <- merge(candidatas, c04, by = "brazo", all.x = TRUE)
  candidatas[, alarma_202104 := !is.na(gana_202104) & gana_202104 < n_202104 / 2]
  setorder(candidatas, alarma_202104, -media_M)
  cat("\n==== Eleccion: sin alarma de 202104 primero, despues mayor ganancia media en 202106 ====\n")
  print(redondear(candidatas))
  fwrite(candidatas, "candidatas.csv")
  if (any(is.na(candidatas$gana_202104))) cat("AVISO: hay candidatas sin dato de 202104; se tratan como sin alarma\n")
  if (all(candidatas$alarma_202104))
    cat("ATENCION: todas las candidatas le pierden al baseline en 202104 en la mayoria de las semillas.",
        "Se elige igual la de mayor ganancia media en 202106, pero el resultado puede ser propio de junio.\n")
  elegido <- candidatas[1, brazo]
}
cat("Elegido antes de las reglas epic y epicsin12:", elegido, "\n")

#### ---- reglas epic y epicsin12 (en ese orden): reemplazan a lo elegido si ganan en 4 o mas de 5 semillas y tienen
#### mayor ganancia media ----
for (brazo_e in c("epic", "epicsin12")[c("epic", "epicsin12") %in% names(tabla)]) {
  re <- comparar(tabla[[brazo_e]], tabla[[elegido]])
  cat("\n==== Regla", brazo_e, ":", brazo_e, "contra lo elegido (", elegido, ") en 202106 · entra si gana 4 o mas de",
      N_SEMILLAS, "y su media es mayor ====\n")
  print(redondear(re))
  fwrite(cbind(data.table(brazo = brazo_e, contra = elegido), re), paste0("regla_", brazo_e, ".csv"))
  if (re$n >= N_SEMILLAS && re$gana >= 4 && re$media_dif_M > 0) {
    elegido <- brazo_e
    cat("->", brazo_e, "reemplaza a lo elegido\n")
  } else if (re$n < N_SEMILLAS) {
    cat("-> faltan semillas de", brazo_e, "o de lo elegido (", re$n, "de", N_SEMILLAS, "): todavia no puede entrar\n")
  } else cat("->", brazo_e, "no entra\n")
}
cat("Elegido antes de R3:", elegido, "\n")

#### ---- R3: ensambles de brazos (promedio de probabilidades, sin reentrenar) ----
leer_prob <- function(d) fread(file.path(d, "prob_202106_ensamble.csv.gz"))[, list(numero_de_cliente, clase_ternaria, prob)]
brazos_disp <- intersect(BRAZOS, names(tabla))
combos <- if (length(brazos_disp) >= 2)
  unlist(lapply(2:length(brazos_disp), function(k) combn(brazos_disp, k, simplify = FALSE)), recursive = FALSE) else list()
semillas <- tabla$semilla_primigenia
ens <- rbindlist(lapply(semillas, function(s) {
  probs <- lapply(brazos_disp, function(b) {
    d <- corridas[brazo == b & semilla == s, dir]
    if (length(d)) leer_prob(d[1]) else NULL
  })
  names(probs) <- brazos_disp
  rbindlist(lapply(combos, function(cb) {
    if (any(sapply(probs[cb], is.null))) return(NULL)
    base <- probs[[cb[1]]]
    for (b in cb[-1]) stopifnot(identical(base$numero_de_cliente, probs[[b]]$numero_de_cliente))
    p <- Reduce(`+`, lapply(probs[cb], function(x) x$prob)) / length(cb)
    gan <- ifelse(base$clase_ternaria == "BAJA+2", GAN_ACIERTO, GAN_ERROR)
    g <- ganancia_suave_max(gan[order(-p)])
    data.table(semilla_primigenia = s, ensamble = paste(cb, collapse = "+"), ganancia_M = g[["ganancia"]] / 1e6, envios = g[["envios"]])
  }))
}))
if (nrow(ens)) {
  fwrite(ens, "ensambles_por_semilla.csv")
  ref <- tabla[[elegido]]
  r3 <- rbindlist(lapply(unique(ens$ensamble), function(e) {
    x <- ens[ensamble == e][match(tabla$semilla_primigenia, semilla_primigenia), ganancia_M]
    cbind(data.table(ensamble = e, contra = elegido, ganancia_mediana_M = median(x, na.rm = TRUE)), comparar(x, ref))
  }))
  setorder(r3, -mediana_dif_M)
  cat("\n==== R3: ensambles de brazos contra lo elegido (", elegido, ") · entra si gana", N_SEMILLAS, "de", N_SEMILLAS, "====\n")
  print(redondear(r3))
  fwrite(r3, "R3_ensambles_vs_elegido.csv")
  gana_ens <- r3[n >= N_SEMILLAS & gana == n]
  if (nrow(gana_ens)) { elegido <- gana_ens[1, ensamble]; cat("-> entra el ensamble", elegido, "\n") } else cat("-> ningun ensamble cumple R3\n")
}

cat("\n######## DECISION SEGUN LAS REGLAS:", elegido, "########\n")
writeLines(elegido, "decision.txt")
