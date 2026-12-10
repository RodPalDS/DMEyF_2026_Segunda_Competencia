#!/bin/bash
# =============================================================================
# preparar_rare.sh - deja lista esta VM para correr WF_RARE.R (Segunda Competencia, workflow "rare").
# Correr como ds, DESPUES de alistar la VM con el alistar_vm.sh de siempre:
#     sudo -u ds cat /home/ds/buckets/b1/alistar_vm.sh | sudo bash
#     sudo -u ds -H bash /home/ds/buckets/b1/rare/preparar_rare.sh
#
# Copia de ~/buckets/b1/rare/ a ~/expcolab/rare/: WF_RARE.R, fe_intrames.R, comparar_rare.R, los configs y
# correr_rare.sh. Controla paquetes de R, sintaxis, dataset y carpeta de salida.
# =============================================================================
set -euo pipefail
SRC="$HOME/buckets/b1/rare"
DST="$HOME/expcolab/rare"
mkdir -p "$DST" "$HOME/expcolab/logs"

if [ ! -d "$HOME/buckets/b1" ] || [ -z "$(ls -A "$HOME/buckets/b1" 2>/dev/null)" ]; then
  echo "El bucket no esta montado en ~/buckets/b1. Como root:"
  echo "  sudo systemctl daemon-reload; sudo systemctl restart 'buckets@ds'"
  exit 1
fi
for f in WF_RARE.R fe_intrames.R comparar_rare.R correr_rare.sh config_baseline.yaml config_sin3.yaml config_fe.yaml config_combinado.yaml config_lag12.yaml config_prod_lag12.yaml config_sin3b2.yaml config_prod_sin3b2.yaml config_epic.yaml config_prod_epic.yaml config_epicsin12.yaml config_prod_epicsin12.yaml config_trad.yaml config_prod_trad.yaml; do
  [ -f "$SRC/$f" ] || { echo "FALTA $SRC/$f (subi la carpeta rare/ completa a la raiz del bucket)"; exit 1; }
done
cp "$SRC"/*.R "$SRC"/*.sh "$SRC"/*.yaml "$DST"/
chmod +x "$DST"/*.sh

# dataset: competencia_02.csv(.gz) con clase, o el crudo
DS="$HOME/buckets/b1/datasets"
shopt -s nullglob
ENCONTRADOS=("$DS"/competencia_02.csv "$DS"/competencia_02.csv.gz "$DS"/competencia_02_crudo.csv "$DS"/competencia_02_crudo.csv.gz)
EXISTEN=()
for f in "${ENCONTRADOS[@]}"; do [ -f "$f" ] && EXISTEN+=("$f"); done
shopt -u nullglob
if [ ${#EXISTEN[@]} -gt 0 ]; then
  echo "Datasets disponibles (WF_RARE.R usa el primero con clase, o arma la clase desde el crudo):"; ls -la "${EXISTEN[@]}"
else
  echo "FALTA el dataset en $DS (competencia_02.csv, competencia_02.csv.gz o competencia_02_crudo.csv.gz)"; exit 1
fi
mkdir -p "$HOME/buckets/b1/exp/competencia2" "$HOME/buckets/b1/exp/competencia2_m04"   # _m04: prueba de confirmacion en 202104 (7/12)

Rscript -e '
p <- c("data.table","R.utils","rlist","rlang","ulimit","primes","bbotk","mlr3","mlr3mbo","mlr3learners","DiceKriging","lightgbm","yaml","paradox")
f <- p[!sapply(p, requireNamespace, quietly = TRUE)]
if (length(f)) { cat("FALTAN paquetes de R:", f, "\n"); quit(status = 1) }
for (a in c("WF_RARE.R","fe_intrames.R","comparar_rare.R")) invisible(parse(file = file.path(path.expand("~/expcolab/rare"), a)))
for (b in c("baseline","sin3","fe","combinado","lag12","sin3b2","epic","epicsin12","trad")) {
  cfg <- yaml::read_yaml(path.expand(sprintf("~/expcolab/rare/config_%s.yaml", b)), eval.expr = TRUE)
  if (!identical(cfg$brazo, b) || !identical(cfg$modo, "experimento") || cfg$lgbm$fijos$num_threads != 2) {
    cat("Config MAL:", sprintf("config_%s.yaml", b), "(revisar brazo, modo y num_threads)\n"); quit(status = 1)
  }
  ap <- path.expand(sprintf("~/expcolab/rare/config_prod_%s.yaml", b))
  if (file.exists(ap)) {
    cp <- yaml::read_yaml(ap, eval.expr = TRUE)
    if (!identical(cp$brazo, b) || !identical(cp$modo, "produccion") || max(cp$training$future) != 202108) {
      cat("Config MAL:", basename(ap), "(revisar brazo, modo y future)\n"); quit(status = 1)
    }
  }
}
for (a in c("config_epic.yaml", "config_prod_epic.yaml", "config_epicsin12.yaml", "config_prod_epicsin12.yaml")) {
  e <- yaml::read_yaml(path.expand(file.path("~/expcolab/rare", a)), eval.expr = TRUE)
  ok <- e$training$training_pct == 100 && e$bayesian$iteraciones == 10 && e$training$semillas_finales == 128 &&
    e$lgbm$fijos$feature_fraction_bynode == 0.2 && "min_sum_hessian_in_leaf_log" %in% names(e$lgbm$hs) &&
    e$lgbm$fijos$num_threads == 2
  if (!isTRUE(ok)) { cat("Config MAL:", a, "(no tiene los valores de Epic)\n"); quit(status = 1) }
}
for (b in c("epic", "sin3b2")) {
  am <- path.expand(sprintf("~/expcolab/rare/config_m04_%s.yaml", b))
  if (file.exists(am)) {
    m <- yaml::read_yaml(am, eval.expr = TRUE)
    if (!identical(m$brazo, b) || !identical(m$modo, "experimento") || max(m$training$future) != 202104 ||
        max(m$training$train_final) != 202102 || !grepl("competencia2_m04", m$directorios$exp)) {
      cat("Config MAL:", basename(am), "(revisar brazo, meses y carpeta competencia2_m04)\n"); quit(status = 1)
    }
  }
}
for (a in c("config_trad.yaml", "config_prod_trad.yaml")) {
  e <- yaml::read_yaml(path.expand(file.path("~/expcolab/rare", a)), eval.expr = TRUE)
  ok <- isTRUE(e$bayesian$sin_busqueda) && e$training$semillas_finales == 1 && e$lgbm$fijos$num_threads == 2 &&
    all(c("571369", "849571", "355049", "655531", "700103") %in% names(e$lgbm$finales_por_semilla))
  if (!isTRUE(ok)) { cat("Config MAL:", a, "(sin_busqueda, semillas_finales o hiperparametros por semilla)\n"); quit(status = 1) }
}
if (length(grep("SIN_BUSQUEDA", readLines(path.expand("~/expcolab/rare/WF_RARE.R")))) < 3) {
  cat("WF_RARE.R es una version vieja (no tiene el brazo trad): subi la nueva\n"); quit(status = 1)
}
if (length(grep("epicsin12", readLines(path.expand("~/expcolab/rare/WF_RARE.R")))) < 3) {
  cat("WF_RARE.R es una version vieja (no tiene el brazo epicsin12): subi la nueva\n"); quit(status = 1)
}
cat("Paquetes, sintaxis y configs: OK\n")'

NCPU=$(nproc)
echo; echo "Esta VM tiene $NCPU vCPU. Los configs usan num_threads 2."
[ "$NCPU" != "2" ] && echo "  -> Para usar todos los nucleos, lanza con RARE_THREADS=$NCPU delante (no cambia el resultado)."

echo; echo "Listo. Lanzar (como en BF_NUEVO, dentro de tmux):"
echo "  tmux new -s rare"
echo "  sudo -u ds -H bash -c 'bash ~/expcolab/rare/correr_rare.sh <brazo> <semilla> 2>&1 | tee -a ~/expcolab/logs/vm.log'; sudo shutdown -h now"
echo "  brazos: baseline | sin3 | fe | combinado | lag12 | sin3b2 | epic | epicsin12 | trad  (produccion: prod_<brazo>)     semillas: 571369 849571 355049 655531 700103"
