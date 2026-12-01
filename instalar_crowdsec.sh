#!/bin/bash
# =====================================================================
#  Instala CrowdSec + bloqueador de firewall (iptables) en un VPS Ubuntu.
#  CrowdSec bloquea por adelantado IPs que atacan a otros servidores del mundo.
#  ANTES: crear la lista blanca en /etc/crowdsec/parsers/s02-enrich/qf-lista-blanca.yaml
#         (tus IPs; NO va en este repo porque es público). Sin ella, no instala.
#  Uso:  sudo bash instalar_crowdsec.sh
#  Deshacer: sudo apt-get purge -y crowdsec crowdsec-firewall-bouncer-iptables
# =====================================================================
export DEBIAN_FRONTEND=noninteractive
[ "$(id -u)" -eq 0 ] || { echo "Ejecute con sudo"; exit 1; }
LB=/etc/crowdsec/parsers/s02-enrich/qf-lista-blanca.yaml
[ -s "$LB" ] || { echo "ERROR: falta la lista blanca $LB. No se instaló nada."; exit 1; }

echo "== 1. Repositorio oficial de CrowdSec"
curl -fsSL https://install.crowdsec.net | sh || { echo "ERROR: no se pudo agregar el repositorio"; exit 1; }

echo "== 2. Instalar CrowdSec y el bloqueador"
apt-get install -y -q crowdsec || { echo "ERROR instalando crowdsec"; exit 1; }
apt-get install -y -q crowdsec-firewall-bouncer-iptables || { echo "ERROR instalando el bloqueador"; exit 1; }

echo "== 3. Colecciones según lo que tenga el servidor"
cscli collections install crowdsecurity/linux crowdsecurity/sshd
[ -d /var/log/nginx ] && cscli collections install crowdsecurity/nginx
command -v dovecot >/dev/null && cscli collections install crowdsecurity/dovecot

echo "== 4. Reiniciar y comprobar"
systemctl restart crowdsec; sleep 5
systemctl restart crowdsec-firewall-bouncer; sleep 3
echo "crowdsec: $(systemctl is-active crowdsec) | bloqueador: $(systemctl is-active crowdsec-firewall-bouncer)"
cscli parsers list 2>/dev/null | grep -q qf/lista-blanca && echo "lista blanca: cargada"
echo INSTALACION_TERMINADA
