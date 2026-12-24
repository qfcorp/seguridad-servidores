#!/usr/bin/env bash
# Instala la vigilancia semanal: lunes 8:10 (hora de Ecuador), aviso por Telegram.
# Uso:       sudo bash instalar_vigilancia.sh "Nombre del servidor"
# Quitarla:  sudo bash instalar_vigilancia.sh --quitar
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Hay que correrlo con sudo"; exit 1; }
DESTINO=/usr/local/lib/qf-seguridad

if [ "${1:-}" = "--quitar" ]; then
  systemctl disable --now qf-seguridad.timer 2>/dev/null || true
  rm -f /etc/systemd/system/qf-seguridad.service /etc/systemd/system/qf-seguridad.timer
  rm -rf "$DESTINO"
  systemctl daemon-reload
  echo "Quitada. Los reportes siguen en /var/lib/qf-seguridad"
  exit 0
fi

NOMBRE="${1:-}"
[[ "$NOMBRE" =~ ^[A-Za-z0-9ÁÉÍÓÚáéíóúñÑ\ ._-]+$ ]] || { echo "Falta el nombre. Ejemplo: sudo bash $0 \"ERP\""; exit 1; }
AQUI="$(cd "$(dirname "$0")" && pwd)"

install -d -m 755 "$DESTINO"
install -m 755 "$AQUI/auditoria_seguridad.sh" "$AQUI/vigilancia_semanal.sh" "$DESTINO/"
printf 'NOMBRE="%s"\n' "$NOMBRE" > /etc/qf-seguridad.conf
chmod 644 /etc/qf-seguridad.conf

cat > /etc/systemd/system/qf-seguridad.service <<UNIDAD
[Unit]
Description=Revision de seguridad semanal QF (avisa por Telegram)
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=$DESTINO/vigilancia_semanal.sh semanal
Nice=15
IOSchedulingClass=idle
TimeoutStartSec=1h
UNIDAD

cat > /etc/systemd/system/qf-seguridad.timer <<'UNIDAD'
[Unit]
Description=Revision de seguridad QF, lunes 8:10 hora de Ecuador

[Timer]
OnCalendar=Mon *-*-* 08:10:00 America/Guayaquil
Persistent=true

[Install]
WantedBy=timers.target
UNIDAD

systemctl daemon-reload
systemctl enable --now qf-seguridad.timer
echo "Instalada. Próxima revisión:"
systemctl list-timers qf-seguridad.timer --no-pager
