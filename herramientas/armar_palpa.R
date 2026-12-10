# =============================================================================
# armar_palpa.R - arma la entrega final directamente desde las 10 corridas de produccion, sin rehacer la eleccion.
#
# Entrega: ensamble Epic sin lag 12 + Epic, mismo peso por modelo. Cada modelo es el promedio de sus 5 producciones
# (PRN_<semilla> y PRE_<semilla>, una por semilla primigenia). Se envian los N clientes con mayor probabilidad.
# Hace exactamente lo mismo que la ultima parte de rare/elegir_ensamble.R con el ensamble ya elegido y --corte 10250.
#
# Uso: Rscript herramientas/armar_palpa.R <carpeta_resultados> [<carpeta_resultados> ...] [--corte 10250]
#      (las carpetas que junta rare/juntar_resultados.sh en las dos cuentas; se buscan PRN_* y PRE_* adentro)
# =============================================================================
suppressMessages(library(data.table))
args <- commandArgs(TRUE)
N <- 10250L
if ("--corte" %in% args) { i <- which(args == "--corte"); N <- as.integer(args[i + 1]); args <- args[-c(i, i + 1)] }
if (length(args) == 0) stop("uso: Rscript armar_palpa.R <carpeta_resultados> [...] [--corte N]")
SEMILLAS <- c("571369", "849571", "355049", "655531", "700103")
MODELOS <- c(epicsin12 = "PRN", epic = "PRE")

dirs <- unlist(lapply(args, list.dirs, recursive = TRUE))
prom_mod <- lapply(names(MODELOS), function(m) {
  d <- dirs[grepl(paste0("/", MODELOS[[m]], "_[0-9]+$"), dirs) & file.exists(file.path(dirs, "prob_202108_ensamble.csv.gz"))]
  d <- d[!duplicated(basename(d))]
  falta <- setdiff(SEMILLAS, sub(".*_", "", basename(d)))
  if (length(falta)) stop("Faltan producciones de ", m, ": ", paste(falta, collapse = " "))
  l <- lapply(d, function(x) fread(file.path(x, "prob_202108_ensamble.csv.gz"))[, .(numero_de_cliente, prob)])
  x <- rbindlist(l)[, .(prob = mean(prob), n = .N), by = numero_de_cliente]
  stopifnot(all(x$n == length(l)))
  cat(sprintf("%s: %d producciones, %d clientes\n", m, length(l), nrow(x)))
  setnames(x[, .(numero_de_cliente, prob)], "prob", paste0("p_", m))
})
fin <- merge(prom_mod[[1]], prom_mod[[2]], by = "numero_de_cliente")
stopifnot(nrow(fin) == nrow(prom_mod[[1]]))
fin[, prob := rowMeans(as.matrix(.SD)), .SDcols = paste0("p_", names(MODELOS))]
setorder(fin, -prob)
envio <- fin[1:N, numero_de_cliente]
stopifnot(!anyDuplicated(envio), !anyNA(envio))
fwrite(data.table(numero_de_cliente = envio), "palpa.csv", col.names = FALSE)
cat("Escrito palpa.csv con", length(envio), "clientes de 202108\n")
