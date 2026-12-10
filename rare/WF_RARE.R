# WF_RARE.R -- Segunda Competencia DMEyF 2026. Workflow "rare" del profesor (wf-rare/wf-rare.ipynb del repo
# germandasr/DMEyF_Exp_Colaborativos), pasado a script sobre BF_NUEVO.R, con cinco brazos de experimento.
#
# Lo que hace rare (sin cambios de metodo):
#   - Busqueda bayesiana con SEMILLERIO: cada prueba entrena ksemillerio modelos y promedia sus predicciones.
#   - Control de la MALDICION DEL GANADOR: si una prueba supera a la mejor, se repite kmaldicion veces con
#     otros grupos de semillas y queda el PEOR resultado.
#   - La busqueda elige por GANANCIA SUAVIZADA (media movil de 1001 envios) en un mes POSTERIOR (validate),
#     no por AUC en una particion al azar.
#   - Busca learning_rate y min_sum_hessian_in_leaf; arboles chicos fijos (num_iterations, num_leaves del config).
#   - Undersampling propio para la busqueda y para el final, con ajuste del hessiano (hp_conversion).
#   - Modelo final: semillerio de semillas_finales semillas.
#
# Cambios respecto de wf-rare.ipynb:
#   1) [CORRECCION] train_final se usa de verdad. En la notebook publicada el modelo final se entrena con los
#      meses de la busqueda (PARAM$train) y train_final se lee pero nunca se usa, asi que quedaban afuera los
#      dos meses mas recientes. Aca el final entrena con PARAM$train_final.
#   2) Brazos (campo "brazo" del config):
#        baseline  : rare tal cual
#        sin3      : se borran internet, tmobile_app y cmobile_app_trx (en todos los meses, antes de los lags)
#        fe        : FE intrames del Grupo A (78 variables, fe_intrames.R), despues del data quality y antes
#                    de los lags, como en su trabajo
#        combinado : fe + sin3 (las FE se calculan con el codigo publicado y despues se borran las 3 variables)
#        lag12     : baseline + <campo>_lag12 y <campo>_delta12 para las mismas variables que reciben lag 1 y 2
#                    (FE historico A, Bustos y Pasquini). Mismo shift por posicion que lag 1 y 2. [agregado 4/12]
#        sin3b2    : sin3, pero el modelo aprende SOLO BAJA+2 como positivo (BAJA+1 pasa a 0). Para ensamblar con
#                    sin3, que aprende BAJA+1 + BAJA+2 (idea del pipeline C02 de BrunoMicali). [agregado 6/12]
#        epic      : workflow Epic del profesor (wf-epic, publicado el 6/12) + sin3. Columnas: sin3 + lag/delta 1, 2 y
#                    12. El resto sale del config: busqueda sin particion 70/30 (training_pct 100),
#                    feature_fraction_bynode 0.2, hessiano buscado en escala log2 entre 0.01 y 100
#                    (min_sum_hessian_in_leaf_log, LightGBM recibe 2^x), 8 + 10 pruebas y 128 semillas finales.
#                    [agregado 6/12]
#        epicsin12 : epic SIN lag/delta 12 (solo 1 y 2). Un solo cambio contra epic, para probar lo que el profesor
#                    puso en "Lo que realmente funciona" (7/12): "lag,delta_lag 1 y 2 SIN 12". Mismo config que epic.
#                    [agregado 8/12]
#        trad      : LightGBM "tradicional" (el de BF_NUEVO de los Experimentos Colaborativos: learning_rate 0.005,
#                    miles de arboles y de hojas) con las columnas de sin3 (lags 1 y 2, sin las 3 variables). SIN
#                    busqueda: usa los hiperparametros que la busqueda de BF_NUEVO eligio para cada semilla (el profesor,
#                    9/12: "para que forme parte del ensemble final, SI puede usarse los hiperparam del 202106").
#                    Config: bayesian$sin_busqueda TRUE y lgbm$finales_por_semilla. [agregado 9/12]
#      Los brazos baseline a sin3b2 solo agregan o sacan COLUMNAS (sin3b2 ademas cambia la etiqueta): las filas, la
#      particion, el undersampling y las semillas son identicos dentro de cada semilla primigenia, asi que la
#      comparacion es pareada. En sin3b2 el undersampling sigue conservando todas las BAJA+1 y BAJA+2: mismas filas,
#      otra etiqueta. epic cambia tambien la busqueda (mas filas y mas pruebas), pero mide en el mismo 202106 con
#      las mismas semillas primigenias, asi que la comparacion con los otros brazos sigue siendo pareada por semilla.
#   3) Operativos (los mismos de BF_NUEVO.R): config por variable de entorno (RARE_CONFIG), semilla primigenia
#      por variable de entorno (SEMILLA), carpeta propia por brazo y semilla, importancia tolerante a modelos
#      grandes, reutilizacion de la busqueda (RARE_REUSE_BO=1), armado atomico del dataset con clase.
#   4) Modo "experimento" (mide la ganancia en future, que tiene clase) o "produccion" (future sin clase:
#      guarda las listas de envio para el bot).
#   5) Guarda las probabilidades del future por semilla y del ensamble, con numero_de_cliente, para poder
#      comparar y ensamblar brazos despues sin reentrenar.
#   6) [6/12] El entrenamiento final deja un punto de control cada 32 semillas (final_checkpoint.rds): si la VM
#      Spot se corta, al relanzar con RARE_REUSE_BO=1 sigue desde ahi (mismo resultado, cada semilla es independiente).
#      En la busqueda, cada repeticion de la maldicion del ganador deja una linea en la bitacora.
options(repos = c(CRAN = 'https://cloud.r-project.org'))
.libPaths(c(Sys.getenv('R_LIBS_USER'), .libPaths()))

#### ---- paquetes ----
paquetes <- c("data.table", "R.utils", "rlist", "rlang", "ulimit", "primes", "bbotk", "mlr3", "mlr3mbo",
              "mlr3learners", "DiceKriging", "lightgbm", "yaml", "paradox")
faltan <- paquetes[!sapply(paquetes, requireNamespace, quietly = TRUE)]
if (length(faltan) > 0) install.packages(faltan)

gc(full = TRUE, verbose = FALSE)

library(data.table)
library(R.utils)
library(rlist)
library(rlang)
library(ulimit)
library(primes)
library(bbotk)
library(mlr3)
library(mlr3mbo)
library(mlr3learners)
library(DiceKriging)
library(lightgbm)

RNGkind("L'Ecuyer-CMRG")
options(scipen = 999)

DIR_SCRIPT <- normalizePath(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])),
                            mustWork = FALSE)

#### ---- interrupciones ----
if (!exists("envg")) envg <- env()
envg$interrupcion <- FALSE
options(
  interrupt = function() {
    cat("interrupcion")
    envg$interrupcion <- TRUE
    cat("\n", file = "z-Rinterrupt.txt", append = TRUE)
  },
  error = function() {
    traceback(20)
    options(error = NULL)
    cat("\n", file = "z-Roptionerror.txt", append = TRUE)
    if (envg$interrupcion == FALSE) {
      cat(format(Sys.time(), "%Y%m%d %H%M%S"), "\n", file = "z-Rabort.txt", append = TRUE)
      if (file.exists("z-Rcanresume.txt")) file.remove("z-Rcanresume.txt")
    }
    quit(save = "no", status = 1)
  }
)

notificar <- function(mensaje) {
  if (is.null(PARAM$notify) || !nzchar(PARAM$notify)) return(invisible(NULL))
  try(system(paste0("curl -s -d ", '"', mensaje, '"', " ", PARAM$notify), intern = TRUE), silent = TRUE)
}

#### ---- limite de memoria ----
action_abortar <- function(mensaje) {
  cat(format(Sys.time(), "%Y%m%d %H%M%S"), "\n", file = "z-Rabort.txt", append = TRUE)
  stop(paste0("Abortando, ", mensaje))
}
action_limitar_memoria <- function(GB_min = 4) {
  MemTotal <- as.numeric(system("awk '/MemTotal/ {print $2}' /proc/meminfo", intern = TRUE))
  MemTotal <- as.integer(MemTotal / 1024 - GB_min * 1024)
  if (MemTotal < 0) action_abortar(" No hay suficiente RAM para trabajar (min 4GB ) ")
  ulimit::memory_limit(MemTotal)
}
action_limitar_memoria(4)

t_inicio_total <- Sys.time()
tiempos <- list()
marcar_tiempo <- function(etapa, t_desde) {
  dt <- as.numeric(difftime(Sys.time(), t_desde, units = "mins"))
  tiempos[[etapa]] <<- dt
  cat(sprintf("[tiempo] %s: %.1f min\n", etapa, dt))
  invisible(Sys.time())
}

bitacora <- function(st, arch = "bitacora.txt", verbose = TRUE) {
  t0 <- Sys.time()
  MemLibre <- as.numeric(system("awk '/MemAvailable/ {print $2}' /proc/meminfo", intern = TRUE)) / (1024 * 1024)
  if (!file.exists(arch)) cat("fecha\tmemLibre\tmensaje\n", file = arch)
  linea <- paste0(format(t0, "%Y%m%d.%H%M%S"), "\t", round(MemLibre, 1), "\t", st, "\n")
  cat(linea, file = arch, append = TRUE)
  if (verbose) cat(linea)
}

#### ---- config ----
arch_config <- normalizePath(Sys.getenv("RARE_CONFIG", "config_rare.yaml"), mustWork = TRUE)
config <- yaml::read_yaml(arch_config, eval.expr = TRUE)

PARAM <- list()
PARAM$data_dir <- normalizePath(path.expand(config$directorios$datasets), mustWork = TRUE)
dir.create(path.expand(config$directorios$exp), showWarnings = FALSE, recursive = TRUE)
PARAM$exp_dir <- normalizePath(path.expand(config$directorios$exp), mustWork = TRUE)

PARAM$brazo <- config$brazo
stopifnot(PARAM$brazo %in% c("baseline", "sin3", "fe", "combinado", "lag12", "sin3b2", "epic", "epicsin12", "trad"))
PARAM$modo <- config$modo
stopifnot(PARAM$modo %in% c("experimento", "produccion"))

sem_env <- Sys.getenv("SEMILLA")
PARAM$semilla_primigenia <- if (nzchar(sem_env)) as.integer(sem_env) else as.integer(config$training$semilla_primigenia[1])
stopifnot(!is.na(PARAM$semilla_primigenia))

PARAM$training_pct <- config$training$training_pct
PARAM$train <- config$training$train
PARAM$validate <- config$training$validate
PARAM$train_final <- config$training$train_final
PARAM$future <- config$training$future
PARAM$cortes <- config$training$cortes
PARAM$trainingstrategy$undersampling <- config$training$undersampling
PARAM$trainingstrategy$undersampling_final <- config$training$undersampling_final
PARAM$trainingstrategy$hp_conversion <- isTRUE(config$training$hp_conversion)

PARAM$hyperparametertuning$kmaldicion <- config$bayesian$kmaldicion
PARAM$hyperparametertuning$ksemillerio <- config$bayesian$ksemillerio
PARAM$hyperparametertuning$repe <- config$bayesian$repe
PARAM$hyperparametertuning$iteraciones <- config$bayesian$iteraciones
PARAM$hyperparametertuning$init <- config$bayesian$init
PARAM$semillas_finales_n <- config$training$semillas_finales
PARAM$notify <- config$notify

# controles de meses: la busqueda no puede ver el mes con el que se valida, ni el final el future
stopifnot(max(PARAM$train) < min(PARAM$validate), max(PARAM$train_final) < min(PARAM$future),
          all(PARAM$train %in% PARAM$train_final))
# training_pct: porcentaje de los meses de train que usa la busqueda (rare 70; Epic 100 = sin particion)
stopifnot(PARAM$training_pct >= 1, PARAM$training_pct <= 100)

PREFIJO <- c(baseline = "RB", sin3 = "RS", fe = "RF", combinado = "RC", lag12 = "RL", sin3b2 = "RT",
             epic = "RE", epicsin12 = "RN", trad = "RD")[[PARAM$brazo]]
if (PARAM$modo == "produccion") PREFIJO <- paste0("P", PREFIJO)
PARAM$experimento <- paste0(PREFIJO, "_", PARAM$semilla_primigenia)

PARAM$lgbm$param_fijos <- config$lgbm$fijos
hilos_env <- Sys.getenv("RARE_THREADS")
if (nzchar(hilos_env)) PARAM$lgbm$param_fijos$num_threads <- as.integer(hilos_env)
# [9/12] sin_busqueda: no hay busqueda bayesiana; los hiperparametros del final salen de lgbm$finales_por_semilla
SIN_BUSQUEDA <- isTRUE(config$bayesian$sin_busqueda)
if (SIN_BUSQUEDA) {
  HP_FIJADOS <- config$lgbm$finales_por_semilla[[as.character(PARAM$semilla_primigenia)]]
  if (is.null(HP_FIJADOS)) stop("sin_busqueda: el config no tiene hiperparametros para la semilla ", PARAM$semilla_primigenia)
}
PARAM$hypeparametertuning$hs <- if (SIN_BUSQUEDA) NULL else do.call(paradox::ps, config$lgbm$hs)
NOMBRES_HS <- if (SIN_BUSQUEDA) character(0) else names(config$lgbm$hs)

# [Epic] el hessiano se puede buscar en escala log2 (min_sum_hessian_in_leaf_log, como en wf-epic). La busqueda y
# el BO_log usan el valor en log2; LightGBM recibe min_sum_hessian_in_leaf = 2^x y nunca ve el parametro _log.
HESS_LOG <- "min_sum_hessian_in_leaf_log" %in% NOMBRES_HS
if (HESS_LOG && "min_sum_hessian_in_leaf" %in% NOMBRES_HS)
  stop("El config busca min_sum_hessian_in_leaf y min_sum_hessian_in_leaf_log a la vez: deja solo uno")
param_lgbm <- function(p) {
  if (!is.null(p$min_sum_hessian_in_leaf_log)) {
    p$min_sum_hessian_in_leaf <- 2^p$min_sum_hessian_in_leaf_log
    p$min_sum_hessian_in_leaf_log <- NULL
  }
  p
}

# mlr3mbo arma el diseno inicial con 4 puntos por hiperparametro, sin mirar "init": se exige que coincidan
# para que el control de cantidad de pruebas (y la reutilizacion de la busqueda) sea correcto
if (!SIN_BUSQUEDA && PARAM$hyperparametertuning$init != 4L * length(NOMBRES_HS))
  stop("init del config (", PARAM$hyperparametertuning$init, ") tiene que ser 4 x cantidad de hiperparametros (",
       4L * length(NOMBRES_HS), ")")

VARS_ROTAS <- c("internet", "tmobile_app", "cmobile_app_trx")
GAN_ACIERTO <- 1072500
GAN_ERROR <- -27500

cat("\n==== WF_RARE | brazo:", PARAM$brazo, "| modo:", PARAM$modo, "| semilla primigenia:", PARAM$semilla_primigenia,
    "| carpeta:", PARAM$experimento, "====\n")
str(PARAM[c("train", "validate", "train_final", "future")])

#### ---- funciones ----
loguear <- function(preg, arch, verbose = TRUE) {
  t0 <- Sys.time()
  reg <- copy(preg)
  if (!file.exists(arch)) cat(paste0("fecha\t", paste(list.names(reg), collapse = "\t"), "\n"), file = arch)
  linea <- paste0(format(t0, "%Y%m%d.%H%M%S"), "\t", gsub(", ", "\t", toString(reg)), "\n")
  cat(linea, file = arch, append = TRUE)
  if (verbose) cat(linea)
}

ganancia_suave_max <- function(gan_ordenada) {
  # ganancia maxima de la curva suavizada (media movil centrada de 1001 envios) y envios donde se alcanza
  acum <- cumsum(gan_ordenada)
  suave <- frollmean(acum, n = 1001, align = "center", na.rm = TRUE)
  i <- which.max(suave)
  list(ganancia = suave[i], envios = i)
}

#### ---- dataset con clase ternaria ----
# Se busca, en este orden: competencia_02.csv(.gz) con clase ya armada, o el crudo competencia_02_crudo.csv(.gz).
# El dataset con clase se arma UNA vez y se graba de forma atomica (archivo temporal + rename), para que dos VMs
# que arranquen juntas sobre el mismo bucket no lean un archivo a medio escribir.
buscar <- function(nombres) { f <- file.path(PARAM$data_dir, nombres); f <- f[file.exists(f)]; if (length(f)) f[1] else NA }
archivo_ternaria <- buscar(c("competencia_02.csv.gz", "competencia_02.csv"))
if (is.na(archivo_ternaria)) {
  archivo_crudo <- buscar(c("competencia_02_crudo.csv.gz", "competencia_02_crudo.csv"))
  if (is.na(archivo_crudo)) stop("No encuentro competencia_02.csv(.gz) ni competencia_02_crudo.csv(.gz) en ", PARAM$data_dir)
  cat("Armo la clase ternaria desde", archivo_crudo, "\n")
  dataset <- fread(archivo_crudo)
  dsimple <- dataset[, list(pos = .I, numero_de_cliente, periodo0 = as.integer(foto_mes / 100) * 12 + foto_mes %% 100)]
  setorder(dsimple, numero_de_cliente, periodo0)
  periodo_ultimo <- dsimple[, max(periodo0)]
  periodo_anteultimo <- periodo_ultimo - 1
  dsimple[, c("periodo1", "periodo2") := shift(periodo0, n = 1:2, fill = NA, type = "lead"), numero_de_cliente]
  dsimple[periodo0 < periodo_anteultimo, clase_ternaria := "CONTINUA"]
  dsimple[periodo0 < periodo_ultimo & (is.na(periodo1) | periodo0 + 1 < periodo1), clase_ternaria := "BAJA+1"]
  dsimple[periodo0 < periodo_anteultimo & (periodo0 + 1 == periodo1) & (is.na(periodo2) | periodo0 + 2 < periodo2),
          clase_ternaria := "BAJA+2"]
  setorder(dsimple, pos)
  dataset[, clase_ternaria := dsimple$clase_ternaria]
  archivo_ternaria <- file.path(PARAM$data_dir, "competencia_02.csv.gz")
  tmp <- paste0(archivo_ternaria, ".tmp", Sys.getpid())
  fwrite(dataset, file = tmp, sep = ",")
  if (!file.exists(archivo_ternaria)) file.rename(tmp, archivo_ternaria) else file.remove(tmp)
  rm(dataset, dsimple); gc()
}
cat("Uso:", archivo_ternaria, "\n")

#### ---- carpeta de trabajo y lectura ----
dir.create(file.path(PARAM$exp_dir, PARAM$experimento), showWarnings = FALSE, recursive = TRUE)
setwd(file.path(PARAM$exp_dir, PARAM$experimento))
file.copy(arch_config, "config_usado.yaml", overwrite = TRUE)
writeLines(c(paste("brazo:", PARAM$brazo), paste("modo:", PARAM$modo),
             paste("semilla_primigenia:", PARAM$semilla_primigenia)), "corrida.txt")

dataset <- fread(archivo_ternaria, stringsAsFactors = TRUE)
dataset <- dataset[foto_mes <= max(PARAM$future)]
stopifnot("clase_ternaria" %in% colnames(dataset))
setorder(dataset, numero_de_cliente, foto_mes)
meses_presentes <- sort(unique(dataset$foto_mes))
cat("Meses:", paste(meses_presentes, collapse = ", "), "|", nrow(dataset), "filas x", ncol(dataset), "columnas\n")
faltan_meses <- setdiff(c(PARAM$train_final, PARAM$validate, PARAM$future), meses_presentes)
if (length(faltan_meses)) stop("El dataset no tiene los meses: ", paste(faltan_meses, collapse = ", "))
# la clase tiene que existir en todos los meses con los que se entrena, se valida y (en experimento) se mide
meses_con_clase <- c(PARAM$train_final, PARAM$validate, if (PARAM$modo == "experimento") PARAM$future)
sin_clase <- dataset[foto_mes %in% meses_con_clase, list(na = sum(is.na(clase_ternaria)), b2 = sum(clase_ternaria == "BAJA+2", na.rm = TRUE)), by = foto_mes][na > 0 | b2 == 0]
if (nrow(sin_clase)) { print(sin_clase); stop("Hay meses sin clase completa entre los que se usan (ver tabla)") }
bitacora("Dataset lectura")

#### ---- data quality (variable toda en cero en un mes -> NA) ----
campos_excluidos <- config$training$campos_excluidos
campos_dq <- setdiff(colnames(dataset), campos_excluidos)
campos_dq <- campos_dq[sapply(dataset[, ..campos_dq], is.numeric)]
correcciones <- list()
for (mes in sort(unique(dataset$foto_mes))) {
  filas <- which(dataset$foto_mes == mes)
  for (campo in campos_dq) {
    x <- dataset[[campo]][filas]
    if (!anyNA(x) && all(x == 0)) {
      set(dataset, i = filas, j = campo, value = NA)
      correcciones[[length(correcciones) + 1]] <- data.table(foto_mes = mes, variable = campo, filas = length(filas))
    }
  }
}
correcciones <- rbindlist(correcciones)
cat("Variables pasadas a NA por mes:", nrow(correcciones), "\n")
if (nrow(correcciones) > 0) fwrite(correcciones, "data_quality_correcciones.csv")
bitacora("Data Quality")

#### ---- [BRAZO fe / combinado] FE intrames del Grupo A ----
if (PARAM$brazo %in% c("fe", "combinado")) {
  arch_fe <- file.path(DIR_SCRIPT, "fe_intrames.R")
  if (!file.exists(arch_fe)) arch_fe <- normalizePath(Sys.getenv("RARE_FE", "fe_intrames.R"), mustWork = TRUE)
  t0 <- Sys.time()
  source(arch_fe, local = FALSE)
  calcular_fe_intrames(dataset)
  fe_nuevas <- grep("^fe_b[0-9]+_", names(dataset), value = TRUE)
  stopifnot(length(fe_nuevas) == length(FE_SELECCIONADAS), setequal(fe_nuevas, FE_SELECCIONADAS))
  cat("[FE intrames]", length(fe_nuevas), "variables en", round(as.numeric(Sys.time() - t0, units = "mins"), 1), "min\n")
  bitacora("FE intrames")
}

#### ---- [BRAZO sin3 / combinado / sin3b2 / epic / epicsin12] borrar las 3 variables con quiebre en 202010 ----
if (PARAM$brazo %in% c("sin3", "combinado", "sin3b2", "epic", "epicsin12", "trad")) {
  stopifnot(all(VARS_ROTAS %in% names(dataset)))
  dataset[, (VARS_ROTAS) := NULL]
  cat("[sin3] borradas:", paste(VARS_ROTAS, collapse = ", "), "\n")
  bitacora("Borradas las 3 variables")
}

#### ---- FE historico: lags y deltas de orden 1 y 2 ----
bitacora("Feature Engineering Historico START")
campos_lag <- setdiff(colnames(dataset), campos_excluidos)
campos_lag <- campos_lag[sapply(dataset[, ..campos_lag], is.numeric)]
cat("Lags y deltas para", length(campos_lag), "variables\n")
t0 <- Sys.time()
dataset[, (paste0(campos_lag, "_lag1")) := shift(.SD, n = 1, fill = NA, type = "lag"), by = numero_de_cliente, .SDcols = campos_lag]
dataset[, (paste0(campos_lag, "_lag2")) := shift(.SD, n = 2, fill = NA, type = "lag"), by = numero_de_cliente, .SDcols = campos_lag]
for (campo in campos_lag) {
  set(dataset, j = paste0(campo, "_delta1"), value = dataset[[campo]] - dataset[[paste0(campo, "_lag1")]])
  set(dataset, j = paste0(campo, "_delta2"), value = dataset[[campo]] - dataset[[paste0(campo, "_lag2")]])
}

# [BRAZO lag12 / epic] lag y delta de orden 12 para las mismas variables (campos_lag), con el mismo shift por
# posicion (Epic hace exactamente esto: lags 1, 2 y 12 con sus deltas). dataset esta ordenado por
# numero_de_cliente, foto_mes (setorder despues de la lectura).
if (PARAM$brazo %in% c("lag12", "epic")) {
  dataset[, (paste0(campos_lag, "_lag12")) := shift(.SD, n = 12, fill = NA, type = "lag"), by = numero_de_cliente, .SDcols = campos_lag]
  for (campo in campos_lag) set(dataset, j = paste0(campo, "_delta12"), value = dataset[[campo]] - dataset[[paste0(campo, "_lag12")]])
  cat("[lag12] agregadas", 2L * length(campos_lag), "columnas (lag12 y delta12)\n")
  bitacora("Lag 12 y delta 12")
}
cat("Listo en", round(as.numeric(Sys.time() - t0, units = "secs"), 1), "seg |", ncol(dataset), "columnas\n")
bitacora("Feature Engineering Historico END")

#### ---- particiones de meses ----
CLASES_POSITIVAS <- if (PARAM$brazo == "sin3b2") "BAJA+2" else c("BAJA+2", "BAJA+1")
dataset[, clase01 := ifelse(clase_ternaria %in% CLASES_POSITIVAS, 1L, 0L)]
cat("Clase positiva:", paste(CLASES_POSITIVAS, collapse = " + "), "\n")

# Una sola tabla para la busqueda (PARAM$train) y el final (PARAM$train_final), que la contiene: evita tener
# dos copias en memoria. en_bo marca los meses de la busqueda.
dataset_train <- dataset[foto_mes %in% PARAM$train_final]
dataset_train[, en_bo := foto_mes %in% PARAM$train]
dataset_validate <- dataset[foto_mes %in% PARAM$validate]
dfuture <- dataset[foto_mes %in% PARAM$future]
rm(dataset); gc(full = TRUE, verbose = FALSE)
fwrite(dataset_train[, .N, list(foto_mes, clase_ternaria, en_bo)][order(foto_mes, clase_ternaria)], "filas_por_mes_y_clase.csv")
bitacora("Particion de meses")

#### ---- particion 70/30 (solo meses de la busqueda) y undersampling de la busqueda ----
# Con training_pct 100 (Epic) todas las filas quedan en fold 1: la busqueda usa todos los meses de train.
cat("Busqueda: usa el", PARAM$training_pct, "% de las filas de los meses de train",
    if (PARAM$training_pct == 100) "(sin particion, como Epic)" else "(particion de rare)", "\n")
set.seed(PARAM$semilla_primigenia, "L'Ecuyer-CMRG")
bloque <- unlist(mapply(function(x, y) rep(y, x), c(PARAM$training_pct, 100L - PARAM$training_pct), 1:2))
dataset_train[en_bo == TRUE, fold := sample(rep(bloque, ceiling(.N / length(bloque))))[1:.N], by = clase_ternaria]

set.seed(PARAM$semilla_primigenia, kind = "L'Ecuyer-CMRG")
dataset_train[, azar := runif(nrow(dataset_train))]
dataset_train[, training := 0L]
dataset_train[en_bo == TRUE & fold == 1 &
                (azar <= PARAM$trainingstrategy$undersampling | clase_ternaria %in% c("BAJA+1", "BAJA+2")),
              training := 1L]

campos_buenos <- setdiff(colnames(dataset_train), c("clase_ternaria", "clase01", "fold", "azar", "training", "en_bo"))
cat("Columnas para entrenar:", length(campos_buenos), "\n")
writeLines(campos_buenos, "columnas_entrenamiento.txt")
fwrite(dataset_train[training == 1L, list(numero_de_cliente, foto_mes)], "filas_busqueda.csv.gz")
bitacora("Training meses")

#### ---- busqueda bayesiana (con reutilizacion) ----
n_eval_esperadas <- PARAM$hyperparametertuning$init + PARAM$hyperparametertuning$iteraciones
REUSAR_BO <- SIN_BUSQUEDA || (Sys.getenv("RARE_REUSE_BO") == "1" && file.exists("BO_log.txt") &&
  nrow(fread("BO_log.txt")) == n_eval_esperadas)
if (SIN_BUSQUEDA) {
  cat("Sin busqueda: hiperparametros fijados para la semilla", PARAM$semilla_primigenia, "\n")
  bitacora("Sin Bayesian Optimization (hiperparametros fijados)")
} else if (REUSAR_BO) {
  cat("Reutilizo BO_log.txt de la corrida anterior (", n_eval_esperadas, "pruebas): salteo la busqueda\n")
  bitacora("Bayesian Optimization REUTILIZADA")
}

if (!REUSAR_BO) {

  cache_bo <- NULL
  arch_prev <- list.files(".", pattern = "^BO_log.*\\.txt$")
  if (length(arch_prev)) {
    cache_bo <- rbindlist(lapply(arch_prev, fread), fill = TRUE)
    cache_bo <- unique(cache_bo, by = NOMBRES_HS)
    cat("Pruebas de corridas anteriores disponibles para reutilizar:", nrow(cache_bo), "\n")
  }
  buscar_cache <- function(xs) {
    if (is.null(cache_bo)) return(NULL)
    ok <- rep(TRUE, nrow(cache_bo))
    for (h in NOMBRES_HS) ok <- ok & abs(cache_bo[[h]] - xs[[h]]) <= 1e-9 * pmax(1, abs(xs[[h]]))
    if (!any(ok)) return(NULL)
    reg <- as.list(cache_bo[which(ok)[1]])
    reg$fecha <- NULL
    reg
  }

  giter <- 0
  if (file.exists("BO_log.txt")) {
    archivo_viejo <- paste0("BO_log_", format(Sys.time(), "%Y%m%d_%H%M%S"), ".txt")
    file.rename("BO_log.txt", archivo_viejo)
    cat("BO_log.txt anterior archivado como", archivo_viejo, "\n")
  }

  primos <- generate_primes(min = 100000, max = 1000000)
  set.seed(PARAM$semilla_primigenia, kind = "L'Ecuyer-CMRG")
  sem_qty <- PARAM$hyperparametertuning$kmaldicion * PARAM$hyperparametertuning$ksemillerio
  PARAM$semillas_BO <- sample(primos, sem_qty)
  bitacora("Bayesian Optimization semillas")

  # el modelo de cada prueba se graba en el disco local de la VM, no en el bucket (son cientos de escrituras)
  ARCH_MODELITO <- file.path(tempdir(), "modelito.txt")

  Estimar_lightgbm_one <- function(xs, subiter, semillas_local) {
    param_completo <- modifyList(PARAM$lgbm$param_fijos, xs)
    xx <- copy(param_completo)                 # lo que se loguea (con el _log si la busqueda es en log2)
    param_completo <- param_lgbm(param_completo)  # lo que recibe LightGBM
    if (HESS_LOG) xx$min_sum_hessian_in_leaf <- param_completo$min_sum_hessian_in_leaf
    tb_pred <- copy(dvalidate[, list(gan)])
    tb_pred[, prob := 0.0]
    kpi <- list(arb_real = c(), hojas_total = c(), vhojas = list())

    for (isem in seq_along(semillas_local)) {
      param_completo$seed <- semillas_local[isem]
      modelo <- lgb.train(data = dtrain, param = param_completo)
      lgb.save(modelo, file = ARCH_MODELITO)
      res <- system(paste("grep leaf_value", ARCH_MODELITO, "| wc"), intern = TRUE)
      res1 <- strsplit(trimws(gsub("\\s+", " ", res)), " ")
      kpi$arb_real <- c(kpi$arb_real, as.integer(res1[[1]][1]))
      kpi$hojas_total <- c(kpi$hojas_total, as.integer(res1[[1]][2]))
      res2 <- system(paste("grep leaf_value", ARCH_MODELITO, "| awk '{print NF}'"), intern = TRUE)
      kpi$vhojas[[isem]] <- unlist(as.integer(strsplit(trimws(gsub("\\s+", " ", res2)), " ")))
      prediccion <- predict(object = modelo, newdata = validate_matrix, num_iteration = param_completo$num_iterations)
      tb_pred[, prob := prob + prediccion]  # acumulo semillerio
    }

    # ganancia suavizada del semillerio en el mes de validacion
    setorder(tb_pred, -prob)
    tb_pred[, gan_acum := cumsum(gan)]
    tb_pred[, gan_suave := frollmean(gan_acum, n = 1001, align = "center", na.rm = TRUE)]
    ganancia_max <- tb_pred[, max(gan_suave, na.rm = TRUE)]

    xx$columnas <- ncol(dtrain)
    xx$registros <- nrow(dtrain)
    xx$validate <- nrow(validate_matrix)
    xx$ksemillerio <- length(semillas_local)
    xx$arbolitos <- mean(kpi$arb_real)
    xx$hojas_min <- mean(unlist(lapply(kpi$vhojas, min)))
    xx$hojas_mean <- mean(unlist(lapply(kpi$vhojas, mean)))
    xx$hojas_max <- mean(unlist(lapply(kpi$vhojas, max)))
    xx$hojas_total <- sum(kpi$hojas_total)
    xx$subiter <- subiter
    xx$iter <- giter
    xx$metrica <- ganancia_max
    return(xx)
  }

  Estimar_lightgbm <- function(xs) {
    flush.console()
    giter <<- giter + 1
    semillas_local <- PARAM$semillas_BO[seq(PARAM$hyperparametertuning$ksemillerio)]
    res1 <- buscar_cache(xs)
    reutilizada <- !is.null(res1)
    if (reutilizada) {
      res1$iter <- giter
      cat("(reutilizada) ")
    } else {
      res1 <- Estimar_lightgbm_one(xs, 1, semillas_local)
    }
    cat(res1$metrica, "\t")
    # maldicion del ganador: si supera a la mejor, se repite con otros grupos de semillas y queda la peor
    if (!reutilizada & res1$metrica > GLOBAL_metrica_mayor & PARAM$hyperparametertuning$kmaldicion > 1) {
      menor <- res1$metrica
      for (i in 2:PARAM$hyperparametertuning$kmaldicion) {
        desde <- PARAM$hyperparametertuning$ksemillerio * (i - 1) + 1
        hasta <- desde + PARAM$hyperparametertuning$ksemillerio - 1
        res <- Estimar_lightgbm_one(xs, i, PARAM$semillas_BO[desde:hasta])
        cat(res$metrica, "\t")
        bitacora(paste0("Bayesian Optimization  iter= ", giter, " repeticion ", i, " de ",
                        PARAM$hyperparametertuning$kmaldicion, " (maldicion del ganador)"), verbose = FALSE)
        if (res$metrica < menor) {
          menor <- res$metrica
          res1 <- copy(res)
        }
      }
    }
    cat("\n")
    if (res1$metrica > GLOBAL_metrica_mayor) GLOBAL_metrica_mayor <<- res1$metrica
    loguear(res1, "BO_log.txt")
    bitacora(paste0("Bayesian Optimization  iter= ", res1$iter, ifelse(reutilizada, " (reutilizada)", "")))
    set.seed(PARAM$semilla_primigenia, kind = "L'Ecuyer-CMRG")  # le reordeno a mlr3MBO
    return(list(metrica = res1$metrica))
  }

  dtrain <- lgb.Dataset(
    data = data.matrix(dataset_train[training == 1L, campos_buenos, with = FALSE]),
    label = dataset_train[training == 1L, clase01],
    free_raw_data = FALSE
  )
  cat("dtrain:", nrow(dtrain), "filas x", ncol(dtrain), "columnas\n")
  dvalidate <- dataset_validate
  dvalidate[, gan := ifelse(clase_ternaria == "BAJA+2", GAN_ACIERTO / 1e6, GAN_ERROR / 1e6)]
  validate_matrix <- data.matrix(dvalidate[, campos_buenos, with = FALSE])
  gc(full = TRUE, verbose = FALSE)
  bitacora("dtrain y validate creados")

  t0_bo <- Sys.time()
  objective <- ObjectiveRFun$new(
    fun = Estimar_lightgbm,
    domain = PARAM$hypeparametertuning$hs,
    codomain = ps(metrica = p_dbl(tags = "maximize")),
    id = "BO_lightgbm"
  )
  instance <- OptimInstanceBatchSingleCrit$new(
    objective = objective,
    terminator = trm("evals", n_evals = n_eval_esperadas)
  )
  surrogate <- srlrn(lrn("regr.km", optim.method = "BFGS", nugget.estim = TRUE, control = list(trace = FALSE)))
  acq_function <- acqf("ei")
  acq_optimizer <- acqo(optimizer = opt("random_search", batch_size = 1000), terminator = trm("evals", n_evals = 1000))
  optimizer <- opt("mbo", loop_function = bayesopt_ego, surrogate = surrogate,
                   acq_function = acq_function, acq_optimizer = acq_optimizer)

  bitacora("Bayesian Optimization START")
  GLOBAL_metrica_mayor <- -Inf
  bayesiana_salida <- optimizer$optimize(instance)
  bitacora("Bayesian Optimization END")
  cat("Evaluaciones de la BO:", nrow(instance$archive$data), "| esperadas:", n_eval_esperadas, "\n")
  marcar_tiempo("bayesiana", t0_bo)
}  # fin del bloque de busqueda

#### ---- mejores hiperparametros ----
if (SIN_BUSQUEDA) {
  tb_bayesiana <- data.table(metrica = NA_real_)
  param_final <- modifyList(PARAM$lgbm$param_fijos, HP_FIJADOS)
} else {
  tb_bayesiana <- fread("BO_log.txt")
  stopifnot(nrow(tb_bayesiana) == n_eval_esperadas)
  setorder(tb_bayesiana, -metrica)
  PARAM$out$lgbm$mejores_hiperparametros <- as.list(tb_bayesiana[1])
  param_final <- modifyList(PARAM$lgbm$param_fijos, PARAM$out$lgbm$mejores_hiperparametros[NOMBRES_HS])
}
param_final <- param_lgbm(param_final)  # [Epic] 2^min_sum_hessian_in_leaf_log, antes de la conversion
if (PARAM$trainingstrategy$hp_conversion) {
  param_final$min_sum_hessian_in_leaf <- param_final$min_sum_hessian_in_leaf *
    (PARAM$trainingstrategy$undersampling_final / PARAM$trainingstrategy$undersampling)
}
suppressWarnings(rm(dtrain, dvalidate, validate_matrix, dataset_validate)); gc(full = TRUE, verbose = FALSE)
print(tb_bayesiana[1, c(NOMBRES_HS, "metrica"), with = FALSE])
hp_mostrar <- intersect(c("learning_rate", "min_sum_hessian_in_leaf", "num_iterations", "num_leaves",
                          "feature_fraction", "feature_fraction_bynode"), names(param_final))
cat("param_final:", paste(hp_mostrar, unlist(param_final[hp_mostrar]), sep = "=", collapse = " | "), "\n")
bitacora("Final Training housekeeping")

#### ---- entrenamiento final (semillerio) ----
primos <- generate_primes(min = 100000, max = 1000000)
set.seed(PARAM$semilla_primigenia, kind = "L'Ecuyer-CMRG")
PARAM$semillas_final <- sample(primos, PARAM$semillas_finales_n)
bitacora("Final Training semillas")

bitacora("Final Training START")
X_future <- data.matrix(dfuture[, campos_buenos, with = FALSE])
prob_semillas <- matrix(NA_real_, nrow = nrow(X_future), ncol = length(PARAM$semillas_final))
t0_prod <- Sys.time()
lista_importancia <- list()
tiempos_semillas <- list()

# [CORRECCION] el final entrena con PARAM$train_final (la notebook publicada usaba solo PARAM$train)
set.seed(PARAM$semilla_primigenia, kind = "L'Ecuyer-CMRG")
dataset_train[, azar := runif(.N)]
dataset_train_sample <- dataset_train[foto_mes %in% PARAM$train_final &
  (azar <= PARAM$trainingstrategy$undersampling_final | clase_ternaria %in% c("BAJA+1", "BAJA+2"))]
fwrite(dataset_train_sample[, .N, list(foto_mes, clase_ternaria)][order(foto_mes, clase_ternaria)], "filas_final_por_mes.csv")
dtrain_final <- lgb.Dataset(
  data = data.matrix(dataset_train_sample[, campos_buenos, with = FALSE]),
  label = dataset_train_sample[, clase01]
)
rm(dataset_train, dataset_train_sample); gc(full = TRUE, verbose = FALSE)

# Punto de control: cada 32 semillas se graba lo hecho. Al relanzar con RARE_REUSE_BO=1 se sigue desde ahi, solo si
# coinciden las semillas, los hiperparametros y los clientes del future (si no, se empieza de cero).
ARCH_CKPT <- "final_checkpoint.rds"
CADA_CKPT <- 32L
j_desde <- 1L
if (Sys.getenv("RARE_REUSE_BO") == "1" && file.exists(ARCH_CKPT)) {
  ck <- tryCatch(readRDS(ARCH_CKPT), error = function(e) NULL)
  if (!is.null(ck) && identical(ck$semillas, PARAM$semillas_final) && isTRUE(all.equal(ck$param_final, param_final)) &&
      identical(ck$numero_de_cliente, dfuture$numero_de_cliente) && ck$j >= 1 && ck$j < length(PARAM$semillas_final)) {
    prob_semillas[, seq_len(ck$j)] <- ck$prob
    lista_importancia <- ck$importancia
    tiempos_semillas <- ck$tiempos
    j_desde <- ck$j + 1L
    cat("Retomo el entrenamiento final: ya estaban", ck$j, "semillas\n")
    bitacora(paste0("Final Training RETOMADO, ya estaban ", ck$j, " semillas"))
  } else cat("Hay un final_checkpoint.rds que no corresponde a esta corrida: empiezo el final de cero\n")
  rm(ck)
}

for (j in seq_along(PARAM$semillas_final)) {
  if (j < j_desde) next
  sem <- PARAM$semillas_final[j]
  t1 <- Sys.time()
  param_semilla <- param_final
  param_semilla$seed <- sem
  modelo_final <- lgb.train(data = dtrain_final, param = param_semilla)

  imp <- tryCatch(lgb.importance(modelo_final), error = function(e) NULL)
  if (is.null(imp)) {
    arch_tmp <- tempfile(fileext = ".txt")
    lgb.save(modelo_final, arch_tmp)
    lineas <- system(paste0("sed -n '/^feature_importances:/,/^$/p' ", arch_tmp), intern = TRUE)
    unlink(arch_tmp)
    lineas <- lineas[grepl("=", lineas)]
    imp <- data.table(Feature = sub("=.*$", "", lineas), Gain = NA_real_, Cover = NA_real_,
                      Frequency = as.numeric(sub("^.*=", "", lineas)))
    imp[, Frequency := Frequency / sum(Frequency)]
  }
  imp[, semilla := sem]
  lista_importancia[[j]] <- imp

  prob_semillas[, j] <- predict(modelo_final, X_future)
  rm(modelo_final); gc(verbose = FALSE)
  tiempos_semillas[[j]] <- data.table(semilla = sem, minutos = round(as.numeric(Sys.time() - t1, units = "mins"), 2))
  if (j %% 8 == 0 || j == length(PARAM$semillas_final)) bitacora(paste0("Final Training  iter= ", j))
  if (j %% CADA_CKPT == 0 && j < length(PARAM$semillas_final)) {
    tmp <- paste0(ARCH_CKPT, ".tmp")
    saveRDS(list(j = j, semillas = PARAM$semillas_final, param_final = param_final,
                 numero_de_cliente = dfuture$numero_de_cliente, prob = prob_semillas[, seq_len(j), drop = FALSE],
                 importancia = lista_importancia, tiempos = tiempos_semillas), tmp, compress = FALSE)
    file.rename(tmp, ARCH_CKPT)
  }
}

prob_final <- rowMeans(prob_semillas)
mes_future <- paste(PARAM$future, collapse = "_")
saveRDS(list(numero_de_cliente = dfuture$numero_de_cliente, foto_mes = dfuture$foto_mes,
             semillas = PARAM$semillas_final, prob = prob_semillas),
        paste0("prob_", mes_future, "_por_semilla.rds"))
fwrite(data.table(numero_de_cliente = dfuture$numero_de_cliente, foto_mes = dfuture$foto_mes,
                  clase_ternaria = dfuture$clase_ternaria, prob = prob_final),
       paste0("prob_", mes_future, "_ensamble.csv.gz"))
if (file.exists(ARCH_CKPT)) file.remove(ARCH_CKPT)  # ya estan las probabilidades completas

tb_importancia <- rbindlist(lista_importancia, fill = TRUE)
tb_importancia_prom <- tb_importancia[, list(Gain_prom = mean(Gain, na.rm = TRUE), Frequency_prom = mean(Frequency, na.rm = TRUE)),
                                      by = Feature][order(-Gain_prom, -Frequency_prom)]
fwrite(tb_importancia_prom, "feature_importance_promedio.csv")
fwrite(rbindlist(tiempos_semillas), "tiempos_por_semilla.csv")
marcar_tiempo("produccion_semillerio", t0_prod)
bitacora("Final Training END")

#### ---- resultados ----
fila_resumen <- data.table(
  brazo = PARAM$brazo, modo = PARAM$modo, semilla_primigenia = PARAM$semilla_primigenia,
  columnas = length(campos_buenos), ganancia_validacion_BO_M = tb_bayesiana[1, metrica]
)
for (h in NOMBRES_HS) fila_resumen[, (paste0("bo_", h)) := tb_bayesiana[1][[h]]]
fila_resumen[, `:=`(final_min_sum_hessian_in_leaf = param_final$min_sum_hessian_in_leaf,
                    final_learning_rate = param_final$learning_rate,
                    num_iterations = param_final$num_iterations, num_leaves = param_final$num_leaves,
                    semillas_finales = length(PARAM$semillas_final))]

if (PARAM$modo == "experimento") {
  auc_rank <- function(y, p) {
    r <- frank(p, ties.method = "average"); n1 <- sum(y == 1); n0 <- sum(y == 0)
    (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
  }
  gan_cliente <- ifelse(dfuture$clase_ternaria == "BAJA+2", GAN_ACIERTO, GAN_ERROR)
  orden <- order(-prob_final)
  r <- ganancia_suave_max(gan_cliente[orden])
  ganancia_max <- r$ganancia; envios_max <- r$envios
  gan_semilla <- sapply(seq_along(PARAM$semillas_final), function(j) ganancia_suave_max(gan_cliente[order(-prob_semillas[, j])])$ganancia)
  auc_test <- auc_rank(dfuture$clase01, prob_final)

  acum <- cumsum(gan_cliente[orden])
  fwrite(data.table(pos = seq_along(acum), ganancia_acumulada = acum)[pos %% 50 == 0 | pos == envios_max][pos <= 30000],
         "curva_ganancia.csv")
  envios <- sort(unique(c(PARAM$cortes, envios_max)))
  fwrite(data.table(envios = envios, ganancia_M = acum[envios] / 1e6), "ganancia_por_envios.csv")

  fila_resumen[, `:=`(auc_future = auc_test, ganancia_maxima = ganancia_max, envios_en_el_maximo = envios_max,
                      ganancia_semilla_media = mean(gan_semilla), ganancia_semilla_sd = sd(gan_semilla))]
  cat("\n================ WF_RARE", PARAM$brazo, "| semilla", PARAM$semilla_primigenia, "| future", mes_future, "================\n")
  cat("Ganancia de validacion (BO, M):", round(tb_bayesiana[1, metrica], 3), "\n")
  cat("AUC en future (ensamble):      ", round(auc_test, 5), "\n")
  cat("GANANCIA MAXIMA SUAVE (ensamble):", format(round(ganancia_max), big.mark = ".", scientific = FALSE),
      "con", envios_max, "envios\n")
  notificar(paste0("RARE ", PARAM$experimento, ": ", round(ganancia_max / 1e6, 2), " M"))
} else {
  # produccion: listas de envio para el bot (un numero_de_cliente por linea, sin encabezado)
  dir.create("entregas", showWarnings = FALSE)
  orden <- order(-prob_final)
  for (e in PARAM$cortes) {
    e <- min(e, length(orden))
    fwrite(data.table(numero_de_cliente = dfuture$numero_de_cliente[orden][seq_len(e)]),
           file.path("entregas", sprintf("%s_%05d.csv", PARAM$experimento, e)), col.names = FALSE)
  }
  cat("Listas de envio en", file.path(getwd(), "entregas"), "\n")
  notificar(paste0("RARE ", PARAM$experimento, ": produccion lista"))
}

fwrite(fila_resumen, "resumen.csv")
marcar_tiempo("TOTAL", t_inicio_total)
fwrite(data.table(etapa = names(tiempos), minutos = round(unlist(tiempos), 2)), "tiempos_ejecucion.csv")
print(fila_resumen)
bitacora("Fin")
