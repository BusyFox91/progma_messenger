# Архитектура системы (Модель C4): progma_messenger

* **Версия документа:** 1.0
* **Дата создания:** 30.12.2026
* **Статус:** Актуален
* **Связанные документы:** [Паспорт проекта](project_charter.md), [Техническое задание](TECHNICAL_SPECIFICATION.md), [Журнал ограничений и уточнений](assumption_and_clarification.md)

---

## Уровень 1: Контекстная диаграмма (System Context)

Диаграмма описывает взаимодействие системы `progma_messenger` (как единого целого в рамках одного развернутого узла) с внешними акторами и сторонними системами.

```mermaid
%%{init: {'flowchart': {'wrappingWidth': 400, 'nodeSpacing': 40, 'rankSpacing': 50}}}%%
flowchart TB
    Admin["<b>Администратор узла</b><br/>[Персона]<br/>Владелец и оператор<br/>развернутого частного сервера"]   
    Dev["<b>Сторонний разработчик</b><br/>[Персона]<br/>Создает альтернативный UI или Core<br/>по спецификации контрактов"]
    
    System["<b>progma_messenger</b><br/>[Программная система]<br/>Децентрализованный self-hosted мессенджер<br/>со сквозным шифрованием"]
    
    GitHub["<b>GitHub Releases / Registry</b><br/>[Внешняя система]<br/>Публикация подписанных релизов<br/>сервера и клиентского ядра"]
    
    PushGw["<b>Внешний Push-шлюз</b><br/>[Внешняя система, опционально]<br/>W3C Web Push (VAPID) или UnifiedPush/ntfy<br/>для доставки сигналов пробуждения"]
    
    User["<b>Конечный пользователь</b><br/>[Персона]<br/>Участник приватного сервера (семья/друзья),<br/>общается с нескольких устройств (E2EE)"]

    Admin -->|"Генерирует инвайты, сбрасывает доступ,<br/>настраивает конфиг, разворачивает и обновляет контейнеры (CLI / Admin API)"| System
    User -->|"Отправляет зашифрованные сообщения,<br/>файлы и управляет устройствами"| System
    System -.->|"Доставляет входящие сообщения,<br/>системные события и уведомления"| User
    Dev -->|"Реализует совместимые модули<br/>по спецификации контрактов (IPC / API)"| System

    System -->|"Проверяет наличие и подпись<br/>обновлений (HTTPS)"| GitHub
    System -->|"Отправляет пустой сигнал<br/>пробуждения (HTTPS)"| PushGw
    PushGw -.->|"Доставляет системный пуш<br/>на закрытое устройство"| User
```

---

## Уровень 2: Диаграмма контейнеров (Containers)

Диаграмма детализирует внутреннее устройство клиентской и серверной частей, развернутых в рамках одного частного инстанса.

```mermaid
%%{init: {'flowchart': {'wrappingWidth': 400, 'nodeSpacing': 40, 'rankSpacing': 50}}}%%
flowchart TB
    User["<b>Конечный пользователь</b><br/>[Персона]"]
    Admin["<b>Администратор узла</b><br/>[Персона]"]

    subgraph ClientDevice ["Устройство пользователя"]
        UI["<b>Client UI</b><br/>[Контейнер: Flutter / Любой ЯП]<br/>Отображение чатов, ввод данных,<br/>валидация IPC-контрактов"]
        Core["<b>Client Core (Ядро)</b><br/>[Контейнер: Dart AOT / Isolate / WebWorker]<br/>E2EE-шифрование, управление эпохами,<br/>очередь Outbox, проверка обновлений"]
        ClientDB[("<b>Локальная БД Core</b><br/>[SQLCipher / IndexedDB]<br/>Зашифрованная история чатов,<br/>приватные ключи устройств и эпох")]

        UI <-->|"JSON-RPC 2.0 (NDJSON)<br/>stdin/stdout (Desktop) / In-Memory (Mobile)"| Core
        Core <-->|"SQL"| ClientDB
    end

    subgraph ServerHost ["Хост администратора (Docker Compose)"]
        Proxy["<b>Reverse Proxy (Caddy)</b><br/>[Контейнер: Caddy, опционально]<br/>TLS-терминация (HTTPS / Let's Encrypt),<br/>блокировка внешнего доступа к /admin/*"]
        Server["<b>progma-server</b><br/>[Контейнер: Dart AOT / Shelf]<br/>Модульный монолит: маршрутизация,<br/>авторизация, слепая ретрансляция (Blind Relay)"]
        ServerDB[("<b>Серверная БД</b><br/>[SQLite в режиме WAL]<br/>Пользователи, инвайты, устройства,<br/>зашифрованные сообщения (Ciphertext)")]
        MediaFS[("<b>Файловое хранилище</b><br/>[Локальный Volume / ФС]<br/>Зашифрованные медиафайлы (BLOBS)<br/>с автоочисткой по TTL")]

        Proxy -->|"HTTP / WebSocket (внутренняя сеть)"| Server
        Server <-->|"Prepared Statements (SQL)"| ServerDB
        Server <-->|"Потоковая запись / чтение (Streaming)"| MediaFS
    end

    GitHub["<b>GitHub Releases</b><br/>[Внешняя система]"]
    PushGw["<b>Push-шлюз (Web Push / UnifiedPush)</b><br/>[Внешняя система]"]

    User -->|"Взаимодействует с интерфейсом"| UI
    Admin -->|"Локальное управление<br/>(CLI / Admin API на localhost)"| Server
    Admin -.->|"Скачивает подписанные образы<br/>при обновлении (docker pull)"| GitHub
    Admin -.->|"Удаленное управление по HTTPS<br/>(опционально, через Admin API)"| Proxy
    Core <-->|"REST API + WebSocket (HTTPS / WSS)"| Proxy
    Core -->|"Проверка подписанных релизов (HTTPS)"| GitHub
    Server -->|"Отправка пустого Wake-up сигнала"| PushGw
```

---

## Уровень 3: Диаграмма компонентов (Components)

### 3.1. Внутренняя структура сервера (`progma-server` — Модульный монолит)

```mermaid
%%{init: {'flowchart': {'wrappingWidth': 300, 'nodeSpacing': 40, 'rankSpacing': 50}}}%%
flowchart TB
    ClientCore["<b>Client Core</b><br/>[Внешний контейнер]"]
    Proxy["<b>Reverse Proxy (Caddy)</b><br/>[Внешний контейнер, опционально]"]
    Admin["<b>Администратор узла</b><br/>[Персона]"]

    subgraph ServerContainer ["progma-server (Модульный монолит, Dart)"]
        APIGateway["<b>API & WebSocket Router</b><br/>[Компонент: Shelf Router / WS]<br/>Маршрутизация REST/WS, Rate Limiting, проверка токенов сессий и ADMIN_SECRET"]

        ConfigMod["<b>Server Config & Quota Module</b><br/>[Бизнес-модуль]<br/>Управление параметрами конфига, мониторинг диска, контроль квот и уведомления админу"]
        AdminUsersMod["<b>Invites & Users Admin Module</b><br/>[Бизнес-модуль]<br/>Генерация/отзыв инвайтов, сброс доступа, Soft Delete пользователей (30 дней)"]
        AuthMod["<b>Auth & Devices Module</b><br/>[Бизнес-модуль]<br/>Регистрация по инвайтам, управление сессиями, привязка устройств и публичных ключей"]
        GroupMod["<b>Chats & Groups Module</b><br/>[Бизнес-модуль]<br/>Создание личных/групповых чатов, ролевая модель, фиксация смены криптографических эпох"]
        RelayMod["<b>Blind Relay & Sync Module</b><br/>[Бизнес-модуль]<br/>Прием и маршрутизация шифротекста, перешифрование своих пакетов (ReplaceCiphertext), синхронизация"]
        MediaMod["<b>Media Storage Module</b><br/>[Бизнес-модуль]<br/>Потоковая загрузка/выдача файлов, очистка по TTL, координация перезагрузки файлов (Peer-Assisted Fetch)"]
        PushMod["<b>Notification Dispatcher</b><br/>[Бизнес-модуль]<br/>Отправка пустых сигналов пробуждения на зарегистрированные push_endpoint"]

        RepoLayer["<b>Repository Layer</b><br/>[Слой доступа к данным]<br/>Абстрактные интерфейсы репозиториеви SQLite WAL реализация (ASM‑03)"]

        %% Маршрутизация от шлюза к бизнес-модулям
        APIGateway -->|"Запросы настроек и статуса диска"| ConfigMod
        APIGateway -->|"Админ-команды (инвайты, сброс/бан)"| AdminUsersMod
        APIGateway -->|"Регистрация, вход, сессии"| AuthMod
        APIGateway -->|"Управление чатами и группами"| GroupMod
        APIGateway -->|"Отправка/прием сообщений, синхронизация"| RelayMod
        APIGateway -->|"Загрузка и скачивание файлов"| MediaMod

        %% Взаимодействие между бизнес-модулями
        AdminUsersMod -->|"Событие удаления пользователя"| GroupMod
        MediaMod -->|"Проверка лимитов и квоты диска"| ConfigMod
        RelayMod -->|"Триггер пуша о новом сообщении"| PushMod
        MediaMod -->|"Запрос перезагрузки файла (Peer-Fetch)"| PushMod
        ConfigMod -->|"Предупреждение о заполнении диска"| PushMod

        %% Обращения к слою данных
        ConfigMod -->|"Чтение/сохранение настроек"| RepoLayer
        AdminUsersMod -->|"Инвайты и статусы аккаунтов"| RepoLayer
        AuthMod -->|"Пользователи, сессии, устройства"| RepoLayer
        GroupMod -->|"Чаты, участники, эпохи"| RepoLayer
        RelayMod -->|"Шифротекст и очереди доставки"| RepoLayer
        MediaMod -->|"Метаданные и TTL файлов"| RepoLayer
    end

    ServerDB[("<b>SQLite WAL</b>")]
    MediaFS[("<b>Файловое хранилище</b>")]
    PushGw["<b>Push-шлюз</b>"]

    ClientCore ~~~ Proxy
    ClientCore <-->|"REST / WebSocket"| APIGateway
    Admin -->|"Локальный CLI (docker exec)"| APIGateway
    Admin -.->|"Удаленный Admin API (HTTPS)"| Proxy
    Proxy -->|"Проксирование Admin API (HTTP)"| APIGateway
    RepoLayer <-->|"SQL"| ServerDB
    MediaMod <-->|"File I/O"| MediaFS
    PushMod -->|"HTTPS POST"| PushGw
```

---

### 3.2. Внутренняя структура клиентского ядра (`Client Core`)

```mermaid
%%{init: {'flowchart': {'wrappingWidth': 400, 'nodeSpacing': 40, 'rankSpacing': 50}}}%%
flowchart TB
    UI["<b>Client UI</b><br/>[Внешний контейнер]"]
    Server["<b>progma-server</b><br/>[Внешний контейнер]"]
    OSPush["<b>Служба уведомлений ОС / Push</b><br/>[Внешняя система ОС]<br/>Web Push ServiceWorker / UnifiedPush / ОС"]
    ClientDB[("<b>Локальная БД и Keystore</b><br/>[SQLCipher / IndexedDB]")]
    GitHub["<b>GitHub Releases</b><br/>[Внешняя система]"]

    subgraph CoreContainer ["Client Core (Dart)"]
        IPC["<b>IPC Transport Adapter</b><br/>[Компонент]<br/>JSON-RPC 2.0 (NDJSON), SemVer,<br/>Backpressure-очередь"]

        AuthSvc["<b>Auth & Device Service</b><br/>[Бизнес-сервис]<br/>Вход по инвайту, управление сессиями,<br/>привязка устройств и восстановление"]

        MsgSvc["<b>Messaging & Outbox Service</b><br/>[Бизнес-сервис]<br/>Отправка/прием сообщений и файлов,<br/>очередь Outbox, синхронизация истории"]

        Crypto["<b>Crypto & Epoch Engine</b><br/>[Криптографический модуль]<br/>Allowlist алгоритмов, AEAD-шифрование,<br/>подпись Ed25519, ротация эпох групп"]

        Notifier["<b>Notification & Wakeup Manager</b><br/>[Системный сервис]<br/>Обработка сигнала пробуждения, запрос<br/>дешифровки и вывод уведомлений ОС"]

        Net["<b>Network Client</b><br/>[Сетевой слой]<br/>HTTP REST (Streaming) + WebSocket"]

        Store["<b>Encrypted Local Store</b><br/>[Слой данных]<br/>Репозитории истории, очереди Outbox<br/>и хранилище ключей эпох"]

        Updater["<b>Release Updater</b><br/>[Системный сервис]<br/>Проверка и верификация подписи релизов"]

        %% Поток команд от UI
        IPC <-->|"Команды авторизации / устройств"| AuthSvc
        IPC <-->|"Отправка / входящие сообщения"| MsgSvc
        IPC -->|"Запрос проверки обновлений"| Updater
        IPC --> |"Смена настройки приватности уведомлений"| Notifier

        %% Взаимодействие внутри ядра
        AuthSvc --> Crypto
        AuthSvc --> Store
        AuthSvc <--> Net

        MsgSvc -->|"Шифрование / дешифровка"| Crypto
        MsgSvc -->|"Сохранение / Outbox"| Store
        MsgSvc <-->|"Отправка и получение пакетов"| Net

        %% Поток пробуждения и нотификации
        Notifier -->|"1. Инициирует скачивание и дешифровку"| MsgSvc
        Notifier -->|"2. Читает настройки приватности"| Store
    end

    %% Внешние связи
    UI <-->|"IPC (stdin/stdout / Isolate)"| IPC
    Net <-->|"HTTPS / WSS"| Server
    Notifier <-.->|"Сигнал пробуждения (Wake-up)/Локальное системное уведомление"| OSPush
    Store <-->|"Чтение / Запись (SQL / IDB)"| ClientDB
    Updater -->|"HTTPS"| GitHub
```
