# Инструкции для агента — «Дорожный пульс» (`road_pulse`)

Обязательный контекст для работы в монорепозитории. Перед крупными изменениями сверяйтесь с [ARCHITECTURE.md](./docs/ARCHITECTURE.md) и [README.md](./docs/README.md); при расхождении с документацией источником правды по текущему поведению является код (а документы при правках нужно актуализировать).

## 1. Обзор и структура репозитория

Монорепозиторий состоит из мобильного клиента и backend-сервиса:

- `app/` — Flutter-клиент (package `road_pulse`, Dart SDK `^3.12.2`, дизайн-система «Полотно», Android/iOS ID `com.roadpulse.app`).
- `backend/` — Go HTTP API (module `road_pulse/backend`, Go `1.25+`, `chi/v5`, `pgx/v5`, `golang-jwt/v5`, PostgreSQL + PostGIS `15-3.3`).
- `docs/` — документация проекта (`README.md`, `ARCHITECTURE.md`, ссылка на этот `AGENTS.md`).

### Где что находится

**Клиент (`app/`):**
- `app/pubspec.yaml` — зависимости, локальные шрифты (`Unbounded`, `Onest`, `JetBrains Mono`) и версия (`version+buildNumber`).
- `app/analysis_options.yaml` — правила анализатора (`package:flutter_lints/flutter.yaml`).
- `app/lib/main.dart` — точка входа (`main`), `MyApp`, глобальный `themeModeNotifier`, `AuthGate`.
- `app/lib/app_theme.dart` — палитра `PolotnoColors` (`light` / `dark`), `context.colors`, `AppTheme`.
- `app/lib/constants.dart` — общие пороги детектора/одометра/активности и ключи `SharedPreferences`.
- `app/lib/calculations.dart` — чистые функции (рейтинг, бейдж сообщества, шаг одометра, `defectSeverity`, даты/фильтры, кластеризация на карте `clusterByGrid`, уровень активности).
- `app/lib/detection.dart` — формула порога удара `bumpThresholdFor`, серьёзность `severityFromRatio`/`potholeSeverity`, фильтр гравитации `GravityFilter`.
- `app/lib/fresh_prefs.dart` — `freshPrefs()` (`SharedPreferences` с обязательным `reload()`).
- `app/lib/gps.dart` — платформенные настройки потока геопозиции `gpsStreamSettings`.
- `app/lib/theme_store.dart` — сохранение/чтение `ThemeMode`.
- `app/lib/recording_settings.dart` — `minRecordSpeedNotifier` и `RecordingSettings` (порог скорости записи `20..80` км/ч).
- `app/lib/notification_service.dart` — локальное системное уведомление с OTP-кодом через нативный `MethodChannel` (`com.roadpulse.app/notifications`).
- `app/lib/api_service.dart` — единый HTTP-клиент, управление JWT (включая refresh между изолятами), логи `ApiService.logs`, статистика, поездки, комментарии, отправка дефектов и батчей пробега.
- `app/lib/sensor_service.dart` — фоновый isolate (`@pragma('vm:entry-point') startCallback`, `SensorTaskHandler`): акселерометр/гироскоп/GPS, фильтр лежачих полицейских и поворотов, `rough_road`, одометр, офлайн-очередь дефектов и жизненный цикл поездки.
- `app/lib/achievement_service.dart` — каталог из 30 достижений, локальный прогресс и пробег.
- `app/lib/address_service.dart` — адрес дефекта (`road_name` с сервера → обратное геокодирование с кэшем).
- `app/lib/main_scaffold.dart` — оболочка с 4 вкладками (`IndexedStack` + `TickerMode`).
- `app/lib/map_screen.dart`, `list_screen.dart`, `detect_screen.dart`, `profile_screen.dart`, `pothole_details_screen.dart` — основные экраны (верхний уровень `lib/`).
- `app/lib/screens/` — второстепенные/флоу экраны (`auth_screen.dart`, `account_screen.dart`).
- `app/lib/widgets/` — переиспользуемые виджеты (`defect_address.dart`, `glass_panel.dart`, `map_icons.dart`, `nav_arrow.dart`, `onboarding_panel.dart`, `road_ribbon.dart`, `theme_mode_selector.dart`).
- `app/test/` — unit-тесты (`activity_level_test.dart`, `clustering_test.dart`, `detection_test.dart`, `odometer_test.dart`, `widget_test.dart`).
- `app/android/`, `app/ios/`, `app/linux/`, `app/macos/`, `app/web/`, `app/windows/` — платформенные проекты; без явной задачи не трогать.

**Сервер (`backend/`):**
- `backend/cmd/api/main.go` — загрузка конфигурации, подключение БД/схемы, DI, роутер `chi`, rate limiters, `/health`, graceful shutdown.
- `backend/internal/config/config.go` — `Config` и `Load()` из ENV.
- `backend/internal/database/database.go` — пул `pgxpool`, идемпотентные миграции `InitSchema`, `BackfillActivity`.
- `backend/internal/models/` — DTO с `json`-тегами (`auth.go`, `telemetry.go`, `trip.go`).
- `backend/internal/osrm/client.go` — HTTP-клиент OSRM (`/nearest`, `/match`) с таймаутом и circuit breaker.
- `backend/internal/sms/sms.go` — `Provider`, `GateProvider` (SMS Gateway for Android), `MockProvider`.
- `backend/internal/service/` — бизнес-логика и SQL (`auth.go`, `telemetry.go`, `trip.go`) и unit-тесты (`*_test.go`).
- `backend/internal/handler/` — HTTP-обработчики (`auth.go`, `telemetry.go`, `trip.go`), `http.go`, `middleware.go`, `ratelimit.go`, `ratelimit_test.go`.
- `backend/Dockerfile`, `backend/docker-compose.yaml`, `backend/.env.example` — сборка и локальное окружение (`db` + `api`).

## 2. Стиль кода

### Общие принципы
- **DRY, KISS, YAGNI:** перед добавлением новой функции поищите аналог в `app/lib` или `backend/internal`. Переиспользуйте существующие хелперы, не стройте абстракции «на вырост» и делайте минимальный diff.
- **Ясность без лишних комментариев:** имена описывают назначение (`ResolveLocation`, `sendDefectStatus`, `freshPrefs`). Комментируйте только *почему* (гонка изолятов, поведение OSRM, причина константы), но не *что* делает следующая строка. Никакого закомментированного кода и пустых `TODO`.
- **Язык:** идентификаторы кода, файлы, JSON-ключи и имена колонок БД — **на английском**; тексты UI, логи, сообщения об ошибках и названия тестов — **на русском**.
- **Магические числа:** пороги, лимиты, таймауты и ключи выносите в именованные константы (`constants.dart` или `const`-блоки в начале файла в Go).

### Flutter / Dart
- **Современный Dart 3:** используйте `library;` (для не-экранных утилит), `super.key`, `switch`-выражения, записи `(double, double)`, паттерн-матчинг, null-aware элементы коллекций (`'batch_id': ?batchId`), `.withValues(alpha: ...)` вместо устаревшего `.withOpacity`.
- **Порядок импортов:** `dart:*` → пустая строка → `package:*` → пустая строка → относительные импорты.
- **Оптимизация перерисовок:** `const`-конструкторы везде, где возможно. Для высокочастотных данных (скорость, пробег, осциллограф, журнал) используйте `ValueNotifier` + `ValueListenableBuilder`, а для `CustomPaint` — `RepaintBoundary` и точный `shouldRepaint`.
- **Жизненный цикл:** всегда отменяйте `StreamSubscription` и освобождайте `TextEditingController`, `AnimationController`, `Ticker`, `ValueNotifier` в `dispose()`. После `await` проверяйте `mounted` / `ctx.mounted`. Не создавайте `Future` внутри `build()` — храните его в поле `State`.
- **Вкладки и GPS:** неактивные вкладки в `MainScaffold` оборачиваются в `TickerMode(enabled: false)`. Экраны с GPS/тикерами должны гасить подписки при `TickerMode.valuesOf(context).enabled == false`.
- **Оформление:** цвета — только через `context.colors` (`PolotnoColors`); шрифты — через `AppTheme.fontUi` / `fontDisplay` / `fontMono`. Новые экраны кладите в `app/lib/screens/`, переиспользуемые компоненты — в `app/lib/widgets/`.

### Go и SQL / PostGIS
- **Форматирование и импорты:** стандартный `gofmt`; импорты сгруппированы как `stdlib` → пустая строка → `road_pulse/backend/internal/...` → пустая строка → внешние пакеты.
- **Контекст и ошибки:** `ctx context.Context` всегда первый аргумент методов БД, сервисов и внешнего HTTP. Ошибки инфраструктуры оборачивайте через `fmt.Errorf("контекст: %w", err)`, бизнес-ошибки оформляйте сентинелами (`Err...` в `internal/service`) и проверяйте через `errors.Is`.
- **Транзакции и БД:** только `*pgxpool.Pool` и параметризованные запросы (`$1`, `$2` с явным приведением типов при необходимости). В транзакциях используйте `defer func() { _ = tx.Rollback(ctx) }()`.
- **Геометрия:** колонка `GEOMETRY(Geometry, 4326)`, вставка через `ST_GeomFromText(..., 4326)`. В WKT/GeoJSON порядок `lon lat`; для клиента координаты разворачиваются в `[lat, lon]` (`swapLonLat`).

## 3. Границы слоёв

| Модуль | Разрешено | Запрещено |
|--------|-----------|-----------|
| `constants.dart`, `calculations.dart`, `detection.dart` | Чистые формулы, пороги, ключи prefs | `BuildContext`, HTTP, `SharedPreferences`, UI |
| `api_service.dart` | HTTP, автообновление JWT, буфер логов, контракты API | Виджеты, пороги акселерометра |
| `sensor_service.dart` | Датчики, детектор, трек, одометр, очередь, вызовы `ApiService` | Виджеты, тема, `BuildContext` |
| `achievement_service.dart`, `address_service.dart`, `theme_store.dart` | Доменная логика на клиенте, локальный кэш/prefs | Прямые HTTP-вызовы в обход `ApiService`, UI |
| `*_screen.dart`, `screens/`, `widgets/` | UI, локальный `State`, навигация, вызов `ApiService` | Прямые `http.*` запросы, захардкоженные цвета темы, второй одометр |
| `internal/models` | DTO-структуры и JSON-теги (`snake_case`) | Бизнес-логика и доступ к БД |
| `internal/handler` | `decodeJSON` (лимит 256 КБ), синтаксическая проверка, `userIDFrom`, `respondJSON`/`respondError` | SQL-запросы, бизнес-формулы, возврат сырого `err.Error()` при 500 |
| `internal/service` | Валидация, нормализация, кластеры, OTP/JWT, транзакции БД | Знание о `http.ResponseWriter` и HTTP-статусах |
| `internal/database` | `pgxpool`, идемпотентные DDL-миграции (`InitSchema`), `BackfillActivity` | Бизнес-логика и HTTP |
| `internal/osrm`, `internal/sms` | Внешние HTTP-вызовы с таймаутами, circuit breaker / провайдеры SMS | Доступ к БД и HTTP-роутингу |
| `internal/config` | Чтение и валидация ENV | Бизнес-логика |
| `cmd/api/main.go` | Wiring зависимостей, роутинг `chi`, rate limiting, `/health`, shutdown | Дублирование SQL и логики сервисов |

## 4. Критичные инварианты и что можно / нельзя

### Что обязательно соблюдать («можно и нужно»)
1. **`SharedPreferences` между изолятами:** фоновый сервис (`SensorTaskHandler`) работает в отдельном isolate. При чтении общих данных (токены, `pending_distance_meters`, `trip_distance_meters`, тема, кэш активности, прогресс наград) всегда используйте `freshPrefs()`.
2. **Единственный владелец одометра:** метры считает только `SensorTaskHandler._updateDistance`. Экран «Запись» лишь слушает `"TRIP:<метры>"`. Отправка порций пробега идёт только через `ApiService.sendPendingDistance` (с сохранённым `batch_id` до подтверждения `200`). `flushPendingDistance()` работает только если фоновая служба не запущена.
3. **Не ломайте контракт фоновой службы:** сохраняйте `@pragma('vm:entry-point') void startCallback()` и передачу данных через `FlutterForegroundTask.sendDataToMain`.
4. **Безопасность auth и `OptionalAuth`:**
   - `user_id` берётся только из JWT (`ContextUserIDKey`), `author_name` комментариев — только из таблицы `users`. Поля `user_id`/`author_name` в теле запроса не доверяются.
   - В `PostTelemetry` и `PostDistance` (`OptionalAuth`): если заголовок `Authorization` прислан, но токен невалиден (`userIDFrom(r) == ""`), **обязательно отдавайте `401`**, иначе клиент не обновит токен или сотрёт буфер пробега.
   - Пользователь `anonymous` не получает запись в `users`/`user_activity_days` и не считается водителем при подтверждении кластера (`unique_users >= 2 || userDays >= 3`).
5. **OTP и секреты:** коды хранятся в БД только как HMAC-SHA256. В ответе API код появляется только при `EXPOSE_OTP=true` **и** `MockProvider`. В `APP_ENV=production` сервис должен падать без `SMS_GATE_USER`/`SMS_GATE_PASSWORD` или с включённым `EXPOSE_OTP`.
6. **Синхронизация формул клиент ↔ сервер:**
   - Пороги детектора и серьёзности (`kMinDefectSpeedKmh=20`, `kBumpBaseThresholdMs2=7`, `kBumpSpeedFactor=0.12`, `kRoughRmsThresholdMs2=1.5`, `kSeverityMediumRatio=2.0`, `kSeverityHardRatio=3.5`, `kSeverityMedium=20`, `kSeverityHard=30`) продублированы между `app/lib/constants.dart` + `detection.dart` и `backend/internal/service/telemetry.go` (+ `database.go`).
   - Формула рейтинга `round(km*10) + defects*50 + achievements*100 + streak*20`, `savedSuspensions = ceil(defects * 0.15)` и лимит наград `30` продублированы между `app/lib/calculations.dart` / `achievement_service.dart` и `backend/internal/service/auth.go`. При изменении обновляйте обе стороны и тесты.
7. **Хрупкий `cluster_id`:** для ям `cluster_id = MIN(id)`, для `rough_road` смещён на `+100000000`. Он может измениться при слиянии кластеров — не привязывайте к нему новые критичные сущности без постоянного ID дефекта.
8. **Синхронизация контрактов и заглушек:** изменили API — обновите `api_service.dart`, экраны, `docs/README.md` и `docs/ARCHITECTURE.md`. Новые UI-заглушки явно фиксируйте в `docs/README.md` («Известные ограничения»), не выдавая за готовую логику.

### Что запрещено («нельзя»)
- Не хардкодьте цвета темы, не подключайте `google_fonts` и не хардкодьте версию приложения в UI (версия читается из `app/pubspec.yaml` через `package_info_plus`; номер сборки после `+` повышается только монотонно).
- Не возвращайте в конфиги сборки старое имя `easyride_app` (целевой ID — `com.roadpulse.app`, это проверяет `widget_test.dart`).
- Не дублируйте HTTP-запросы в экранах в обход `ApiService` и не читайте/пишите ключ темы напрямую в обход `themeModeNotifier` / `ThemeStore`.
- Не отдавайте внутренние ошибки БД/OSRM клиенту и не логируйте секреты/персональные данные или боевые OTP-коды.
- Не коммитьте `backend/.env`, `backend/api.exe`, `backend/bin/`, `app/build/`, `app/.dart_tool/`, секреты и ключи.
- Не добавляйте новые пакеты в `pubspec.yaml` / `go.mod` и не «улучшайте всё подряд» вне поставленной задачи.
- Не меняйте незавершённые заглушки случайно (сейчас макетные: поиск и кнопка слоёв на `MapScreen`, кнопки действий и фото-плейсхолдеры на `PotholeDetailsScreen`, строка «Геопозиция в фоне» на `AccountScreen`, статический график `ImpactSpikePainter`).

## 5. Порядок работы и проверка

1. Изучите задачу и релевантные файлы (`ARCHITECTURE.md` + код затронутых модулей).
2. Проверьте дубликаты, актуальность API и границы слоёв.
3. Внесите минимальный diff, не трогая несвязанные файлы и платформенные директории без нужды.
4. Обновите `docs/README.md` и/или `docs/ARCHITECTURE.md`, если изменились публичные модули, ENV или API.
5. Запустите проверки после финальной правки:
   - **Backend** (из `backend/`):
     ```powershell
     go vet ./...
     go build ./...
     go test ./...
     ```
     *(Примечание: unit-тесты покрывают чистые функции и rate limiter; интеграционных тестов на БД/HTTP/OSRM нет.)*
   - **Клиент** (из `app/`):
     ```powershell
     flutter analyze
     flutter test
     ```
   - **Локальный smoke-тест БД + API** (из `backend/`): `docker compose up -d`, затем `curl http://localhost:8001/health` (или `:8000/health` при `go run ./cmd/api`).
