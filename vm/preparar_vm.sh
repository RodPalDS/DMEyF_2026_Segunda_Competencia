#!/bin/bash
# preparar_vm.sh -- se corre UNA vez en cada VM nueva, como usuario ds.
# Deja todo listo en ~/expcolab:
#   ~/expcolab/datasets/competencia_02_crudo.csv   (copiado del bucket)
#   ~/expcolab/exp  -> ~/buckets/b1/exp/colaborativos   (los resultados quedan en el bucket)
#   ~/expcolab/bfn/  BF_NUEVO.R, config_nuevo.yaml, correr_bfn.sh
# y revisa/instala los paquetes de R. Se puede correr de nuevo sin problema.
set -euo pipefail

B=~/buckets/b1
test -d "$B" || { echo "No esta montado el bucket en $B"; exit 1; }

mkdir -p ~/expcolab/datasets ~/expcolab/bfn ~/expcolab/logs "$B/exp/colaborativos"
[ -e ~/expcolab/exp ] || ln -s "$B/exp/colaborativos" ~/expcolab/exp

# archivos de la corrida (subidos a la raiz del bucket)
for f in BF_NUEVO.R config_nuevo.yaml correr_bfn.sh; do
  test -f "$B/$f" || { echo "Falta $f en la raiz del bucket"; exit 1; }
  cp "$B/$f" ~/expcolab/bfn/
done
# experimentos (si ya estan en el bucket)
for f in BF_LINEAL.R config_lineal.yaml correr_lin.sh; do
  [ -f "$B/$f" ] && cp "$B/$f" ~/expcolab/bfn/ && echo "Copiado $f"
done

# dataset
if [ ! -f ~/expcolab/datasets/competencia_02_crudo.csv ]; then
  echo "Copiando el dataset del bucket (puede tardar unos minutos)..."
  cp "$B/datasets/competencia_02_crudo.csv.gz" ~/expcolab/datasets/
  gunzip -f ~/expcolab/datasets/competencia_02_crudo.csv.gz
fi
ls -lh ~/expcolab/datasets

# paquetes de R (en la libreria personal de ds los que falten)
mkdir -p "$(Rscript -e 'cat(Sys.getenv("R_LIBS_USER"))')"
Rscript -e '
options(repos = c(CRAN = "https://cloud.r-project.org"))
lib <- Sys.getenv("R_LIBS_USER"); .libPaths(c(lib, .libPaths()))
p <- c("data.table","R.utils","rlist","rlang","primes","bbotk","mlr3","mlr3mbo","mlr3learners","DiceKriging","lightgbm","yaml","paradox")
falta <- p[!sapply(p, requireNamespace, quietly = TRUE)]
if (length(falta)) { cat("Instalando:", falta, "\n"); install.packages(falta, lib = lib) }
if (!requireNamespace("ulimit", quietly = TRUE)) {
  cat("Instalando ulimit desde GitHub\n")
  if (!requireNamespace("remotes", quietly = TRUE)) install.packages("remotes", lib = lib)
  remotes::install_github("krlmlr/ulimit", lib = lib, upgrade = "never")
}
falta <- c(p, "ulimit")[!sapply(c(p, "ulimit"), requireNamespace, quietly = TRUE)]
if (length(falta)) stop("No se pudieron instalar: ", paste(falta, collapse = ", "))
cat("Paquetes OK | R", R.version.string, "| lightgbm", as.character(packageVersion("lightgbm")), "\n")
'
echo "vCPU: $(nproc) | RAM: $(free -g | awk '/Mem:/ {print $2}') GB"
echo "PREPARACION OK"
