#!/usr/bin/env bash
# Prueba vigilancia_semanal.sh en un servidor de mentira (carpeta temporal) con un
# Telegram de mentira. No toca el sistema real.   Uso: sudo bash pruebas/probar_vigilancia.sh
set -u
AQUI="$(cd "$(dirname "$0")/.." && pwd)"
S="$(mktemp -d)"; R="$S/raiz"; FALLAS=0; PUERTO=18099
trap 'kill "${PID:-0}" 2>/dev/null; rm -rf "$S"' EXIT
bien() { if eval "$2"; then echo "  ok     $1"; else echo "  FALLA  $1"; FALLAS=$((FALLAS+1)); fi; }

cat > "$S/telegram.py" <<'PY'
import http.server, os, sys, urllib.parse
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        c = urllib.parse.parse_qs(self.rfile.read(int(self.headers['Content-Length'])).decode())
        ok = not os.path.exists(d + '/caido') and self.path == '/bot123:PRUEBA/sendMessage' and c['chat_id'] == ['42']
        if ok: open(d + '/recibido', 'w').write(c['text'][0])
        self.send_response(200 if ok else 500); self.end_headers()
        self.wfile.write(b'{"ok":true}' if ok else b'{"ok":false}')
    def log_message(self, *a): pass
http.server.HTTPServer(('127.0.0.1', int(sys.argv[2])), H).serve_forever()
PY
python3 "$S/telegram.py" "$S" "$PUERTO" & PID=$!
sleep 1

W="$R/var/www"
mkdir -p "$R"/etc/{sudoers.d,cron.d,ssh,systemd/system,qf-monitor} "$R"/root/.ssh "$R"/{tmp,var/tmp,dev/shm} "$W"/{sitio,suelto} "$R/var/spool/cron/crontabs" "$R/var/run"
printf 'root:x:0:0::/root:/bin/bash\nnobody:x:65534:65534::/:/usr/sbin/nologin\n' > "$R/etc/passwd"
printf 'root:!:1::::::\n' > "$R/etc/shadow"
printf 'sudo:x:27:\ndocker:x:99:\n' > "$R/etc/group"
printf 'PermitRootLogin no\nPasswordAuthentication no\nMatch User copia\n  AuthorizedKeysFile /etc/ssh/llaves/%%u\n' > "$R/etc/ssh/sshd_config"
printf 'TOKEN="123:PRUEBA"\nCHAT_ID="42"\n' > "$R/etc/qf-monitor/telegram.conf"
echo 'NOMBRE="Servidor de prueba"' > "$R/etc/qf-seguridad.conf"
ssh-keygen -q -t ed25519 -N '' -C llave-uno -f "$S/k1"; ssh-keygen -q -t ed25519 -N '' -C llave-dos -f "$S/k2"
cp "$S/k1.pub" "$R/root/.ssh/authorized_keys"
echo '<?php echo 1;' | tee "$W/sitio/index.php" > "$W/suelto/index.php"
git -C "$W/sitio" init -q; git -C "$W/sitio" add .
git -C "$W/sitio" -c user.name=x -c user.email=x@x commit -qm x

correr() { rm -f "$S/recibido"; QFS_RAIZ="$R" QFS_API="http://127.0.0.1:$PUERTO" QFS_ESPERA=0 bash "$AQUI/vigilancia_semanal.sh" "$1" > "$S/salida" 2>&1; COD=$?; M="$(cat "$S/recibido" 2>/dev/null)"; }
tiene() { [[ "$M" == *"$1"* ]]; }

echo "1. Primera vez"; correr semanal
bien "llega el mensaje y termina bien" '[ $COD = 0 ] && tiene "Servidor de prueba" && tiene "Primera revisión"'
bien "guarda la foto" '[ -s "$R/var/lib/qf-seguridad/foto" ]'
echo "2. Sin cambios"; correr semanal
bien "dice todo bien" 'tiene "✅ Todo bien, sin novedades"'
echo "3. Actualización normal por git: no debe hacer ruido"
echo '<?php echo 2;' > "$W/sitio/nuevo_de_git.php"; git -C "$W/sitio" add .
correr semanal; bien "no avisa" 'tiene "✅ Todo bien"'
echo "4. Intruso"
echo 'malo:x:1001:1001::/home/malo:/bin/bash' >> "$R/etc/passwd"
sed -i 's/^sudo:x:27:/sudo:x:27:malo/' "$R/etc/group"
cat "$S/k2.pub" >> "$R/root/.ssh/authorized_keys"
echo 'malo ALL=(ALL) NOPASSWD: ALL' > "$R/etc/sudoers.d/malo"
echo '* * * * * root /usr/bin/algo' > "$R/etc/cron.d/algo"
printf '[Service]\nExecStart=/usr/bin/algo\n' > "$R/etc/systemd/system/algo.service"
echo '<?php echo 3;' > "$W/sitio/colado.php"
echo '<?php eval(base64_decode($_POST["x"]));' > "$W/suelto/shell.php"
touch "$S/caido"; correr semanal
bien "si Telegram está caído, falla y no pierde los cambios" '[ $COD != 0 ]'
rm "$S/caido"; correr ver
bien "modo ver no manda nada" '[ -z "$M" ] && grep -q "usuario: malo" "$S/salida"'
correr semanal
bien "marca crítico" 'tiene "🔴 Hay algo crítico"'
for t in "usuario: malo" "administrador: malo (grupo sudo)" "llave-dos" "/etc/sudoers.d/malo" "/etc/cron.d/algo" "algo.service" "sitio/colado.php" "suelto/shell.php" "WEBSHELL"; do bien "avisa: $t" 'tiene "$t"'; done
bien "no repite la llave conocida" '! tiene "llave-uno"'
bien "no muestra el token" '! grep -rq "123:PRUEBA" "$S/salida" "$R/var/lib/qf-seguridad"'
echo "5. Semana siguiente: lo ya avisado no se repite"; correr semanal
bien "sin novedades, pero cuenta el crítico conocido" 'tiene "✅ Todo bien" && ! tiene "En total: 0 críticos"'
echo "6. Segundo webshell con uno ya conocido"
echo '<?php system($_GET["c"]);' > "$W/suelto/otro.php"; correr semanal
bien "avisa solo del nuevo" 'tiene "otro.php" && ! tiene "shell.php"'
echo "7. Quitar una llave y cambiar restricciones de otra"
sed 's/^/from="10.0.0.1" /' "$S/k1.pub" > "$R/root/.ssh/authorized_keys"; correr semanal
bien "avisa las dos cosas" 'tiene "ya no está llave SSH: root" && tiene "cambió llave SSH: root"'
echo "8. Muchos PHP sueltos"
for i in $(seq 1 40); do echo '<?php' > "$W/suelto/ñandú_$i.php"; done
echo 'otro:x:1002:1002::/home/otro:/bin/bash' >> "$R/etc/passwd"; correr semanal
bien "corta la lista y no tapa el usuario nuevo" 'tiene "… y 31 más" && tiene "usuario: otro"'
echo "9. Dar algo por conocido"
echo 'amigo:x:1003:1003::/home/amigo:/bin/bash' >> "$R/etc/passwd"; correr aceptar
bien "aceptar no manda nada" '[ $COD = 0 ] && [ -z "$M" ]'
touch "$R/var/run/reboot-required"; correr semanal
bien "después no lo repite, y recuerda el reinicio" '! tiene "amigo" && tiene "Falta reiniciar"'
echo "10. Llave en la carpeta aparte de sshd, y cambio en la configuración de SSH"
mkdir -p "$R/etc/ssh/llaves"; cp "$S/k2.pub" "$R/etc/ssh/llaves/copia"; echo '# x' >> "$R/etc/ssh/sshd_config"; correr semanal
bien "avisa las dos cosas" 'tiene "llave SSH: /etc/ssh/llaves/copia" && tiene "cambió configuración SSH"'
echo; [ "$FALLAS" = 0 ] && echo "TODO BIEN" || { echo "$FALLAS FALLAS. Último mensaje:"; echo "$M"; cat "$S/salida"; exit 1; }
