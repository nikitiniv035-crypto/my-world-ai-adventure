# Android debug APK

## Назначение

Сборка предназначена для внутреннего тестирования на Android, в первую очередь на Xiaomi 14T. Это debug APK, подписанный временным debug-ключом GitHub Actions. Это не release-сборка и не APK для публикации в Google Play.

## Зафиксированная конфигурация

- Godot: 4.3 stable.
- Android package ID: `com.myworld.aiadventure`. Не менять после установки на устройство без осознанного решения: другое имя пакета создаст отдельное приложение и отдельный каталог данных.
- Display name: `MY WORLD — AI ADVENTURE`.
- Version: `0.1.0`, version code `1`.
- ABI: только `arm64-v8a` (целевой смартфон Xiaomi 14T использует ARM64).
- Minimum SDK: 21; target SDK: 34 (значения встроенного Android debug template Godot 4.3, подтверждены `aapt`).
- Renderer: Compatibility / OpenGL ES.
- ETC2/ASTC texture import is enabled for Android compatibility; new/changed textures are imported using mobile-friendly compression.
- Network permission: выключено до появления сетевой функции.
- Android Auto Backup: выключен; сохранения остаются локальными.
- Release keystore не создаётся и не хранится в репозитории. Workflow генерирует одноразовый debug keystore для артефакта конкретного запуска.

## Автоматическая сборка

Workflow: `.github/workflows/android-debug.yml`.

- Запуск вручную: GitHub → Actions → Android debug APK → Run workflow.
- Автоматический запуск: изменения Android preset, workflow, project.godot, scenes, scripts или tests в develop/** и feature/**.
- Результат: artifact `my-world-android-debug-apk`, внутри APK и логи экспорта.
- Срок хранения artifact: 30 дней.
- Для локального экспорта нужен Godot 4.3 editor, matching export templates, JDK 17 и Android SDK/NDK/CMake. Версии SDK пакетов закреплены в workflow.

## Проверки после экспорта

CI проверяет наличие APK, целостность ZIP-контейнера, подпись APK через apksigner и package ID через aapt. Эти проверки не заменяют установку и ручной тест на физическом Android-устройстве.

После получения APK:
1. Установить APK на Xiaomi 14T.
2. Проверить первый запуск и появление главного меню.
3. Создать два мира, переключить их, перезапустить приложение и проверить независимость сохранений.
4. Проверить сенсорное управление, прокрутку/адаптацию интерфейса и возврат из меню.
5. Зафиксировать модель устройства, Android version, ошибки, FPS/нагрев и результат в `docs/DEV_LOG.md`.

## Ограничения

- Каждый запуск workflow создаёт новый временный debug keystore. Поэтому APK из следующего запуска не сможет обновить APK предыдущего запуска поверх него: Android сообщит о несовпадении подписи. Для установки новой сборки потребуется удалить старое приложение (это удалит его локальные сохранения) и установить новый APK. Перед длительным тестированием следует отдельно настроить постоянный debug keystore через защищённый GitHub Secret; release keystore в репозиторий не добавлять.
- Добавлена базовая оригинальная SVG-иконка проекта `icon.svg`; отдельные adaptive foreground/background и monochrome варианты пока используют fallback Godot.
- Успешный CI export не означает, что APK уже проверен на Xiaomi 14T.
