#!/usr/bin/env bash
# =====================================================================
#  VIGILANCIA SEMANAL DE SEGURIDAD - QF
#  Corre auditoria_seguridad.sh, compara con la semana anterior y manda
#  un resumen corto por Telegram. No cambia la configuración del servidor:
#  solo escribe sus propios archivos en /var/lib/qf-seguridad.
#
#  Uso (como root):
#    vigilancia_semanal.sh semanal   -> revisa, avisa y guarda la foto nueva
#    vigilancia_semanal.sh ver       -> revisa y muestra en pantalla (no avisa ni guarda)
#    vigilancia_semanal.sh aceptar   -> ya revisé lo que muestra "ver": lo da por conocido, sin avisar
#    vigilancia_semanal.sh prueba    -> manda un mensaje de prueba
#
#  Ajustes opcionales: /etc/qf-seguridad.conf   (ejemplo:  NOMBRE="ERP")
#  El token del bot NO va aquí: se lee del archivo que ya usa el servidor.
# =====================================================================
set -u
export LC_ALL=C.UTF-8
umask 077

RAIZ="${QFS_RAIZ:-}"                               # solo se cambia para pruebas
API="${QFS_API:-https://api.telegram.org}"         # solo se cambia para pruebas
ESPERA="${QFS_ESPERA:-60}"                         # segundos entre reintentos
AQUI="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
AUDITORIA="$AQUI/auditoria_seguridad.sh"
DATOS="$RAIZ/var/lib/qf-seguridad"
MAX_LISTA=10

NOMBRE="$(hostname -s 2>/dev/null || hostname)"
# shellcheck disable=SC1091
[ -r "$RAIZ/etc/qf-seguridad.conf" ] && . "$RAIZ/etc/qf-seguridad.conf"

MODO="${1:-}"
case "$MODO" in
  semanal|ver|aceptar|prueba) ;;
  *) echo "Uso: $0 semanal | ver | aceptar | prueba"; exit 2 ;;
esac
if [ "$(id -u)" -ne 0 ]; then echo "Hay que correrlo con sudo"; exit 1; fi

# ---------- Telegram ----------
# Busca TOKEN y CHAT_ID en los archivos que ya usa cada servidor (el primero que sirva)
leer_valor() { sed -n "s/^$2=//p" "$1" | head -1 | tr -d "\"' \r"; }
TOKEN=""; CHAT_ID=""
for f in "$RAIZ/etc/qf-monitor/telegram.conf" "$RAIZ/usr/local/bin/chequeo-salud-laptop.sh"; do
  [ -r "$f" ] || continue
  TOKEN="$(leer_valor "$f" TOKEN)"; CHAT_ID="$(leer_valor "$f" CHAT_ID)"
  [ -n "$TOKEN" ] && [ -n "$CHAT_ID" ] && break
done

enviar() {
  local texto="${1:0:3900}" i resp
  if [ -z "$TOKEN" ] || [ -z "$CHAT_ID" ]; then
    echo "ERROR: no encontré el token o el chat de Telegram" >&2; return 1
  fi
  for i in 1 2 3 4 5; do
    # La dirección lleva el token: va por la entrada, así no se ve en la lista de procesos
    resp="$(printf 'url = "%s/bot%s/sendMessage"\n' "$API" "$TOKEN" |
      curl -sS --max-time 30 -K - --data-urlencode "chat_id=$CHAT_ID" \
           --data-urlencode "text=$texto" 2>/dev/null)"
    case "$resp" in *'"ok":true'*) return 0 ;; esac
    [ "$i" -lt 5 ] && sleep "$ESPERA"
  done
  echo "ERROR: Telegram no aceptó el mensaje" >&2
  return 1
}

if [ "$MODO" = prueba ]; then
  enviar "🛡️ $NOMBRE: prueba de la revisión de seguridad semanal. Si ves esto, el aviso funciona." || exit 1
  echo "Mensaje de prueba enviado"; exit 0
fi

mkdir -p "$DATOS/reportes" || exit 1
exec 9> "$DATOS/candado"
flock -n 9 || { echo "Ya hay una revisión corriendo"; exit 1; }
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT

# ---------- Foto de lo delicado: tipo <TAB> nombre <TAB> huella ----------
fila()   { printf '%s\t%s\t%s\n' "$1" "$(printf '%s' "$2" | tr '\t\n' '  ')" "$3"; }
huella() { sha256sum < "$1" | cut -c1-16; }

foto_usuarios() {
  awk -F: '$3==0 || $7 !~ /(nologin|false|sync|halt|shutdown)$/ {print $1 "\t" $3 ":" $7}' "$RAIZ/etc/passwd" |
    while IFS=$'\t' read -r u h; do fila usuario "$u" "$h"; done
  awk -F: '$1=="sudo"||$1=="admin"||$1=="wheel"||$1=="docker" {n=split($4,m,","); for(i=1;i<=n;i++) if(m[i]!="") print m[i] " (grupo " $1 ")"}' "$RAIZ/etc/group" |
    while read -r a; do fila admin "$a" -; done
}

leer_llaves() {   # $1 = de quién es, $2 = archivo
  local linea fp op
  [ -f "$2" ] || return 0
  while IFS= read -r linea || [ -n "$linea" ]; do
    case "$linea" in ''|'#'*) continue ;; esac
    fp="$(printf '%s\n' "$linea" | ssh-keygen -lf - 2>/dev/null | cut -d' ' -f2-)"
    # Lo que va antes del tipo de llave son sus restricciones (from=, command=...)
    op="$(printf '%s' "$linea" | sed -E 's/(ssh-|ecdsa-|sk-).*//' | sha256sum | cut -c1-16)"
    [ -n "$fp" ] || fp="ilegible $(printf '%s' "$linea" | sha256sum | cut -c1-16)"
    fila llave "$1: $fp" "$op"
  done < "$2"
}

foto_llaves() {
  local u casa f d
  while IFS=: read -r u _ _ _ _ casa _; do
    leer_llaves "$u" "$RAIZ$casa/.ssh/authorized_keys"
    leer_llaves "$u" "$RAIZ$casa/.ssh/authorized_keys2"
  done < "$RAIZ/etc/passwd"
  # sshd también puede leer llaves de una carpeta aparte (AuthorizedKeysFile, incluso dentro de "Match")
  cat "$RAIZ/etc/ssh/sshd_config" "$RAIZ"/etc/ssh/sshd_config.d/*.conf 2>/dev/null |
    awk 'tolower($1)=="authorizedkeysfile" {for(i=2;i<=NF;i++) if($i ~ /^\//) print $i}' | tr -d '"' | sort -u |
    while IFS= read -r f; do
      case "$f" in
        *%*) d="${f%%%*}"   # lo que está antes de %u o %h
             [ "$d" = / ] && continue
             find "$RAIZ${d%/*}" -type f 2>/dev/null | while IFS= read -r f; do leer_llaves "${f#"$RAIZ"}" "$f"; done ;;
        *) leer_llaves "$f" "$RAIZ$f" ;;
      esac
    done
}

foto_archivos() {
  local f
  for f in "$RAIZ"/etc/sudoers "$RAIZ"/etc/sudoers.d/*; do
    [ -f "$f" ] && fila sudo "${f#"$RAIZ"}" "$(huella "$f")"
  done
  for f in "$RAIZ"/etc/ssh/sshd_config "$RAIZ"/etc/ssh/sshd_config.d/*; do
    [ -f "$f" ] && fila ssh "${f#"$RAIZ"}" "$(huella "$f")"
  done
  for f in "$RAIZ"/etc/crontab "$RAIZ"/etc/cron.*/* "$RAIZ"/var/spool/cron/crontabs/*; do
    [ -f "$f" ] && fila tarea "${f#"$RAIZ"}" "$(huella "$f")"
  done
  for f in "$RAIZ"/etc/systemd/system/*.service "$RAIZ"/etc/systemd/system/*.timer; do
    { [ -f "$f" ] && [ ! -L "$f" ]; } || continue
    case "${f##*/}" in snap.*|snap-*) continue ;; esac   # snap los rehace en cada actualización
    fila servicio "${f#"$RAIZ"}" "$(huella "$f")"
  done
}

# PHP que NO está en git. Lo que llega con un "git pull" normal no hace ruido;
# un archivo dejado a mano (o por un intruso) sí aparece.
foto_php() {
  local base repo dueno f
  for base in "$RAIZ"/var/www "$RAIZ"/home/*/web; do
    [ -d "$base" ] || continue
    find "$base" -xdev \( -name vendor -o -name node_modules -o -name .git \) -prune -o \
      -type f \( -iname '*.php' -o -iname '*.phtml' -o -iname '*.phar' \) -print
  done | sort -u > "$TMP/php"
  : > "$TMP/php_git"
  for base in "$RAIZ"/var/www "$RAIZ"/home/*/web; do
    [ -d "$base" ] || continue
    find "$base" -xdev -maxdepth 4 \( -name vendor -o -name node_modules \) -prune -o -name .git -print -prune
  done | while IFS= read -r repo; do
    repo="${repo%/.git}"
    # Se corre como el dueño de la carpeta: la configuración de un repo puede ejecutar programas
    dueno="$(stat -c %U "$repo/.git")"
    runuser -u "$dueno" -- git -c safe.directory='*' -c core.fsmonitor=false -C "$repo" ls-files -z 2>/dev/null |
      tr '\0' '\n' | grep -iE '\.(php|phtml|phar)$' | sed "s|^|${repo//|/\\|}/|" >> "$TMP/php_git"
  done
  sort -u -o "$TMP/php_git" "$TMP/php_git"
  comm -23 "$TMP/php" "$TMP/php_git" | while IFS= read -r f; do fila php "${f#"$RAIZ"}" -; done
}

{ foto_usuarios; foto_llaves; foto_archivos; foto_php; } | sort -u > "$TMP/foto"

# ---------- Auditoría completa ----------
REPORTE="$TMP/reporte.txt"
AUDIT_ROOT="$RAIZ" AUDIT_OUT="$REPORTE" timeout 45m bash "$AUDITORIA" > "$TMP/pantalla" 2>&1
if ! grep -q '^  CRITICOS: ' "$REPORTE" 2>/dev/null; then
  tail -5 "$TMP/pantalla" >&2
  [ "$MODO" = semanal ] && enviar "🔴 $NOMBRE: la revisión de seguridad semanal NO terminó. Hay que mirar por qué: journalctl -u qf-seguridad"
  exit 1
fi

# Hallazgos: "C" crítico (con sus archivos), "A" aviso (solo el título).
# Se quitan los números que cambian solos para no repetir lo mismo cada semana.
awk '
  /^\[CRITICO\]/ {t=$0; sub(/^\[CRITICO\] */,"",t); sub(/:$/,"",t); print "C\t" t; c=1; next}
  /^\[AVISO\]/   {a=$0; sub(/^\[AVISO\] */,"",a); sub(/:$/,"",a); print "A\t" a; c=0; next}
  /^\[OK\]/      {c=0; next}
  c && /^ *>> /  {d=$0; sub(/^ *>> */,"",d); gsub(/pid [0-9]+/,"pid",d); print "C\t" t "\t" d}
' "$REPORTE" | sed -E '/^A/{s/^A\t[0-9]+ (.)/A\t\U\1/; s/ *\(de [0-9]+ en total\)//}' | sort -u > "$TMP/hallazgos"

# ---------- Comparar con la foto anterior ----------
PRIMERA=no
[ -f "$DATOS/foto" ] && [ -f "$DATOS/hallazgos" ] || PRIMERA=si
if [ "$PRIMERA" = no ]; then
  awk -F'\t' '
    BEGIN {n["usuario"]="usuario"; n["admin"]="administrador"; n["llave"]="llave SSH"; n["sudo"]="permiso sudo"; n["ssh"]="configuración SSH"
           n["tarea"]="tarea programada"; n["servicio"]="servicio"; n["php"]="PHP fuera de git"}
    {k=$1 "\t" $2}
    NR==FNR {antes[k]=$3; next}
    {ahora[k]=1
     if (!(k in antes)) print $1 "\t➕ " n[$1] ": " $2
     else if (antes[k]!=$3) print $1 "\t✏️ cambió " n[$1] ": " $2}
    END {for (k in antes) if (!(k in ahora)) {split(k,p,"\t"); if (p[1]!="php") print p[1] "\t➖ ya no está " n[p[1]] ": " p[2]}}
  ' "$DATOS/foto" "$TMP/foto" | sort > "$TMP/cambios"
  comm -13 "$DATOS/hallazgos" "$TMP/hallazgos" > "$TMP/nuevos"
else
  : > "$TMP/cambios"
  cp "$TMP/hallazgos" "$TMP/nuevos"
fi

# ---------- Mensaje ----------
cuenta() { grep -c "$1" "$2" || true; }
lista() {   # $1 archivo ya filtrado: máximo MAX_LISTA renglones
  local total; total=$(wc -l < "$1")
  head -n "$MAX_LISTA" "$1" | cut -c1-220
  [ "$total" -gt "$MAX_LISTA" ] && echo "… y $((total - MAX_LISTA)) más (están en el reporte)"
  return 0
}
# El título una sola vez y debajo sus archivos
grep '^C' "$TMP/nuevos" | awk -F'\t' '$2!=t {print "• " $2; t=$2} $3!="" {print "   " $3}' > "$TMP/crit_nuevos"
grep '^A' "$TMP/nuevos" | cut -f2- | sed 's/^/• /' > "$TMP/avisos_nuevos"
# Los PHP van al final para que nunca tapen un usuario o una llave nueva
{ grep -v '^php' "$TMP/cambios"; grep '^php' "$TMP/cambios"; } | cut -f2- > "$TMP/cambios_txt"
N_CRIT=$(wc -l < "$TMP/crit_nuevos"); N_CAMB=$(wc -l < "$TMP/cambios_txt"); N_AVI=$(wc -l < "$TMP/avisos_nuevos")
T_CRIT=$(sed -nE 's/^  CRITICOS: ([0-9]+).*/\1/p' "$REPORTE" | tail -1)
PEND_SEG=$(sed -nE 's/^\[AVISO\] *([0-9]+) actualizaciones DE SEGURIDAD.*/\1/p' "$REPORTE")
T_AVI=$(sed -nE 's/.*AVISOS: ([0-9]+).*/\1/p' "$REPORTE" | tail -1)

FECHA="$(TZ=America/Guayaquil date '+%Y-%m-%d_%H%M')"
FINAL="$DATOS/reportes/reporte_$FECHA.txt"
{
  echo "🛡️ Revisión de seguridad semanal: $NOMBRE"
  TZ=America/Guayaquil date '+%d/%m/%Y %H:%M'
  echo
  if   [ "$N_CRIT" -gt 0 ]; then echo "🔴 Hay algo crítico que mirar"
  elif [ "$N_CAMB" -gt 0 ]; then echo "🟠 Hubo cambios esta semana. ¿Los reconoces?"
  elif [ "$N_AVI" -gt 0 ];  then echo "🟡 Nada grave, hay avisos"
  else echo "✅ Todo bien, sin novedades"; fi
  [ "$PRIMERA" = si ] && echo "Primera revisión: guardé cómo está hoy el servidor. Desde la próxima semana te aviso solo lo que cambie."
  if [ "$N_CRIT" -gt 0 ]; then echo; echo "Crítico:"; lista "$TMP/crit_nuevos"; fi
  if [ "$N_CAMB" -gt 0 ]; then echo; echo "Cambios desde la última revisión:"; lista "$TMP/cambios_txt"; fi
  if [ "$N_AVI" -gt 0 ];  then echo; echo "Avisos:"; lista "$TMP/avisos_nuevos"; fi
  echo
  echo "En total: $T_CRIT críticos y $T_AVI avisos (incluye los ya conocidos)."
  # Esto se repite cada semana hasta que se arregle
  [ -n "$PEND_SEG" ] && echo "Actualizaciones de seguridad pendientes: $PEND_SEG"
  [ -f "$RAIZ/var/run/reboot-required" ] && echo "Falta reiniciar el servidor para terminar de actualizar"
  echo "Usuarios: $(cuenta '^usuario' "$TMP/foto") · Llaves SSH: $(cuenta '^llave' "$TMP/foto")"
  echo "Reporte: $FINAL"
} > "$TMP/mensaje"

if [ "$MODO" = ver ]; then cat "$TMP/mensaje"; echo "(modo ver: no se avisó ni se guardó nada)"; exit 0; fi

{ cat "$REPORTE"; echo; echo "===== CAMBIOS DESDE LA REVISION ANTERIOR ====="; cat "$TMP/cambios_txt"; } > "$FINAL"
if [ "$MODO" = semanal ]; then enviar "$(cat "$TMP/mensaje")" || exit 1; fi
# La foto se guarda solo si el aviso llegó: así un cambio nunca se pierde sin avisar
mv "$TMP/foto" "$DATOS/foto"; mv "$TMP/hallazgos" "$DATOS/hallazgos"
find "$DATOS/reportes" -name 'reporte_*.txt' -mtime +120 -delete
echo "Listo ($MODO). Reporte: $FINAL"
