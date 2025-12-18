# SimpleX Server Setup for safty.link

Автоматическая установка серверов SimpleX (SMP + XFTP + TURN/STUN) через Docker на Ubuntu 24.04.

## Требования

- Ubuntu 24.04 LTS
- Root доступ
- Минимум 2GB RAM
- Минимум 20GB диска (+ место для файлов XFTP)

## DNS настройка (ВАЖНО - сделать ДО установки!)

Создайте A-записи DNS, указывающие на IP вашего сервера:

```
smp.safty.link   -> <IP_СЕРВЕРА>
xftp.safty.link  -> <IP_СЕРВЕРА>
turn.safty.link  -> <IP_СЕРВЕРА>
```

## Установка

### 1. Клонировать репозиторий

```bash
ssh aiserver

cd /tmp
git clone https://github.com/Sergeilipiev/simplex-chat.git
cd simplex-chat/simplex-server-setup
```

### 2. Запустить установку

```bash
chmod +x install.sh
sudo ./install.sh
```

Скрипт автоматически:
- Установит Docker
- Настроит firewall
- Создаст конфигурации для всех сервисов
- Получит SSL сертификаты (если DNS настроен)
- Запустит все сервисы

## Порты

| Сервис | Порт | Протокол |
|--------|------|----------|
| SMP Server | 15223 | TCP |
| SMP WebSocket | 18443 | TCP |
| XFTP Server | 18444 | TCP |
| TURN/STUN | 15349 | TCP/UDP |
| TURN Alt | 18445 | TCP/UDP |
| TURN Relay | 40000-50000 | TCP/UDP |

## Управление серверами

После установки все скрипты находятся в `/opt/simplex/`:

```bash
# Запустить серверы
/opt/simplex/start.sh

# Остановить серверы
/opt/simplex/stop.sh

# Перезапустить
/opt/simplex/restart.sh

# Статус и логи
/opt/simplex/status.sh

# Логи в реальном времени
/opt/simplex/logs.sh

# Получить адреса серверов для клиентов
/opt/simplex/get-addresses.sh

# Обновить до последней версии
/opt/simplex/update.sh
```

## Настройка клиентов SimpleX

После запуска серверов выполните:

```bash
/opt/simplex/get-addresses.sh
```

Вы получите адреса вида:

```
SMP: smp://FINGERPRINT:PASSWORD@smp.safty.link:15223
XFTP: xftp://FINGERPRINT:PASSWORD@xftp.safty.link:18444
STUN: stun:turn.safty.link:15349
TURN: turn:simplexuser:PASSWORD@turn.safty.link:15349
```

### В приложении SimpleX Chat:

1. **SMP Server:** Settings → Network & Servers → SMP servers → Add server
2. **XFTP Server:** Settings → Network & Servers → XFTP servers → Add server
3. **WebRTC (Calls):** Settings → Network & Servers → WebRTC ICE servers → Configure ICE servers

## Файлы и директории

```
/opt/simplex/
├── docker-compose.yml      # Docker конфигурация
├── .env                    # Переменные окружения
├── CREDENTIALS.txt         # Пароли (ХРАНИТЬ БЕЗОПАСНО!)
├── smp/
│   ├── config/            # SMP конфигурация
│   └── logs/              # SMP логи
├── xftp/
│   ├── config/            # XFTP конфигурация
│   ├── logs/              # XFTP логи
│   └── files/             # Загруженные файлы
└── coturn/
    ├── config/            # TURN конфигурация
    └── certs/             # SSL сертификаты для TURN
```

## Безопасность

- Файл `CREDENTIALS.txt` содержит все пароли - храните его безопасно
- Регулярно обновляйте серверы: `/opt/simplex/update.sh`
- SSL сертификаты обновляются автоматически (cron каждое воскресенье)

## Troubleshooting

### Проверить статус контейнеров

```bash
docker compose -f /opt/simplex/docker-compose.yml ps
```

### Посмотреть логи конкретного сервиса

```bash
# SMP
docker compose -f /opt/simplex/docker-compose.yml logs -f smp-server

# XFTP
docker compose -f /opt/simplex/docker-compose.yml logs -f xftp-server

# TURN
docker compose -f /opt/simplex/docker-compose.yml logs -f coturn
```

### Проверить порты

```bash
ss -tlnp | grep -E '15223|18443|18444|15349'
```

### Тест TURN/STUN

Используйте https://icetest.info/ для проверки работы TURN сервера.

## Обновление SSL сертификатов вручную

```bash
certbot renew
/opt/simplex/renew-certs.sh
```
