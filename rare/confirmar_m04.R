# =============================================================================
# confirmar_m04.R - prueba de confirmacion del ensamble epic + sin3b2 en un segundo mes (fijada el 7/12,
# ANTES de correr las corridas de 202104).
#
# Antecedente (202106, comparar_rare.R, R3): el ensamble epic + sin3b2 (promedio de probabilidades) le gano a
# epic solo en 4 de 5 semillas (la que perdio, por 0,03 M), +3,50 M de media. No entro por R3, que pide 5 de 5,
# y se eligio entre 57 ensambles, asi que puede ser suerte de junio.
#
# REGLA: con las corridas de config_m04_epic.yaml y config_m04_sin3b2.yaml (buscan hasta 202012, validan en
# 202102, entrenan el final hasta 202102 y miden en 202104), el ensamble ENTRA si en 202104 le gana a epic solo
# en al menos 4 de 5 semillas Y su ganancia media es mayor. Se prueba solo este ensamble, no otros.
# Si entra, la entrega es el promedio de las producciones de epic (PRE) y de sin3b2 (PRT), mismo peso por brazo.
#
# Uso:  Rscript confirmar_m04.R <carpeta_resultados_cuenta1_m04> [<carpeta_resultados_cuenta2_m04> ...] [--mes 202104]
# Busca subcarpetas RE_<semilla> y RT_<semilla> con prob_<mes>_ensamble.csv.gz. Escribe confirmacion_<mes>.csv.
# =============================================================================
suppressMessages(library(data.table))

args <- commandArgs(TRUE)
MES <- "202104"
if ("--mes" %in% args) {
  i <- which(args == "--mes")
  MES <- args[i + 1]
  args <- args[-c(i, i + 1)]
}
if (length(args) == 0) stop("uso: Rscript confirmar_m04.R <carpeta> [<carpeta> ...] [--mes 202104]")
N_SEMILLAS <- 5L
GAN_ACIERTO <- 1072500
GAN_ERROR <- -27500

# misma metrica que WF_RARE.R y comparar_rare.R: maximo de la ganancia acumulada suavizada (media movil de 1001)
ganancia_suave_max <- function(prob, clase) {
  gan <- ifelse(clase == "BAJA+2", GAN_ACIERTO, GAN_ERROR)[order(-prob)]
  suave <- frollmean(cumsum(gan), n = 1001, align = "center", na.rm = TRUE)
  list(ganancia_M = max(suave, na.rm = TRUE) / 1e6, envios = which.max(suave))
}

carpetas <- unlist(lapply(args, function(r) list.dirs(r, recursive = TRUE)))
carpetas <- carpetas[grepl("/R[ET]_[0-9]+$", carpetas) &
                     file.exists(file.path(carpetas, paste0("prob_", MES, "_ensamble.csv.gz")))]
if (length(carpetas) == 0) stop("No encontre carpetas RE_ ni RT_ con prob_", MES, "_ensamble.csv.gz en: ", paste(args, collapse = " "))
info <- data.table(dir = carpetas, pref = sub("_.*$", "", basename(carpetas)),
                   semilla = as.integer(sub("^.*_", "", basename(carpetas))))
if (anyDuplicated(info[, .(pref, semilla)])) stop("Hay corridas repetidas (misma carpeta en dos lugares): revisar")
cat("Corridas encontradas en", MES, ":\n"); print(info[, .(corridas = paste(sort(semilla), collapse = " ")), by = pref])

leer <- function(d) fread(file.path(d, paste0("prob_", MES, "_ensamble.csv.gz")))[, .(numero_de_cliente, clase_ternaria, prob)]
semillas <- intersect(info[pref == "RE", semilla], info[pref == "RT", semilla])
res <- rbindlist(lapply(sort(semillas), function(s) {
  e <- leer(info[pref == "RE" & semilla == s, dir])
  t <- leer(info[pref == "RT" & semilla == s, dir])
  m <- merge(e, t, by = "numero_de_cliente", suffixes = c("_epic", "_sin3b2"))
  stopifnot(nrow(m) == nrow(e), nrow(m) == nrow(t), all(m$clase_ternaria_epic == m$clase_ternaria_sin3b2))
  ge <- ganancia_suave_max(m$prob_epic, m$clase_ternaria_epic)
  gt <- ganancia_suave_max(m$prob_sin3b2, m$clase_ternaria_epic)
  gn <- ganancia_suave_max((m$prob_epic + m$prob_sin3b2) / 2, m$clase_ternaria_epic)
  data.table(semilla_primigenia = s, epic_M = ge$ganancia_M, sin3b2_M = gt$ganancia_M, ensamble_M = gn$ganancia_M,
             dif_M = gn$ganancia_M - ge$ganancia_M, envios_epic = ge$envios, envios_ensamble = gn$envios)
}))

cat("\n==== Confirmacion en", MES, ": ensamble epic + sin3b2 contra epic solo (ganancia maxima suavizada, M) ====\n")
print(res[, lapply(.SD, function(x) if (is.numeric(x) && !is.integer(x)) round(x, 2) else x)])
n <- nrow(res)
gana <- sum(res$dif_M > 0)
media <- mean(res$dif_M)
p_uni <- if (n >= 1) suppressWarnings(wilcox.test(res$dif_M, alternative = "greater", exact = TRUE)$p.value) else NA
cat(sprintf("\nSemillas: %d de %d | gana: %d | dif media: %+.2f M | dif mediana: %+.2f M | p unilateral (informativo): %.4f\n",
            n, N_SEMILLAS, gana, media, median(res$dif_M), p_uni))
veredicto <- if (n < N_SEMILLAS) {
  sprintf("FALTAN SEMILLAS (%d de %d): todavia no se puede decidir", n, N_SEMILLAS)
} else if (gana >= 4 && media > 0) {
  "ENTRA: el ensamble epic + sin3b2 confirma en el segundo mes. Entrega = promedio de PRE y PRT"
} else {
  "NO ENTRA: queda epic solo"
}
cat("\n######## ", veredicto, " ########\n", sep = "")
fwrite(res, paste0("confirmacion_", MES, ".csv"))
writeLines(veredicto, paste0("confirmacion_", MES, "_veredicto.txt"))
