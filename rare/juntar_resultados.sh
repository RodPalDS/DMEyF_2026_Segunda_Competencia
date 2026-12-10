#!/bin/bash
# =============================================================================
# juntar_resultados.sh - junta los resultados livianos de WF_RARE.R de UNA cuenta en un .tar.gz, para
# compararlos con los de la otra cuenta. Correr en Cloud Shell de cada cuenta (no hace falta una VM):
#     gsutil cat gs://<tu_bucket>/rare/juntar_resultados.sh | bash -s gs://<tu_bucket>
#   Para la prueba de confirmacion en 202104 (7/12), agregar la carpeta como segundo argumento:
#     gsutil cat gs://<tu_bucket>/rare/juntar_resultados.sh | bash -s gs://<tu_bucket> competencia2_m04
# Despues: menu de tres puntos de Cloud Shell -> Descargar -> el archivo que indica al final.
# No trae las probabilidades por semilla (.rds, pesadas): alcanza con resumen.csv y prob_*_ensamble.csv.gz.
# =============================================================================
set -euo pipefail
B="${1:?uso: juntar_resultados.sh gs://<bucket> [carpeta, por defecto competencia2]}"
SUB="${2:-competencia2}"
NOMBRE=$(basename "$B")
if [ "$SUB" != "competencia2" ]; then NOMBRE="${NOMBRE}_${SUB}"; fi
DEST="$HOME/resultados_$NOMBRE"
mkdir -p "$DEST"
gsutil -m rsync -r -x '.*\.rds$|.*filas_busqueda\.csv\.gz$' "$B/exp/$SUB" "$DEST"
tar -czf "$HOME/resultados_$NOMBRE.tar.gz" -C "$HOME" "resultados_$NOMBRE"
echo; echo "Corridas encontradas:"; ls "$DEST"
echo; echo "Archivo para descargar: $HOME/resultados_$NOMBRE.tar.gz ($(du -h "$HOME/resultados_$NOMBRE.tar.gz" | cut -f1))"
