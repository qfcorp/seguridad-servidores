#!/usr/bin/env bash
# =====================================================================
#  Revisión de seguridad QF  -  SOLO LECTURA
#  No cambia nada: solo mira la configuración y los registros.
#  Uso:  sudo bash revision_ataques.sh
#  Resultado: /root/ataques_<servidor>_<fecha>.txt (o /tmp si no es root)
# =====================================================================

export LC_ALL=C
H=$(hostname -s 2>/dev/null || hostname)
F=$(date +%Y%m%d-%H%M)
if [ "$(id -u)" -eq 0 ]; then DIR=/root; else DIR=/tmp; fi
OUT="$DIR/ataques_${H}_${F}.txt"

hay() { command -v "$1" >/dev/null 2>&1; }
sec() { printf '\n==================== %s ====================\n' "$1"; }
run() { printf '\n$ %s\n' "$*"; timeout 60 bash -c "$*" 2>&1 | head -n "${LIM:-80}"; }

{
echo "AUDITORIA QF  servidor=$H  fecha=$(date -Is)  usuario=$(id -un)"
[ "$(id -u)" -ne 0 ] && echo "AVISO: no se corrió como root; algunas secciones saldrán incompletas. Usa: sudo bash revision_ataques.sh"

sec "1. SISTEMA"
run "grep PRETTY_NAME /etc/os-release; uname -r; uptime"
run "df -h -x tmpfs -x devtmpfs -x overlay -x squashfs"
run "free -h"

sec "2. ACTUALIZACIONES PENDIENTES"
if hay apt; then
  run "apt list --upgradable 2>/dev/null | grep -v '^Listing' | wc -l | sed 's/^/Paquetes por actualizar: /'"
  run "apt list --upgradable 2>/dev/null | grep -i -- '-security' | wc -l | sed 's/^/De seguridad: /'"
  LIM=40 run "apt list --upgradable 2>/dev/null | grep -v '^Listing'"
  run "ls -l --time-style=long-iso /var/lib/apt/periodic/update-success-stamp /var/lib/apt/lists/partial 2>/dev/null | head -3"
  run "[ -f /var/run/reboot-required ] && echo 'REINICIO PENDIENTE' && cat /var/run/reboot-required.pkgs 2>/dev/null || echo 'Sin reinicio pendiente'"
  run "dpkg -l unattended-upgrades 2>/dev/null | grep ^ii || echo 'unattended-upgrades NO instalado'"
  run "cat /etc/apt/apt.conf.d/20auto-upgrades 2>/dev/null"
fi

sec "3. SSH"
if hay sshd; then
  run "sshd -T 2>/dev/null | grep -Ei '^(port|permitrootlogin|passwordauthentication|kbdinteractiveauthentication|pubkeyauthentication|permitemptypasswords|maxauthtries|x11forwarding|allowusers|allowgroups|listenaddress|logingracetime|usepam) '"
  run "grep -rhEi '^\s*(Port|PermitRootLogin|PasswordAuthentication|AllowUsers)' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/ 2>/dev/null"
  run "ssh -V"
else
  echo "sshd no encontrado"
fi
echo
echo "--- Llaves autorizadas (solo cuántas y su tipo/comentario, no la llave) ---"
for d in /root /home/*; do
  k="$d/.ssh/authorized_keys"
  [ -f "$k" ] && echo "$k: $(grep -cvE '^\s*(#|$)' "$k") llaves" && awk '!/^\s*(#|$)/{print "   ", $1, $NF}' "$k" | head -20
done

sec "4. USUARIOS"
run "awk -F: '\$3==0{print \"UID 0:\", \$1}' /etc/passwd"
run "awk -F: '\$7 !~ /(nologin|false|sync|halt|shutdown)\$/ {print \$1, \$3, \$7}' /etc/passwd"
run "getent group sudo admin wheel 2>/dev/null"
run "awk -F: '(\$2==\"\"){print \"SIN CONTRASEÑA:\", \$1}' /etc/shadow 2>/dev/null; echo fin"
LIM=25 run "last -n 20 -a 2>/dev/null"
run "lastb -n 1 >/dev/null 2>&1 && echo \"Intentos fallidos registrados en btmp: \$(lastb 2>/dev/null | grep -vc '^\$')\""

sec "5. PUERTOS ABIERTOS (escuchando)"
LIM=120 run "ss -tulpnH | awk '{print \$1, \$5, \$7}' | sort -u"
echo
echo "--- Escuchando en TODAS las interfaces (0.0.0.0 / [::] / *) ---"
ss -tulpnH 2>/dev/null | awk '$5 ~ /^(0\.0\.0\.0|\*|\[::\]):/ {print $1, $5, $7}' | sort -u

sec "6. FIREWALL"
hay ufw && run "ufw status verbose"
hay iptables && run "iptables -S INPUT | head -40; echo; echo 'Reglas totales iptables:' \$(iptables -S | wc -l)"
hay iptables && run "iptables -S DOCKER-USER 2>/dev/null"
hay nft && run "nft list tables 2>/dev/null"
[ -d /usr/local/hestia ] && run "/usr/local/hestia/bin/v-list-firewall plain 2>/dev/null | head -40"
[ -d /usr/local/hestia ] && run "/usr/local/hestia/bin/v-list-firewall-ban plain 2>/dev/null | wc -l | sed 's/^/IPs baneadas por Hestia: /'"

sec "7. FAIL2BAN"
if hay fail2ban-client; then
  run "systemctl is-active fail2ban"
  run "fail2ban-client status"
  for j in $(fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:\s*//p' | tr ',' ' '); do
    LIM=12 run "fail2ban-client status $j | grep -E 'Currently|Total'"
    run "fail2ban-client get $j bantime; fail2ban-client get $j maxretry; fail2ban-client get $j findtime"
  done
else
  echo "fail2ban NO instalado"
fi
hay crowdsec && run "cscli decisions list 2>/dev/null | head -20"

sec "8. INTENTOS DE INTRUSION (ultimos 7 dias)"
AUTH=""
if [ -f /var/log/auth.log ]; then AUTH="cat /var/log/auth.log /var/log/auth.log.1 2>/dev/null";
else AUTH="journalctl -q --since '7 days ago' -t sshd -t sshd-session -o cat 2>/dev/null"; fi
run "$AUTH | grep -cE 'Failed password|Invalid user|authentication failure' | sed 's/^/Eventos de fallo SSH: /'"
echo "--- Top 15 IPs con fallos SSH ---"
LIM=15 run "$AUTH | grep -oE '(Failed password|Invalid user).* from [0-9a-f.:]+' | grep -oE 'from [0-9a-f.:]+' | sort | uniq -c | sort -rn"
echo "--- Top 15 usuarios intentados ---"
LIM=15 run "$AUTH | grep -oE 'Invalid user [^ ]+' | sort | uniq -c | sort -rn"
echo "--- Logins SSH EXITOSOS (revisa que todos sean tuyos) ---"
LIM=40 run "$AUTH | grep -E 'Accepted (password|publickey)' | sed -E 's/.*Accepted ([a-z]+) for ([^ ]+) from ([^ ]+).*/\\1 \\2 \\3/' | sort | uniq -c | sort -rn"

if [ -d /var/log/exim4 ] || [ -d /var/log/exim ]; then
  echo "--- Correo: fallos de autenticación SMTP/IMAP ---"
  run "grep -hci 'authenticator failed' /var/log/exim4/mainlog /var/log/exim/main.log 2>/dev/null"
  LIM=15 run "grep -hi 'authenticator failed' /var/log/exim4/mainlog /var/log/exim/main.log 2>/dev/null | grep -oE '\\[[0-9.]+\\]' | sort | uniq -c | sort -rn"
  LIM=15 run "grep -hiE 'auth failed|authentication failure' /var/log/dovecot.log /var/log/mail.log 2>/dev/null | grep -oE 'rip=[0-9.]+' | sort | uniq -c | sort -rn"
  run "exim -bpc 2>/dev/null | sed 's/^/Correos en cola: /'"
fi

sec "9. WEB (nginx / apache)"
hay nginx && run "nginx -v; nginx -T 2>/dev/null | grep -E '^\s*(listen|server_name|server_tokens)' | sort | uniq -c | sort -rn | head -40"
hay apache2 && run "apache2 -v"
for L in /var/log/nginx/access.log /var/log/apache2/access.log; do
  [ -f "$L" ] && LIM=15 run "awk '{print \$1}' $L | sort | uniq -c | sort -rn" \
              && LIM=15 run "grep -Ei 'wp-login|xmlrpc|\\.env|phpmyadmin|/\\.git|cgi-bin|shell|eval\\(' $L | awk '{print \$1, \$7}' | sort | uniq -c | sort -rn"
done

sec "10. DOCKER"
if hay docker; then
  run "docker version --format 'Docker {{.Server.Version}}'"
  LIM=60 run "docker ps --format '{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'"
  echo "--- Contenedores con puertos publicados a TODO internet (0.0.0.0) ---"
  echo "    OJO: Docker se salta UFW; estos puertos quedan abiertos aunque UFW diga que no."
  docker ps --format '{{.Names}}\t{{.Ports}}' 2>/dev/null | grep -E '0\.0\.0\.0:|:::' || echo "ninguno"
  run "docker ps --format '{{.Names}}' | xargs -r -n1 docker inspect --format '{{.Name}} privileged={{.HostConfig.Privileged}} red={{.HostConfig.NetworkMode}}' 2>/dev/null | grep -E 'privileged=true|red=host' || echo 'ninguno privilegiado ni en red host'"
  run "ls -l /var/run/docker.sock; ss -tlnH | grep -E ':(2375|2376) ' || echo 'API Docker no expuesta por TCP'"
fi

sec "11. BASES DE DATOS (¿expuestas a internet?)"
run "ss -tlnH | grep -E ':(3306|5432|6379|27017|11211|9200) ' || echo 'ninguna escuchando'"
for c in /etc/mysql/mariadb.conf.d/50-server.cnf /etc/mysql/mysql.conf.d/mysqld.cnf /etc/mysql/my.cnf; do
  [ -f "$c" ] && run "grep -E '^\s*bind-address' $c"
done
run "grep -rhE '^\s*listen_addresses' /etc/postgresql/*/main/postgresql.conf 2>/dev/null"
run "grep -rhE '^\s*host\s' /etc/postgresql/*/main/pg_hba.conf 2>/dev/null | grep -vE '127\.0\.0\.1|::1/128'"

sec "12. PANELES Y SERVICIOS ESPECIALES"
[ -d /usr/local/hestia ] && run "grep -E '^(VERSION|BACKEND_PORT|POLICY_SYSTEM_PROTECTED_ADMIN|ENFORCE_SUBDOMAIN)' /usr/local/hestia/conf/hestia.conf"
run "ss -tlnpH | grep -E ':(18789|8083|8080|8443|9000|10000|2087|3000|5678) ' || echo 'ninguno de los puertos de panel comunes'"
hay tailscale && run "tailscale status 2>/dev/null | head -20"
hay cloudflared && run "systemctl is-active cloudflared; ls /etc/cloudflared 2>/dev/null"
run "systemctl list-units --type=service --state=running --no-legend | awk '{print \$1}'"
hay exportfs && run "exportfs -v 2>/dev/null"

sec "13. TAREAS PROGRAMADAS Y ARCHIVOS SOSPECHOSOS"
run "for u in \$(cut -d: -f1 /etc/passwd); do c=\$(crontab -l -u \$u 2>/dev/null | grep -vE '^\s*(#|$)'); [ -n \"\$c\" ] && echo \"== \$u\" && echo \"\$c\"; done"
run "ls -la /etc/cron.d"
run "find /tmp /var/tmp /dev/shm -maxdepth 2 -type f \\( -perm -u+x -o -name '*.sh' \\) -printf '%TY-%Tm-%Td %u %p\\n' 2>/dev/null | head -30"
run "ps -eo user,pid,%cpu,%mem,cmd --sort=-%cpu | head -12"
run "find /etc /usr/bin /usr/sbin -xdev -type f -mtime -7 -printf '%TY-%Tm-%Td %p\\n' 2>/dev/null | sort | tail -30"

sec "14. KERNEL / RED"
run "sysctl net.ipv4.ip_forward net.ipv4.conf.all.accept_redirects net.ipv4.conf.all.send_redirects net.ipv4.tcp_syncookies net.ipv4.conf.all.rp_filter kernel.randomize_va_space 2>/dev/null"

echo
echo "=== FIN DE LA AUDITORIA ==="
} > "$OUT" 2>&1

chmod 600 "$OUT"
echo
echo "Listo. Informe guardado en: $OUT"
echo "Tamaño: $(wc -l < "$OUT") líneas"
echo "Para verlo:   cat $OUT"
