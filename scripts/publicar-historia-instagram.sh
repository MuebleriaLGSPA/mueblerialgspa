#!/usr/bin/env bash
# Publica UNA historia de Instagram (@mueblerialgspa) rotando los videos/fotos de historias/.
# La usa la tarea programada de Claude (lunes, miércoles y viernes 19:00 hora Chile).
#
# - El token NO está aquí: el entorno de Claude lo agrega solo (secreto de red para graph.facebook.com).
# - Los archivos deben estar publicados en https://mueblerialgspa.com/historias/ (Netlify, al fusionar).
# - Rotación sin estado: cuenta los lun/mié/vie desde el 28-dic-2026 y toma el siguiente archivo.
#
# Uso: scripts/publicar-historia-instagram.sh            (elige según la fecha)
#      scripts/publicar-historia-instagram.sh historia-02.mp4   (forzar un archivo)
set -euo pipefail

IG_USER=17841408667965910
API=https://graph.facebook.com/v21.0
BASE_URL=https://mueblerialgspa.com/historias
CARPETA="$(cd "$(dirname "$0")/.." && pwd)/historias"

mapfile -t ARCHIVOS < <(cd "$CARPETA" && ls -1 | grep -iE '\.(mp4|mov|jpg|jpeg)$' | sort)
[ "${#ARCHIVOS[@]}" -gt 0 ] || { echo "No hay archivos en historias/"; exit 1; }

if [ $# -ge 1 ]; then
  ARCHIVO="$1"
else
  # Número de publicaciones (lun/mié/vie) desde el 28-dic-2026 hasta hoy (hora Chile), incluido hoy.
  HOY=$(TZ=America/Santiago date +%F)
  N=$(python3 -I -c "
import datetime as d
ini=d.date(2026,12,28); hoy=d.date.fromisoformat('$HOY')
print(sum(1 for i in range((hoy-ini).days+1) if (ini+d.timedelta(i)).weekday() in (0,2,4)))")
  IDX=$(( (N - 1) % ${#ARCHIVOS[@]} ))
  [ "$N" -ge 1 ] || IDX=0
  ARCHIVO="${ARCHIVOS[$IDX]}"
fi
URL="$BASE_URL/$ARCHIVO"
echo "Archivo: $ARCHIVO ($URL)"

# El archivo debe estar publicado en la web
curl -sSfI -m 30 "$URL" >/dev/null || { echo "ERROR: $URL no está publicado"; exit 1; }

case "${ARCHIVO,,}" in
  *.jpg|*.jpeg) CAMPO=image_url ;;
  *) CAMPO=video_url ;;
esac

RESP=$(curl -gsS -m 60 -X POST "$API/$IG_USER/media" --form-string media_type=STORIES --form-string "$CAMPO=$URL")
ID=$(python3 -I -c "import json,sys;print(json.loads(sys.argv[1]).get('id',''))" "$RESP")
[ -n "$ID" ] || { echo "ERROR creando contenedor: $RESP"; exit 1; }

# Esperar a que Instagram procese el video (hasta ~5 min)
for _ in $(seq 1 30); do
  ESTADO=$(curl -gsS -m 30 "$API/$ID?fields=status_code" | python3 -I -c "import json,sys;print(json.load(sys.stdin).get('status_code',''))")
  [ "$ESTADO" = FINISHED ] && break
  [ "$ESTADO" = ERROR ] && { echo "ERROR procesando: $(curl -gsS "$API/$ID?fields=status")"; exit 1; }
  sleep 10
done
[ "$ESTADO" = FINISHED ] || { echo "ERROR: el video no terminó de procesarse (estado $ESTADO)"; exit 1; }

PUB=$(curl -gsS -m 60 -X POST "$API/$IG_USER/media_publish" --form-string "creation_id=$ID")
echo "Publicado: $PUB"
echo "$PUB" | grep -q '"id"' || exit 1
