# Auditoría de seguridad de servidores

Script que revisa un servidor Ubuntu buscando puertas traseras y configuraciones peligrosas.
**Solo lee — no cambia, no borra, no instala nada.**

## Cómo usarlo (copiar y pegar en el servidor)

```bash
curl -fsSL https://raw.githubusercontent.com/qfcorp/seguridad-servidores/main/auditoria_seguridad.sh -o /tmp/auditoria.sh && sudo bash /tmp/auditoria.sh
```

- Tarda de 1 a 5 minutos.
- Al final muestra un **RESUMEN** con CRÍTICOS (atender ya) y AVISOS (mejorar).
- El reporte completo queda en `/root/auditoria_<servidor>_<fecha>.txt` (solo root lo puede leer).

Para ver el reporte completo:
```bash
sudo ls /root/auditoria_*
sudo less /root/auditoria_NOMBRE_FECHA.txt
```
(salir con la tecla `q`)

## Segundo script: quién te está atacando

```bash
curl -fsSL https://raw.githubusercontent.com/qfcorp/seguridad-servidores/main/revision_ataques.sh -o /tmp/ataques.sh && sudo bash /tmp/ataques.sh
```

Muestra las IPs que más intentan entrar, los usuarios que prueban, los logins que sí entraron,
fail2ban, ataques al correo y a la web, y puertos o bases de datos abiertos a internet.
Deja el resultado en `/root/ataques_<servidor>_<fecha>.txt`.

## Vigilancia automática: un aviso por Telegram cada lunes

`vigilancia_semanal.sh` corre la auditoría todos los lunes a las 8:10 (hora de Ecuador), compara con la
semana anterior y manda un mensaje corto al bot de Telegram que el servidor ya usa. Avisa si aparece,
cambia o desaparece un usuario, un administrador, una llave SSH, la configuración de SSH, un permiso sudo, una tarea programada
o un servicio, y si aparece un PHP que no vino por git. Lo ya avisado no se repite.

Instalar (cambia `ERP` por el nombre del servidor):
```bash
git clone https://github.com/qfcorp/seguridad-servidores.git /tmp/qf-seg && sudo bash /tmp/qf-seg/instalar_vigilancia.sh "ERP"
```

| Para qué | Comando |
|---|---|
| Ver cómo está ahora, sin mandar nada | `sudo /usr/local/lib/qf-seguridad/vigilancia_semanal.sh ver` |
| Ya revisé lo que muestra `ver`: darlo por conocido | `sudo /usr/local/lib/qf-seguridad/vigilancia_semanal.sh aceptar` |
| Correrla ya y recibir el aviso | `sudo systemctl start qf-seguridad` |
| Ver los reportes completos | `sudo ls /var/lib/qf-seguridad/reportes` |
| Quitarla | `sudo bash /tmp/qf-seg/instalar_vigilancia.sh --quitar` |

El token del bot no está en este repositorio: se lee de `/etc/qf-monitor/telegram.conf` en cada servidor.
Para probar los cambios en un servidor de mentira: `sudo bash pruebas/probar_vigilancia.sh`.

## Qué revisa
1. Sistema y actualizaciones
2. Usuarios root ocultos, contraseñas vacías, sudo sin clave
3. SSH y llaves autorizadas
4. Puertos abiertos a internet (bases de datos expuestas)
5. Firewall y fail2ban
6. Tareas programadas (cron) con patrones de backdoor
7. Servicios instalados a mano
8. Procesos sospechosos (mineros, programas en /tmp)
9. Rootkits y programas del sistema alterados, archivos SUID
10. Webshells PHP, PHP en carpetas de subida, archivos expuestos (.git, .env, .sql)
11. Contraseñas y secretos mal protegidos
12. Inicios de sesión e intentos de ataque
13. Docker (contenedores privilegiados, puertos expuestos)
14. Programas de acceso remoto (AnyDesk, ngrok, etc.)

El plan y lo que falta está en [PLAN.md](PLAN.md).
