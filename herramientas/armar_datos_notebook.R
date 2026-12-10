# =============================================================================
# armar_datos_notebook.R - arma las tablas chicas de datos/ que lee competencia2_palpa.ipynb.
# Todo sale de las carpetas de resultados de las corridas (las que junta rare/juntar_resultados.sh en cada cuenta:
# resumen.csv, prob_<mes>_ensamble.csv.gz, feature_importance_promedio.csv, tiempos_ejecucion.csv) y de la salida
# de rare/elegir_ensamble.R (candidatos_202106.csv, control_202104_epic_sin3b2.csv, regla_trad.csv, corte_dos_meses.csv).
#
# Uso: Rscript herramientas/armar_datos_notebook.R <carpeta_datos> <carpeta_eleccion> <carpeta_resultados> [...]
#   <carpeta_datos>       donde se escriben los CSV (datos/)
#   <carpeta_eleccion>    donde corrio elegir_ensamble.R
#   <carpeta_resultados>  una o mas carpetas con los resultados de competencia2 y competencia2_m04 de las dos cuentas
# =============================================================================
suppressMessages(library(data.table))
args <- commandArgs(TRUE)
if (length(args) < 3) stop("uso: Rscript armar_datos_notebook.R <carpeta_datos> <carpeta_eleccion> <carpeta_resultados> [...]")
OUT <- args[1]; D <- args[2]; dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
todas <- unlist(lapply(args[-(1:2)], list.dirs, recursive = TRUE))
BRAZO <- c(RB = "baseline", RS = "sin3", RF = "fe", RL = "lag12", RT = "sin3b2", RE = "epic", RN = "epicsin12", RD = "trad")
WF <- c(baseline = "rare", sin3 = "rare", fe = "rare", lag12 = "rare", sin3b2 = "rare", epic = "epic", epicsin12 = "epic", trad = "tradicional")

# 1) ganancia por semilla en 202106 (experimento) y validacion de la busqueda en 202104
exp_dirs <- todas[grepl("/R[BSFLTEND]_[0-9]+$", todas) & !grepl("competencia2_m04", todas) & file.exists(file.path(todas, "resumen.csv"))]
exp_dirs <- exp_dirs[!duplicated(basename(exp_dirs))]
g <- rbindlist(lapply(exp_dirs, function(d) {
  r <- fread(file.path(d, "resumen.csv"))
  data.table(brazo = BRAZO[[substr(basename(d), 1, 2)]], semilla = as.integer(sub(".*_", "", basename(d))),
             ganancia_202106_M = r$ganancia_maxima / 1e6, envios_max = r$envios_en_el_maximo,
             validacion_busqueda_M = if ("ganancia_validacion_BO_M" %in% names(r)) suppressWarnings(as.numeric(r$ganancia_validacion_BO_M)) else NA_real_,
             columnas = r$columnas)
}))
g[, workflow := WF[brazo]]
setorder(g, brazo, semilla)
print(g[, .N, brazo])
fwrite(g, file.path(OUT, "ganancias_por_semilla_202106.csv"))

# 2) prueba m04 (202104)
m4 <- todas[grepl("competencia2_m04/R[ET]_[0-9]+$", todas) & file.exists(file.path(todas, "resumen.csv"))]
m4 <- m4[!duplicated(basename(m4))]
gm <- rbindlist(lapply(m4, function(d) { r <- fread(file.path(d, "resumen.csv"))
  data.table(brazo = BRAZO[[substr(basename(d), 1, 2)]], semilla = as.integer(sub(".*_", "", basename(d))),
             ganancia_202104_M = r$ganancia_maxima / 1e6, envios_max = r$envios_en_el_maximo) }))
setorder(gm, brazo, semilla); print(gm[, .N, brazo])
fwrite(gm, file.path(OUT, "prueba_202104_por_semilla.csv"))

# 3) resultados de la eleccion final (salen de elegir_ensamble.R)
for (f in c("candidatos_202106.csv", "control_202104_epic_sin3b2.csv", "regla_trad.csv", "corte_dos_meses.csv"))
  file.copy(file.path(D, f), file.path(OUT, f), overwrite = TRUE)

# 4) curvas de ganancia suavizada (promedio de las 5 semillas), cada 25 envios
curva <- function(prob, clase) { gan <- ifelse(clase == "BAJA+2", 1072500, -27500)[order(-prob)]
  list(cruda = cumsum(gan) / 1e6, suave = frollmean(cumsum(gan), 1001, align = "center", na.rm = TRUE) / 1e6) }
leer <- function(pref, mes, solo_m04 = FALSE) {
  ds <- todas[grepl(paste0("/", pref, "_[0-9]+$"), todas) & file.exists(file.path(todas, paste0("prob_", mes, "_ensamble.csv.gz")))]
  ds <- ds[!duplicated(basename(ds))]
  rbindlist(lapply(ds, function(d) fread(file.path(d, paste0("prob_", mes, "_ensamble.csv.gz")))[, sem := sub(".*_", "", basename(d))]))
}
prom <- function(x) x[, .(prob = mean(prob), clase = first(clase_ternaria)), by = numero_de_cliente]
e6 <- leer("RE", 202106); n6 <- leer("RN", 202106); b6 <- leer("RB", 202106); e4 <- leer("RE", 202104)
stopifnot(uniqueN(e6$sem) == 5, uniqueN(n6$sem) == 5, uniqueN(b6$sem) == 5, uniqueN(e4$sem) == 5)
ens <- merge(e6[, .(numero_de_cliente, sem, clase_ternaria, pe = prob)], n6[, .(numero_de_cliente, sem, pn = prob)], by = c("numero_de_cliente", "sem"))
ens <- ens[, .(prob = mean((pe + pn) / 2), clase = first(clase_ternaria)), by = numero_de_cliente]
series <- list(ensamble_final_202106 = ens, epic_202106 = prom(e6), baseline_202106 = prom(b6), epic_202104 = prom(e4))
ks <- seq(2000L, 16000L, by = 25L)
cur <- rbindlist(lapply(names(series), function(nm) { x <- series[[nm]]; c <- curva(x$prob, x$clase)
  data.table(serie = nm, envios = ks, ganancia_suavizada_M = c$suave[ks], ganancia_cruda_M = c$cruda[ks]) }))
fwrite(cur, file.path(OUT, "curvas_ganancia.csv"))
cat("BAJA+2: 202106 =", sum(series$epic_202106$clase == "BAJA+2"), "| 202104 =", sum(series$epic_202104$clase == "BAJA+2"), "\n")

# 5) importancia de variables de epic (promedio de las 5 semillas)
fi <- rbindlist(lapply(todas[grepl("/RE_[0-9]+$", todas) & !grepl("m04", todas) & file.exists(file.path(todas, "feature_importance_promedio.csv"))],
  function(d) fread(file.path(d, "feature_importance_promedio.csv"))[, sem := basename(d)]), fill = TRUE)
print(names(fi))
gcol <- intersect(c("Gain_prom", "Gain", "gain"), names(fi))[1]
fi2 <- fi[, .(gain = mean(get(gcol))), by = Feature][order(-gain)][1:25]
fwrite(fi2, file.path(OUT, "importancia_epic_top25.csv"))

# 6) tiempos por corrida (los que hay)
ti <- rbindlist(lapply(todas[file.exists(file.path(todas, "tiempos_ejecucion.csv"))], function(d) {
  t <- fread(file.path(d, "tiempos_ejecucion.csv")); data.table(corrida = basename(d), total_min = t[etapa == "TOTAL", minutos]) }))
ti <- ti[!duplicated(corrida)][grepl("^R", corrida)]
ti[, brazo := BRAZO[substr(corrida, 1, 2)]]
fwrite(ti, file.path(OUT, "tiempos_por_corrida.csv"))
print(ti[, .(n = .N, min_h = round(min(total_min) / 60, 1), max_h = round(max(total_min) / 60, 1)), by = brazo])

# 7) sumar un modelo mas al ensamble final (epicsin12 + epic), por semilla, en 202106
gan_max <- function(prob, clase) { g <- ifelse(clase == "BAJA+2", 1072500, -27500)[order(-prob)]
  max(frollmean(cumsum(g), 1001, align = "center", na.rm = TRUE), na.rm = TRUE) / 1e6 }
p6 <- list(epicsin12 = n6, epic = e6, sin3b2 = leer("RT", 202106), trad = leer("RD", 202106), sin3 = leer("RS", 202106),
           baseline = b6, fe = leer("RF", 202106), lag12 = leer("RL", 202106))
ag <- rbindlist(lapply(c("(ninguno)", setdiff(names(p6), c("epicsin12", "epic"))), function(extra) {
  mods <- c("epicsin12", "epic", if (extra != "(ninguno)") extra)
  rbindlist(lapply(sort(unique(e6$sem)), function(s) {
    x <- Reduce(function(a, b) merge(a, b, by = "numero_de_cliente"),
                lapply(mods, function(m) setnames(p6[[m]][sem == s, .(numero_de_cliente, clase_ternaria, prob)], c("prob", "clase_ternaria"), paste0(c("p_", "c_"), m))))
    data.table(agregado = extra, semilla = as.integer(s), ganancia_M = gan_max(rowMeans(x[, paste0("p_", mods), with = FALSE]), x[[paste0("c_", mods[1])]]))
  }))
}))
fwrite(ag, file.path(OUT, "agregar_al_ensamble_final.csv"))
print(ag[, .(media = round(mean(ganancia_M), 2)), by = agregado])
