#!/bin/bash
# =============================================================================
# correr_rare.sh - corre WF_RARE.R para un brazo y una o varias semillas primigenias, en serie.
#   bash ~/expcolab/rare/correr_rare.sh <brazo> <semilla> [<semilla> ...]
#   bash ~/expcolab/rare/correr_rare.sh prod_<brazo> <semilla> ...     (modo produccion, predice 202108)
#   brazos: baseline (RB) | sin3 (RS) | fe (RF) | combinado (RC) | lag12 (RL) | sin3b2 (RT) | epic (RE) |
#   epicsin12 (RN) | trad (RD);
#   en produccion llevan P adelante.
#
# - Saltea una semilla si su carpeta ya tiene resumen.csv (corrida terminada).
# - Siempre lanza con RARE_REUSE_BO=1: si una VM Spot se corto despues de la busqueda, no la repite;
#   si se corto a la mitad de la busqueda, reutiliza las pruebas ya hechas. Cada brazo y semilla tiene su
#   propia carpeta, asi que nunca se mezclan busquedas.
# - Deja el log de R dentro de la carpeta de la corrida, en el bucket.
# =============================================================================
set -uo pipefail
DIR="$HOME/expcolab/rare"
[ $# -ge 2 ] || { echo "uso: correr_rare.sh <brazo> <semilla> [<semilla> ...]"; exit 1; }
CFGNAME="$1"; shift
CFG="$DIR/config_${CFGNAME}.yaml"
[ -f "$CFG" ] || { echo "No existe $CFG"; exit 1; }

EXP=$(grep -E '^[[:space:]]+exp:' "$CFG" | head -1 | sed -E 's/^[^:]*:[[:space:]]*"?([^"#]*)"?.*$/\1/' | sed -E 's/[[:space:]]+$//')
BRAZO=$(grep -E '^brazo:' "$CFG" | sed -E 's/^brazo:[[:space:]]*"?([a-z0-9]+)"?.*$/\1/')
MODO=$(grep -E '^modo:' "$CFG" | sed -E 's/^modo:[[:space:]]*"?([a-z]+)"?.*$/\1/')
case "$BRAZO" in
  baseline) PREF=RB ;; sin3) PREF=RS ;; fe) PREF=RF ;; combinado) PREF=RC ;; lag12) PREF=RL ;; sin3b2) PREF=RT ;; epic) PREF=RE ;; epicsin12) PREF=RN ;; trad) PREF=RD ;;
  *) echo "brazo desconocido en $CFG: $BRAZO"; exit 1 ;;
esac
[ "$MODO" = "produccion" ] && PREF="P$PREF"
mkdir -p "$HOME/expcolab/logs"

for SEM in "$@"; do
  CARP="$EXP/${PREF}_${SEM}"
  if [ -f "$CARP/resumen.csv" ]; then
    echo "$(date '+%F %T') ${PREF}_${SEM}: ya terminada (hay resumen.csv), la salteo"
    continue
  fi
  LOG="$HOME/expcolab/logs/${PREF}_${SEM}.log"
  echo "$(date '+%F %T') ${PREF}_${SEM}: arranca (brazo $BRAZO, modo $MODO)"
  RARE_CONFIG="$CFG" SEMILLA="$SEM" RARE_REUSE_BO=1 Rscript "$DIR/WF_RARE.R" > "$LOG" 2>&1
  RC=$?
  mkdir -p "$CARP" && cp "$LOG" "$CARP/" 2>/dev/null
  if [ $RC -eq 0 ] && [ -f "$CARP/resumen.csv" ]; then
    echo "$(date '+%F %T') ${PREF}_${SEM}: TERMINADA"; tail -3 "$LOG"
  else
    echo "$(date '+%F %T') ${PREF}_${SEM}: FALLO (codigo $RC). Ultimas lineas del log:"; tail -25 "$LOG"
  fi
done
