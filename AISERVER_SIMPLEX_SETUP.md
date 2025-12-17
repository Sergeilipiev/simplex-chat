# SimpleX Server Installation Guide for aiserver

Полное руководство по установке SimpleX серверов на нестандартные порты.

## Содержание

- [Требования](#требования)
- [1. SMP Server (Messaging)](#1-smp-server-messaging)
- [2. XFTP Server (File Transfer)](#2-xftp-server-file-transfer)
- [3. TURN/STUN Server (WebRTC Calls)](#3-turnstun-server-webrtc-calls)
- [4. Конфигурация клиентов](#4-конфигурация-клиентов)

---

## Требования

- Ubuntu 20.04+ или Debian
- Доменные имена с DNS записями (или IP адрес)
- Root доступ к серверу

## Нестандартные порты (рекомендуемые)

| Сервис | Стандартный порт | Нестандартный порт |
|--------|------------------|---------------------|
| SMP Server | 5223 | **15223** |
| SMP WebSockets | 443 | **18443** |
| SMP Control | 5224 | **15224** |
| XFTP Server | 443 | **18444** |
| XFTP Control | 5224 | **15225** |
| TURN/STUN TLS | 5349 | **15349** |
| TURN/STUN Alt | 443 | **18445** |
| TURN Relay | 49152-65535 | **40000-50000** |

---

## 1. SMP Server (Messaging)

### 1.1 Установка бинарников

```bash
# Подключиться к серверу
ssh aiserver

# Скачать и установить smp-server
curl -L https://github.com/simplex-chat/simplexmq/releases/latest/download/smp-server-ubuntu-20_04-x86-64 -o /usr/local/bin/smp-server
chmod +x /usr/local/bin/smp-server

# Проверить версию
smp-server --version
```

### 1.2 Создание пользователя и директорий

```bash
# Создать пользователя
useradd -m smp

# Создать директории
mkdir -p /var/opt/simplex /etc/opt/simplex
chown smp:smp /var/opt/simplex /etc/opt/simplex
```

### 1.3 Инициализация сервера

```bash
# Замените YOUR_DOMAIN на ваш домен или IP
# Замените YOUR_PASSWORD на ваш пароль (или используйте --no-password)
su smp -c "smp-server init -y -l \
    --fqdn=smp.YOUR_DOMAIN \
    --password YOUR_PASSWORD \
    --control-port"
```

### 1.4 Настройка нестандартных портов

Отредактируйте `/etc/opt/simplex/smp-server.ini`:

```bash
vim /etc/opt/simplex/smp-server.ini
```

```ini
[STORE_LOG]
enable: on
restore_messages: on
expire_messages_days: 21
expire_ntfs_hours: 24
log_stats: on

[AUTH]
new_queues: on
# Установите пароль для создания очередей
create_password: YOUR_SECURE_PASSWORD
# Пароли для control port
control_port_admin_password: ADMIN_PASSWORD_HERE
control_port_user_password: USER_PASSWORD_HERE

[TRANSPORT]
host: smp.YOUR_DOMAIN
# НЕСТАНДАРТНЫЕ ПОРТЫ
port: 15223,18443
log_tls_errors: off
websockets: off
# Control port на нестандартном порту
control_port: 15224

[PROXY]
# socks_proxy: 127.0.0.1:9050

[INACTIVE_CLIENTS]
disconnect: off

[WEB]
static_path: /var/opt/simplex/www
# Если нужна веб-страница (опционально)
# https: 18443
# cert: /etc/opt/simplex/web.crt
# key: /etc/opt/simplex/web.key

[INFORMATION]
source_code: https://github.com/simplex-chat/simplexmq
server_country: RU
operator: Your Company Name
operator_country: RU
admin_email: admin@YOUR_DOMAIN
```

### 1.5 Создание systemd сервиса

```bash
cat > /etc/systemd/system/smp-server.service << 'EOF'
[Unit]
Description=SMP server systemd service

[Service]
User=smp
Group=smp
Type=simple
ExecStart=/usr/local/bin/smp-server start +RTS -N -RTS
ExecStopPost=/usr/bin/env sh -c '[ -e "/var/opt/simplex/smp-server-store.log" ] && cp "/var/opt/simplex/smp-server-store.log" "/var/opt/simplex/smp-server-store.log.bak"'
LimitNOFILE=65535
KillSignal=SIGINT
TimeoutStopSec=infinity
AmbientCapabilities=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
```

### 1.6 Настройка firewall

```bash
# UFW
ufw allow 15223/tcp
ufw allow 18443/tcp
ufw allow 15224/tcp

# или iptables
iptables -A INPUT -p tcp --dport 15223 -j ACCEPT
iptables -A INPUT -p tcp --dport 18443 -j ACCEPT
iptables -A INPUT -p tcp --dport 15224 -j ACCEPT
```

### 1.7 Запуск сервера

```bash
systemctl enable smp-server
systemctl start smp-server
systemctl status smp-server

# Проверить логи
journalctl -fu smp-server
```

### 1.8 Получение адреса сервера

```bash
# Получить fingerprint
cat /etc/opt/simplex/fingerprint

# Адрес сервера будет вида:
# smp://FINGERPRINT:PASSWORD@smp.YOUR_DOMAIN:15223
```

---

## 2. XFTP Server (File Transfer)

### 2.1 Установка бинарников

```bash
curl -L https://github.com/simplex-chat/simplexmq/releases/latest/download/xftp-server-ubuntu-20_04-x86-64 -o /usr/local/bin/xftp-server
chmod +x /usr/local/bin/xftp-server
```

### 2.2 Создание пользователя и директорий

```bash
useradd -m xftp
mkdir -p /var/opt/simplex-xftp /etc/opt/simplex-xftp /srv/xftp
chown xftp:xftp /var/opt/simplex-xftp /etc/opt/simplex-xftp /srv/xftp
```

### 2.3 Инициализация сервера

```bash
# Инициализация с квотой 100GB
su xftp -c "xftp-server init -l \
    --fqdn=xftp.YOUR_DOMAIN \
    -q '100gb' \
    -p /srv/xftp/"
```

### 2.4 Настройка нестандартных портов

Отредактируйте `/etc/opt/simplex-xftp/file-server.ini`:

```bash
vim /etc/opt/simplex-xftp/file-server.ini
```

```ini
[STORE_LOG]
enable: on
log_stats: on

[AUTH]
new_files: on
# Пароль для загрузки файлов
create_password: YOUR_XFTP_PASSWORD
control_port_admin_password: ADMIN_PASSWORD_HERE
control_port_user_password: USER_PASSWORD_HERE

[TRANSPORT]
host: xftp.YOUR_DOMAIN
# НЕСТАНДАРТНЫЙ ПОРТ
port: 18444
log_tls_errors: off
# Control port на нестандартном порту
control_port: 15225

[STORE]
quota: 100gb
path: /srv/xftp
```

### 2.5 Создание systemd сервиса

```bash
cat > /etc/systemd/system/xftp-server.service << 'EOF'
[Unit]
Description=XFTP server systemd service

[Service]
User=xftp
Group=xftp
Type=simple
ExecStart=/usr/local/bin/xftp-server start +RTS -N -RTS
ExecStopPost=/usr/bin/env sh -c '[ -e "/var/opt/simplex-xftp/file-server-store.log" ] && cp "/var/opt/simplex-xftp/file-server-store.log" "/var/opt/simplex-xftp/file-server-store.log.$(date +%%FT%%T)"'
LimitNOFILE=65535
KillSignal=SIGINT
TimeoutStopSec=infinity
AmbientCapabilities=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
```

### 2.6 Настройка firewall

```bash
ufw allow 18444/tcp
ufw allow 15225/tcp
```

### 2.7 Запуск сервера

```bash
systemctl enable xftp-server
systemctl start xftp-server
systemctl status xftp-server

# Адрес сервера:
cat /etc/opt/simplex-xftp/fingerprint
# xftp://FINGERPRINT:PASSWORD@xftp.YOUR_DOMAIN:18444
```

---

## 3. TURN/STUN Server (WebRTC Calls)

### 3.1 Установка coturn

```bash
apt update && apt install -y coturn
```

### 3.2 Включение сервиса

```bash
sed -i '/TURNSERVER_ENABLED/s/^#//g' /etc/default/coturn
```

### 3.3 Получение SSL сертификатов

```bash
# С Let's Encrypt (certbot должен быть установлен)
apt install certbot
certbot certonly --standalone -d turn.YOUR_DOMAIN

# Скопировать сертификаты для coturn
mkdir -p /var/lib/turn
cp /etc/letsencrypt/live/turn.YOUR_DOMAIN/fullchain.pem /var/lib/turn/cert.pem
cp /etc/letsencrypt/live/turn.YOUR_DOMAIN/privkey.pem /var/lib/turn/key.pem
chown turnserver:turnserver /var/lib/turn/*.pem
chmod 600 /var/lib/turn/*.pem
```

### 3.4 Конфигурация coturn с нестандартными портами

```bash
vim /etc/turnserver.conf
```

```ini
# Прослушивание нестандартных портов
listening-port=15349
alt-listening-port=15350
# TLS порты
tls-listening-port=15349
alt-tls-listening-port=18445

# Ограничение диапазона relay портов
min-port=40000
max-port=50000

# Fingerprints
fingerprint

# Long-term credentials
lt-cred-mech

# Пользователь и пароль для TURN (замените!)
user=simplexuser:YOUR_TURN_PASSWORD

# Домен
server-name=turn.YOUR_DOMAIN
realm=turn.YOUR_DOMAIN

# SSL сертификаты
cert=/var/lib/turn/cert.pem
pkey=/var/lib/turn/key.pem

# DH параметры
dh2066

# Логирование
syslog
verbose

# Пользователь для процесса
proc-user=turnserver
proc-group=turnserver

# Отключить слабые протоколы
no-tlsv1
no-tlsv1_1

# Если сервер за NAT, укажите внешний IP
# external-ip=EXTERNAL_IP/INTERNAL_IP

# Отключить multicast peers
no-multicast-peers

# Разрешить loopback peers (для тестирования)
# no-loopback-peers
```

### 3.5 Настройка firewall

```bash
# UFW
ufw allow 15349/tcp
ufw allow 15349/udp
ufw allow 15350/tcp
ufw allow 15350/udp
ufw allow 18445/tcp
ufw allow 18445/udp
ufw allow 40000:50000/tcp
ufw allow 40000:50000/udp
```

### 3.6 Запуск coturn

```bash
systemctl enable coturn
systemctl start coturn
systemctl status coturn

# Проверить логи
journalctl -fu coturn
```

### 3.7 Тестирование STUN/TURN

Используйте сайт https://icetest.info/ для проверки:
- STUN: `stun:turn.YOUR_DOMAIN:15349`
- TURN: `turn:turn.YOUR_DOMAIN:15349` с логином/паролем

---

## 4. Конфигурация клиентов

### 4.1 SMP сервер в приложении SimpleX

1. Откройте **Settings** -> **Network & Servers** -> **SMP servers**
2. Нажмите **+ Add server**
3. Введите адрес:
   ```
   smp://FINGERPRINT:PASSWORD@smp.YOUR_DOMAIN:15223
   ```

### 4.2 XFTP сервер в приложении SimpleX

1. Откройте **Settings** -> **Network & Servers** -> **XFTP servers**
2. Нажмите **+ Add server**
3. Введите адрес:
   ```
   xftp://FINGERPRINT:PASSWORD@xftp.YOUR_DOMAIN:18444
   ```

### 4.3 TURN/STUN сервер в приложении SimpleX

1. Откройте **Settings** -> **Network & Servers** -> **WebRTC ICE servers**
2. Включите **Configure ICE servers**
3. Введите:
   ```
   stun:turn.YOUR_DOMAIN:15349
   turn:simplexuser:YOUR_TURN_PASSWORD@turn.YOUR_DOMAIN:15349
   ```

---

## 5. Полный скрипт установки

Создайте файл `install-simplex.sh`:

```bash
#!/bin/bash
set -e

# ============== НАСТРОЙКИ ==============
DOMAIN="YOUR_DOMAIN"
SMP_PASSWORD="your_smp_password"
XFTP_PASSWORD="your_xftp_password"
TURN_USER="simplexuser"
TURN_PASSWORD="your_turn_password"
XFTP_QUOTA="100gb"

# Нестандартные порты
SMP_PORT=15223
SMP_WS_PORT=18443
SMP_CONTROL_PORT=15224
XFTP_PORT=18444
XFTP_CONTROL_PORT=15225
TURN_PORT=15349
TURN_ALT_PORT=18445
TURN_MIN_PORT=40000
TURN_MAX_PORT=50000
# =======================================

echo "=== Installing SimpleX Servers ==="

# Update system
apt update && apt upgrade -y

# ========== SMP SERVER ==========
echo "=== Installing SMP Server ==="
curl -L https://github.com/simplex-chat/simplexmq/releases/latest/download/smp-server-ubuntu-20_04-x86-64 -o /usr/local/bin/smp-server
chmod +x /usr/local/bin/smp-server

useradd -m smp || true
mkdir -p /var/opt/simplex /etc/opt/simplex
chown smp:smp /var/opt/simplex /etc/opt/simplex

su smp -c "smp-server init -y -l --fqdn=smp.${DOMAIN} --password ${SMP_PASSWORD} --control-port"

# Update config with custom ports
sed -i "s/port: 5223,443/port: ${SMP_PORT},${SMP_WS_PORT}/" /etc/opt/simplex/smp-server.ini
sed -i "s/control_port: 5224/control_port: ${SMP_CONTROL_PORT}/" /etc/opt/simplex/smp-server.ini

# Create systemd service
cat > /etc/systemd/system/smp-server.service << EOF
[Unit]
Description=SMP server systemd service

[Service]
User=smp
Group=smp
Type=simple
ExecStart=/usr/local/bin/smp-server start +RTS -N -RTS
ExecStopPost=/usr/bin/env sh -c '[ -e "/var/opt/simplex/smp-server-store.log" ] && cp "/var/opt/simplex/smp-server-store.log" "/var/opt/simplex/smp-server-store.log.bak"'
LimitNOFILE=65535
KillSignal=SIGINT
TimeoutStopSec=infinity
AmbientCapabilities=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

# ========== XFTP SERVER ==========
echo "=== Installing XFTP Server ==="
curl -L https://github.com/simplex-chat/simplexmq/releases/latest/download/xftp-server-ubuntu-20_04-x86-64 -o /usr/local/bin/xftp-server
chmod +x /usr/local/bin/xftp-server

useradd -m xftp || true
mkdir -p /var/opt/simplex-xftp /etc/opt/simplex-xftp /srv/xftp
chown xftp:xftp /var/opt/simplex-xftp /etc/opt/simplex-xftp /srv/xftp

su xftp -c "xftp-server init -l --fqdn=xftp.${DOMAIN} -q '${XFTP_QUOTA}' -p /srv/xftp/"

# Update config with custom ports
sed -i "s/port: 443/port: ${XFTP_PORT}/" /etc/opt/simplex-xftp/file-server.ini
# Add password
sed -i "s/# create_password:/create_password: ${XFTP_PASSWORD}/" /etc/opt/simplex-xftp/file-server.ini

# Create systemd service
cat > /etc/systemd/system/xftp-server.service << EOF
[Unit]
Description=XFTP server systemd service

[Service]
User=xftp
Group=xftp
Type=simple
ExecStart=/usr/local/bin/xftp-server start +RTS -N -RTS
LimitNOFILE=65535
KillSignal=SIGINT
TimeoutStopSec=infinity
AmbientCapabilities=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF

# ========== COTURN (TURN/STUN) ==========
echo "=== Installing Coturn ==="
apt install -y coturn certbot

sed -i '/TURNSERVER_ENABLED/s/^#//g' /etc/default/coturn

# Get SSL certificate (requires port 80 to be free)
certbot certonly --standalone -d turn.${DOMAIN} --non-interactive --agree-tos --email admin@${DOMAIN} || true

mkdir -p /var/lib/turn
if [ -f /etc/letsencrypt/live/turn.${DOMAIN}/fullchain.pem ]; then
    cp /etc/letsencrypt/live/turn.${DOMAIN}/fullchain.pem /var/lib/turn/cert.pem
    cp /etc/letsencrypt/live/turn.${DOMAIN}/privkey.pem /var/lib/turn/key.pem
    chown turnserver:turnserver /var/lib/turn/*.pem
    chmod 600 /var/lib/turn/*.pem
fi

cat > /etc/turnserver.conf << EOF
listening-port=${TURN_PORT}
tls-listening-port=${TURN_PORT}
alt-tls-listening-port=${TURN_ALT_PORT}
min-port=${TURN_MIN_PORT}
max-port=${TURN_MAX_PORT}
fingerprint
lt-cred-mech
user=${TURN_USER}:${TURN_PASSWORD}
server-name=turn.${DOMAIN}
realm=turn.${DOMAIN}
cert=/var/lib/turn/cert.pem
pkey=/var/lib/turn/key.pem
dh2066
syslog
proc-user=turnserver
proc-group=turnserver
no-tlsv1
no-tlsv1_1
no-multicast-peers
EOF

# ========== FIREWALL ==========
echo "=== Configuring Firewall ==="
ufw allow ${SMP_PORT}/tcp
ufw allow ${SMP_WS_PORT}/tcp
ufw allow ${SMP_CONTROL_PORT}/tcp
ufw allow ${XFTP_PORT}/tcp
ufw allow ${XFTP_CONTROL_PORT}/tcp
ufw allow ${TURN_PORT}/tcp
ufw allow ${TURN_PORT}/udp
ufw allow ${TURN_ALT_PORT}/tcp
ufw allow ${TURN_ALT_PORT}/udp
ufw allow ${TURN_MIN_PORT}:${TURN_MAX_PORT}/tcp
ufw allow ${TURN_MIN_PORT}:${TURN_MAX_PORT}/udp

# ========== START SERVICES ==========
echo "=== Starting Services ==="
systemctl daemon-reload
systemctl enable smp-server xftp-server coturn
systemctl start smp-server xftp-server coturn

# ========== OUTPUT ==========
echo ""
echo "=============================================="
echo "=== SimpleX Servers Installed Successfully ==="
echo "=============================================="
echo ""
echo "SMP Server:"
echo "  Fingerprint: $(cat /etc/opt/simplex/fingerprint)"
echo "  Address: smp://$(cat /etc/opt/simplex/fingerprint):${SMP_PASSWORD}@smp.${DOMAIN}:${SMP_PORT}"
echo ""
echo "XFTP Server:"
echo "  Fingerprint: $(cat /etc/opt/simplex-xftp/fingerprint)"
echo "  Address: xftp://$(cat /etc/opt/simplex-xftp/fingerprint):${XFTP_PASSWORD}@xftp.${DOMAIN}:${XFTP_PORT}"
echo ""
echo "TURN/STUN Server:"
echo "  STUN: stun:turn.${DOMAIN}:${TURN_PORT}"
echo "  TURN: turn:${TURN_USER}:${TURN_PASSWORD}@turn.${DOMAIN}:${TURN_PORT}"
echo ""
echo "=============================================="
```

---

## 6. Проверка работоспособности

### Проверка SMP сервера

```bash
# Статус
systemctl status smp-server

# Логи
journalctl -fu smp-server

# Проверка порта
nc -zv localhost 15223
```

### Проверка XFTP сервера

```bash
systemctl status xftp-server
journalctl -fu xftp-server
nc -zv localhost 18444
```

### Проверка TURN/STUN

```bash
systemctl status coturn
journalctl -fu coturn

# Тест через nc
nc -zv localhost 15349
```

---

## 7. Обновление серверов

```bash
# Остановить сервисы
systemctl stop smp-server xftp-server

# Обновить бинарники
curl -L https://github.com/simplex-chat/simplexmq/releases/latest/download/smp-server-ubuntu-20_04-x86-64 -o /usr/local/bin/smp-server
curl -L https://github.com/simplex-chat/simplexmq/releases/latest/download/xftp-server-ubuntu-20_04-x86-64 -o /usr/local/bin/xftp-server
chmod +x /usr/local/bin/smp-server /usr/local/bin/xftp-server

# Запустить сервисы
systemctl start smp-server xftp-server
```

---

## Sources

- [SimpleX SMP Server Documentation](https://simplex.chat/docs/server.html)
- [SimpleX XFTP Server Documentation](https://simplex.chat/docs/xftp-server.html)
- [SimpleX WebRTC Configuration](https://simplex.chat/docs/webrtc.html)
- [Coturn GitHub](https://github.com/coturn/coturn)
