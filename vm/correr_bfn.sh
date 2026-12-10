#!/bin/bash
# correr_bfn.sh -- corre BF_NUEVO.R una vez por cada semilla primigenia que se le pase, una detras de otra.
#   bash correr_bfn.sh 571369 100613
# Cada corrida usa su propio config (config_<semilla>.yaml) y guarda todo en exp/colaborativos/BFN_<semilla>/ del bucket.
# Si una semilla ya tiene resumen.csv (corrida terminada), la saltea: sirve para relanzar despues de que Google apague una VM spot.
set -uo pipefail
cd "$(dirname "$0")"

test $# -ge 1 || { echo "Uso: bash correr_bfn.sh <semilla> [<semilla> ...]"; exit 1; }

for SEM in "$@"; do
  EXP="BFN_${SEM}"
  if [ -f "../exp/${EXP}/resumen.csv" ]; then
    echo "== ${EXP}: ya terminada, la salteo"; continue
  fi

  CFG="config_${SEM}.yaml"
  sed -e "s|^  semilla_primigenia:.*|  semilla_primigenia: [${SEM}]|" \
      -e "s|^  exp_name:.*|  exp_name: \"${EXP}\"|" config_nuevo.yaml > "$CFG"
  grep -q "semilla_primigenia: \[${SEM}\]" "$CFG" || { echo "No pude armar $CFG"; exit 1; }

  LOG="../logs/${EXP}.log"
  echo "== ${EXP}: inicio $(date)"
  BFN_REUSE_BO=1 BFN_CONFIG="$CFG" Rscript -e 'source("BF_NUEVO.R")' > "$LOG" 2>&1
  echo "== ${EXP}: fin $(date)"
  mkdir -p "../exp/${EXP}"
  cp "$LOG" "$CFG" "../exp/${EXP}/" 2>/dev/null

  if [ -f "../exp/${EXP}/resumen.csv" ]; then
    echo "== ${EXP}: OK"; cat "../exp/${EXP}/resumen.csv"
  else
    echo "== ${EXP}: TERMINO SIN resumen.csv (error). Ultimas lineas del log:"; tail -20 "$LOG"
  fi
done
echo "== Todas las semillas de esta VM procesadas: $(date)"
