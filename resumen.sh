#!/usr/bin/env bash
# Resumen corto de seguridad (solo lectura). Uso: bash resumen.sh
S(){ if [ "$(id -u)" = 0 ]; then "$@"; elif sudo -n true 2>/dev/null; then sudo "$@"; else "$@"; fi; }
echo "## $(hostname -s) | $(. /etc/os-release; echo $VERSION_ID) | kernel $(uname -r) | up $(uptime -p | cut -c4-)"
echo "reboot: $([ -f /var/run/reboot-required ] && echo SI || echo no) | upd: $(apt list --upgradable 2>/dev/null | grep -vc '^Listing') sec: $(apt list --upgradable 2>/dev/null | grep -c -- '-security') | unattended: $(dpkg -l unattended-upgrades 2>/dev/null | grep -q ^ii && grep -h 'Unattended-Upgrade "' /etc/apt/apt.conf.d/20auto-upgrades 2>/dev/null | grep -o '"[0-9]"' || echo NO)"
echo "ssh: $(S sshd -T 2>/dev/null | awk '/^(port|permitrootlogin|passwordauthentication|maxauthtries|x11forwarding) /{printf "%s:%s ",$1,$2}')"
echo "keys: $(for d in /root /home/*; do k=$d/.ssh/authorized_keys; S test -f $k && printf '%s[%s] ' "${d##*/}" "$(S awk '!/^\s*(#|$)/{print $NF}' $k | tr '\n' ',' )"; done)"
echo "uid0: $(awk -F: '$3==0{printf $1" "}' /etc/passwd) | shells: $(awk -F: '$7 !~ /(nologin|false|sync|halt|shutdown)$/{printf $1" "}' /etc/passwd)"
echo "nopasswd: $(S grep -rhs NOPASSWD /etc/sudoers /etc/sudoers.d/ | grep -v '^\s*#' | awk '{print $1}' | sort -u | tr '\n' ' ')"
echo "ufw: $(S ufw status 2>/dev/null | head -1 | cut -d' ' -f2) | INPUT policy: $(S iptables -S INPUT 2>/dev/null | head -1 | cut -d' ' -f3) rules: $(S iptables -S 2>/dev/null | wc -l) | hestia-fw: $([ -d /usr/local/hestia ] && S /usr/local/hestia/bin/v-list-firewall plain 2>/dev/null | wc -l || echo -)"
if command -v fail2ban-client >/dev/null; then J=$(S fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:\s*//p' | tr -d ' ' | tr ',' ' '); echo -n "f2b: $(systemctl is-active fail2ban) jails:"; for j in $J; do echo -n " $j($(S fail2ban-client status $j 2>/dev/null | awk -F: '/Currently banned/{gsub(/ /,"",$2);print $2}')/$(S fail2ban-client get $j bantime 2>/dev/null))"; done; echo; else echo "f2b: NO INSTALADO"; fi
if [ -f /var/log/auth.log ]; then A(){ S cat /var/log/auth.log /var/log/auth.log.1 2>/dev/null; }; else A(){ S journalctl -q --since '7 days ago' -t sshd -t sshd-session -o cat 2>/dev/null; }; fi
echo "sshfail: $(A | grep -cE 'Failed password|Invalid user') | top: $(A | grep -oE '(Failed password|Invalid user).* from [0-9a-f.:]+' | grep -oE '[0-9a-f.:]+$' | sort | uniq -c | sort -rn | head -5 | awk '{printf "%s(%s) ",$2,$1}')"
echo "accepted: $(A | grep -E 'Accepted (password|publickey)' | sed -E 's/.*Accepted ([a-z]+) for ([^ ]+) from ([^ ]+).*/\1 \2 \3/' | sort | uniq -c | sort -rn | head -10 | awk '{printf "%s/%s/%s(%s) ",$2,$3,$4,$1}')"
echo "pwlogins: $(A | grep -c 'Accepted password')"
echo "public: $(S ss -tulpnH 2>/dev/null | awk '$5 ~ /^(0\.0\.0\.0|\*|\[::\]):/ {split($5,a,":"); p=a[length(a)]; n=$7; sub(/.*\(\("/,"",n); sub(/".*/,"",n); print $1"/"p":"n}' | sort -u -t/ -k2n | tr '\n' ' ')"
command -v docker >/dev/null && echo "docker0000: $(S docker ps --format '{{.Names}} {{.Ports}}' 2>/dev/null | grep -E '0\.0\.0\.0:|:::' | sed -E 's/->[^,]*//g; s/0\.0\.0\.0://g; s/\[::\]://g; s/:::/ /g' | tr '\n' ' ')"
command -v docker >/dev/null && echo "dockerpriv: $(for c in $(S docker ps -q 2>/dev/null); do S docker inspect --format '{{.Name}} {{.HostConfig.Privileged}} {{.HostConfig.NetworkMode}}' $c 2>/dev/null; done | awk '$2=="true"||$3=="host"{printf $1"("$2","$3") "}')"
echo "tmpexec: $(S find /tmp /var/tmp /dev/shm -maxdepth 2 -type f -perm -u+x 2>/dev/null | head -8 | tr '\n' ' ')"
echo "webscan: $(for L in /var/log/nginx/access.log /var/log/apache2/access.log; do S test -f $L && S grep -cEi 'wp-login|xmlrpc|\.env|phpmyadmin|/\.git' $L; done | tr '\n' ' ')"
[ -d /usr/local/hestia ] && echo "hestia: $(grep -E '^(VERSION|BACKEND_PORT)' /usr/local/hestia/conf/hestia.conf | tr '\n' ' ')"
exit 0
