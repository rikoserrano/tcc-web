#!/bin/bash
# Arranque del servidor de thecubancouple.com en Akamai (va en «User Data» al crear el servidor).
# Lo único que hay que tocar a mano es la línea de la clave de Sender, justo debajo.
SENDER_API_TOKEN="PEGA_AQUI_LA_CLAVE_DE_SENDER"

REPO="https://github.com/rikoserrano/tcc-web.git"
DOMINIO="thecubancouple.com"
CORREO="hola@thecubancouple.com"
WEB=/var/www/thecubancouple

exec > >(tee -a /var/log/tcc-arranque.log) 2>&1
set -x
export DEBIAN_FRONTEND=noninteractive

hostnamectl set-hostname thecubancouple-web
apt-get update
apt-get -y upgrade
apt-get install -y nginx certbot python3-certbot-nginx nodejs git unzip rsync ufw unattended-upgrades dnsutils

ufw allow OpenSSH
ufw allow 'Nginx Full'
ufw --force enable

# Clave de Sender: solo la lee el servicio del formulario
install -d -m 700 /etc/tcc
printf 'SENDER_API_TOKEN=%s\n' "$SENDER_API_TOKEN" > /etc/tcc/sender.env
chmod 600 /etc/tcc/sender.env
unset SENDER_API_TOKEN

id tcc >/dev/null 2>&1 || useradd -r -s /usr/sbin/nologin tcc
install -d -o tcc -g tcc /opt/tcc-api
install -d $WEB

# Servicio del formulario (/api/subscribe)
cat > /etc/systemd/system/tcc-api.service <<'EOF'
[Unit]
Description=thecubancouple.com - formulario de suscripcion
After=network-online.target
[Service]
User=tcc
EnvironmentFile=/etc/tcc/sender.env
ExecStart=/usr/bin/node /opt/tcc-api/server.mjs
Restart=always
RestartSec=3
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
[Install]
WantedBy=multi-user.target
EOF

# Publicador: baja el repositorio y, si cambió web.zip, publica la web
cat > /usr/local/bin/tcc-publicar <<EOF
#!/bin/bash
set -e
exec 9>/run/tcc-publicar.lock; flock -n 9 || exit 0
if [ ! -d /opt/tcc-repo/.git ]; then git clone --depth 1 $REPO /opt/tcc-repo; else git -C /opt/tcc-repo fetch --depth 1 origin && git -C /opt/tcc-repo reset --hard origin/HEAD; fi
NUEVO=\$(sha256sum /opt/tcc-repo/web.zip | cut -d' ' -f1)
[ "\$NUEVO" = "\$(cat /opt/tcc-publicado 2>/dev/null)" ] && exit 0
rm -rf /opt/tcc-nuevo && mkdir -p /opt/tcc-nuevo && unzip -q /opt/tcc-repo/web.zip -d /opt/tcc-nuevo
[ -f /opt/tcc-nuevo/public/index.html ] || { echo "web.zip sin public/index.html"; exit 1; }
rsync -a --delete --exclude _estado.txt /opt/tcc-nuevo/public/ $WEB/
if ! cmp -s /opt/tcc-nuevo/api/server.mjs /opt/tcc-api/server.mjs; then install -o tcc -g tcc -m 644 /opt/tcc-nuevo/api/server.mjs /opt/tcc-api/server.mjs; systemctl restart tcc-api; fi
echo "\$NUEVO" > /opt/tcc-publicado
/usr/local/bin/tcc-estado
EOF
chmod 755 /usr/local/bin/tcc-publicar

# Certificado HTTPS: se pide solo cuando el dominio ya apunta a este servidor
cat > /usr/local/bin/tcc-certificado <<EOF
#!/bin/bash
[ -d /etc/letsencrypt/live/$DOMINIO ] && exit 0
IP=\$(curl -4 -s https://api.ipify.org || hostname -I | awk '{print \$1}')
A=\$(dig +short A $DOMINIO @1.1.1.1 | tail -1)
W=\$(dig +short A www.$DOMINIO @1.1.1.1 | tail -1)
[ "\$A" = "\$IP" ] || exit 0
DOMS="-d $DOMINIO"; [ "\$W" = "\$IP" ] && DOMS="\$DOMS -d www.$DOMINIO"
certbot --nginx \$DOMS --non-interactive --agree-tos -m $CORREO --redirect && systemctl reload nginx
/usr/local/bin/tcc-estado
EOF
chmod 755 /usr/local/bin/tcc-certificado

# Estado público (sin datos privados), para comprobar desde fuera que todo va bien
cat > /usr/local/bin/tcc-estado <<EOF
#!/bin/bash
{
echo "servidor: thecubancouple-web"
echo "actualizado: \$(date -u +%Y-%m-%dT%H:%MZ)"
echo "web publicada: \$(cut -c1-12 /opt/tcc-publicado 2>/dev/null || echo no)"
echo "formulario: \$(systemctl is-active tcc-api)"
echo "clave de sender: \$(grep -q PEGA_AQUI /etc/tcc/sender.env && echo FALTA || echo puesta)"
echo "certificado: \$([ -d /etc/letsencrypt/live/$DOMINIO ] && echo si || echo 'todavia no (espera a que el dominio apunte aqui)')"
} > $WEB/_estado.txt
EOF
chmod 755 /usr/local/bin/tcc-estado

# nginx
cat > /etc/nginx/sites-available/thecubancouple <<'EOF'
__NGINX__
EOF
ln -sf /etc/nginx/sites-available/thecubancouple /etc/nginx/sites-enabled/thecubancouple
rm -f /etc/nginx/sites-enabled/default

# Tareas automáticas: publicar cada 2 minutos y probar el certificado cada 5
cat > /etc/cron.d/tcc <<'EOF'
*/2 * * * * root /usr/local/bin/tcc-publicar >> /var/log/tcc-publicar.log 2>&1
*/5 * * * * root /usr/local/bin/tcc-certificado >> /var/log/tcc-certificado.log 2>&1
17 4 * * * root /usr/local/bin/tcc-estado
EOF

systemctl daemon-reload
systemctl enable tcc-api
/usr/local/bin/tcc-publicar || true
nginx -t && systemctl restart nginx
systemctl restart tcc-api
/usr/local/bin/tcc-estado
echo "ARRANQUE TERMINADO"
