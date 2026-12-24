# Bloc de notas — Seguridad de servidores QF

Última actualización: 2026-12-23

## Objetivo
Revisar los 5 servidores (correo/HestiaCP, ERP, apps/Tukán, qfcorp, qfai/Tonka), encontrar puertas traseras o configuraciones peligrosas y cerrarlas.

## Fase 1 — Herramienta de auditoría ✅ HECHO (7 nov 2026)
- [x] `auditoria_seguridad.sh`: solo lee, no cambia nada. Revisa 14 áreas:
  usuarios root ocultos, contraseñas vacías, sudo sin clave, SSH, llaves autorizadas,
  puertos abiertos, firewall, fail2ban, cron/timers, servicios, procesos raros,
  rootkits, SUID, webshells PHP, archivos expuestos en la web, secretos, logins, Docker,
  programas de acceso remoto.
- [x] Probado en entorno simulado:
  - Sistema limpio → 0 críticos (se corrigieron 2 falsos positivos: `/bin` vs `/usr/bin` y programas en memoria de Docker).
  - Se plantaron 11 puertas traseras falsas → detectó las 11.
  - Sin sudo → avisa y sale sin romper nada.
  - Si falta el comando `ss` → usa plan B (lee /proc/net/tcp).

## Fase 2 — Correr la auditoría en cada servidor ⏳ EN CURSO (1 dic 2026)
Motivo: muchos escaneos e intentos de intrusión en las últimas semanas.
- [x] Nuevo `revision_ataques.sh` (solo lee): quién ataca y por dónde. Top IPs y usuarios
  intentados en SSH, logins exitosos, jails de fail2ban, fallos de login de correo (Exim/Dovecot),
  escaneos web (wp-login, .env, .git), puertos de Docker abiertos a internet, bases de datos
  expuestas, paneles (HestiaCP, gateway 18789), Tailscale, NFS.
- [x] Probado en entorno simulado (Ubuntu 24.04 con sshd, fail2ban, ufw, nginx y ataques falsos
  en los logs): los dos scripts corren completos sin errores.

| Servidor | auditoria_seguridad.sh | revision_ataques.sh | Críticos | Avisos |
|---|---|---|---|---|
| Correo (HestiaCP) | ✅ | ✅ | 0 | 6 |
| ERP | ✅ | ✅ | 1 | 7 |
| Apps (Tukán) | ✅ | ✅ | 1 (falsa alarma) | 7 |
| qfcorp | ✅ | ✅ | 0 | 7 |
| qfai (Tonka) | ☐ sin sudo | ✅ parcial | | |

- [x] Corrido el 1 dic desde Remoto QF (módulo Varios servidores). Informe priorizado guardado
  FUERA de este repo (es público). Resumen: muchos ataques SSH, sin señales de intrusión;
  lo más urgente es SSH con contraseña y paneles abiertos a internet.
- [x] Revisión del código de Remoto QF: 2 altos, 3 medios (detalle fuera del repo).

## Fase 3 — Arreglos (según resultados) ⏳ EN CURSO (aprobado 1 dic)
Hecho y verificado el 1 dic 2026:
- [x] SSH solo con llaves, root sin contraseña, X11 apagado, MaxAuthTries 3 en correo, ERP, apps y qfcorp
  (archivo `/etc/ssh/sshd_config.d/00-qf-seguridad.conf`; respaldo en `/root/respaldo-qf-20261201`).
  Probado: entrar con contraseña da "Permission denied (publickey)".
- [x] fail2ban: SSH 1 día tras 3 intentos; correo/panel 1 h; reincidentes 7 días en ERP y apps
  (`/etc/fail2ban/jail.d/zz-qf-seguridad.local`, con lista blanca de la oficina, Tailscale y los VPS).
- [x] ERP: puertos de Docker 8080/8081/4443 (Nginx Proxy Manager) cerrados a internet
  (servicio `qf-docker-user`). Sitios siguen abriendo.
- [x] ERP: firewall UFW activo (22, 80, 443 y redes de Docker).
- [x] Correo: panel Hestia 8083 solo desde la oficina y Tailscale.
- [x] Remoto QF: arreglo de permisos con mayúsculas (PR remoto-qf #11), instalación esperando a que no haya terminales abiertas.
- [x] SSH cerrado a internet en correo, ERP y apps: solo oficina, Tailscale y los propios servidores
  (UFW en ERP/apps, firewall de Hestia en correo). Remoto sigue entrando a los 5.
- [x] Hallazgo: robots adivinaron la contraseña de root del ERP (7 y 12 nov, sesiones de 2 s).
  Sin rastros de persistencia. Contraseña de root bloqueada; SSH ya sin contraseñas.
- [x] CrowdSec + bloqueador iptables en los 3 VPS (`instalar_crowdsec.sh`; lista blanca solo en
  cada servidor). En el ERP la API local va en 127.0.0.1:8091 (8080 lo usa Nginx Proxy Manager).
Pendiente:
Pendientes conocidos de antes (el detalle está en las notas del chat, no aquí, porque el repo es público):
- [ ] Rotar el token del bot de alertas y guardarlo en un archivo con permiso 600.
- [x] Revisar y quitar llaves SSH antiguas que ya no se usan. (23 dic)
- [ ] Completar las actualizaciones del sistema pendientes.
- [ ] Mover credenciales del código a variables de entorno.

Arreglos típicos que probablemente salgan:
- [ ] SSH solo con llaves (sin contraseñas) y sin entrar directo como root.
- [ ] fail2ban en los 5 equipos (también jails de correo y nginx).
- [ ] Firewall (UFW) + cerrar puertos de Docker publicados a todo internet.
- [ ] Bases de datos (PostgreSQL/MySQL) escuchando solo en 127.0.0.1.
- [ ] Actualizaciones automáticas de seguridad.
- [ ] Bloquear en nginx archivos `.git`, `.env`, `.sql`, `.bak`.

## Revisión de control — 16 dic 2026 ✅ (correo, ERP, apps)
Hecha con los conectores Tukán (solo lectura). Detalle con IPs en el informe privado, no aquí.
- [x] SSH solo llaves sigue bien en los 3 VPS (sshd -T: sin contraseña, root solo con llave, X11 apagado, MaxAuthTries 3).
- [x] 0 intentos SSH fallidos en 7 días: el cierre de SSH a internet funciona.
- [x] Firewall activo en los 3 (UFW en ERP/apps, Hestia en correo), CrowdSec y fail2ban activos.
- [x] 0 actualizaciones de seguridad pendientes, no hace falta reiniciar.
- [x] Sin usuarios root nuevos, sin ld.so.preload, llaves SSH sin cambios raros. Los archivos nuevos en cron/systemd/sudoers son de programas propios (conector Tukán, switcher SRT, RustDesk, tareas de las apps).
Nuevos pendientes:
- [x] ERP: el panel de Restreamer (puerto 13000) está abierto a internet. Lo usa el Panel QF desde dentro del servidor. **Decisión del 16 dic: se deja abierto.**
- [x] Correo: reglas "casa" del firewall (IP de datos móviles compartida), creadas el 10 dic para entrar a Hestia desde el celular. **Decisión del 16 dic: se dejan.**
- [x] ERP: limpiar reglas viejas de UFW (5000/tcp y Apache Full) que ya no se usan. (23 dic)
- [ ] Apps: CUPS (impresión) y Chromium instalados por snap; si no se usan, quitar CUPS.
- [ ] qfcorp y qfai no se revisaron esta vez (no hay conector); revisar desde Remoto QF.

## Alerta "conexiones altas" ERP — 18 dic 2026 ✅ investigada
- [x] Causa: un escáner (Google Cloud) pidió ~270 rutas tipo .env/phpinfo a las 04:59 (hora servidor). CrowdSec lo bloqueó en el mismo minuto. Las conexiones cerradas (TIME-WAIT) inflaron el conteo de las 05:00.
- [x] Sin fuga: todo 404, salvo crm.tupassec.com que devuelve su página normal para cualquier ruta. No hay archivos .env en /var/www.
- [x] Ajustado `chequeo-salud-servidor.sh` (con permiso, 18 dic): ahora cuenta solo conexiones TCP activas (ESTAB) y avisa desde 500. Respaldo: `chequeo-salud-servidor.sh.bak_20261218`. Probado: normal = 0 avisos; forzado = 1 aviso.

## Fase 4 — Vigilancia automática ✅ EN MARCHA (23 dic 2026)
- [x] Cada lunes 8:10 (hora de Ecuador) corre la auditoría y manda el resumen al bot de Telegram (`vigilancia_semanal.sh`).
- [x] El mismo aviso dice si apareció, cambió o desapareció un usuario, administrador, llave SSH, permiso sudo,
  tarea programada o servicio, y si apareció un PHP que no vino por git.
- [x] Probado en entorno simulado con un intruso de mentira (`pruebas/probar_vigilancia.sh`).
- [x] Instalado en Correo, ERP, Apps y la laptop qfcorp.
- [ ] qfai (Tonka): falta, no hay acceso de administrador ahí.

## Registro de cambios
- 2026-11-07: v1.0 del script creada y probada.
- 2026-12-01: añadido `revision_ataques.sh`, `resumen.sh` y quinto servidor (qfai). Fase 2 terminada (qfai parcial).
- 2026-12-01: Fase 3: SSH solo llaves y cerrado a internet, fail2ban, firewall ERP, CrowdSec en los 3 VPS.
- 2026-12-18: alerta de conexiones altas en ERP = escaneo bloqueado por CrowdSec; falsa alarma del chequeo de salud.
- 2026-12-16: revisión de control de los 3 VPS: protecciones del 1 dic siguen bien; 2 puntos nuevos (Restreamer abierto en ERP, regla "casa" con IP móvil en correo).
- 2026-12-23: vigilancia semanal con aviso por Telegram (Fase 4).
