# thecubancouple.com

Web de The Cuban Couple, alojada en su propio servidor de Akamai (thecubancouple-web), separado de Grafitto.

- `web.zip`: la web completa (`public/`) y el servicio del formulario (`api/server.mjs`).
- El servidor revisa este repositorio cada 2 minutos y, si `web.zip` cambió, publica la web nueva solo.
- `servidor/arranque.sh`: cómo se montó el servidor (la clave de Sender no está aquí; vive solo en el servidor).
