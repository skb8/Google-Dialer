# Google Dialer

Модуль для приложения «Телефон от Google» (`com.google.android.dialer`). Устанавливает библиотеку совместимости и переносит проверенные APK и split APK из установленного приложения в системный `priv-app`. Штатная звонилка и данные приложений сохраняются.

## Установка

1. Скачайте `Google-Dialer-v*.zip` из **Artifacts** последней успешной сборки [GitHub Actions](https://github.com/skb8/Google-Dialer/actions/workflows/build.yml).
2. Установите ZIP в менеджере Magisk, KernelSU, KernelSU Next, SukiSU Ultra или совместимого форка, затем перезагрузитесь. Требуются Android 9+ и Magisk 20.4+ либо KernelSU-совместимый менеджер с действующим монтированием системных модулей. Для KernelSU с модульной архитектурой нужен активный метамодуль монтирования, например `meta-overlayfs`. Форкам со встроенным Magic Mount или OverlayFS достаточно их штатного монтирования. [Документация KernelSU](https://kernelsu.org/guide/metamodule.html).
3. Если Google Телефон отсутствовал, после перезагрузки установите его из [Google Play](https://play.google.com/store/apps/details?id=com.google.android.dialer), затем повторно установите ZIP и перезагрузитесь. Если пакет уже поставляется прошивкой как системный, модуль использует его в исходном виде.
4. Выберите «Телефон от Google» как приложение для звонков по умолчанию. При активном Pixelify сначала отключите его и перезагрузитесь.

При установке проверяется отпечаток сертификата Google `google_dialer` через Package Manager для пользователя 0. Android учитывает подтверждённую историю ротации ключей. APK с другим сертификатом требует отдельной проверки и текущей версией отклоняется.

## Аудит Pixelify-Next

Сравнение с [`BasGame1/Pixelify-Next`, `DEV`, `beta/module`](https://github.com/BasGame1/Pixelify-Next/tree/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module).

| Что проверено | Что делает Google Dialer |
| --- | --- |
| [`install_dialer.sh`](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/install_dialer.sh) | Копирует только проверенный основной APK, зарегистрированные split APK и извлечённые нативные библиотеки. В ZIP APK приложения отсутствуют. |
| [`set_perm_app()`](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/utils.sh#L652) | Оригинал перебирает все `uses-permission` и вызывает `pm grant`. Здесь учитывается `privileged` в метаданных прошивки. XML с разрешениями создаётся только для Google Телефона и лежит на том же разделе, что и APK. Обычные разрешения назначает Android. |
| [`oos_fix()`](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/utils.sh#L685) и [`check_rom_type()`](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/utils.sh#L1405) | Oplus-обход оригинала переносит целые деревья `product` и `system_ext`, переразмещает оверлеи и меняет список скрываемых путей. Условия в `customize.sh` читают `ROMTYPE`, а `check_rom_type()` записывает `ROM_TYPE`. Для этого модуля наличие штатных `priv-app`, `framework` и `etc/permissions` определяет выбор `/product` или `/system`. Для современных OxygenOS, ColorOS и realme UI необходимость общего переноса не подтверждена. |
| [`customize.sh`](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/customize.sh) | Использует штатный установщик менеджера и каталог `system/`. Источники файлов в KernelSU учитывают раздельное размещение `product` и хранение в образе метамодуля. Владелец системных файлов — `root:root`, режим каталогов — `0755`, файлов — `0644`. Системные файлы наследуют SELinux-типы соответствующих каталогов ROM. |
| [`service.sh`](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/service.sh) | После загрузки выполняет только диагностику. Правку `files/photos/raw` для данных приложения не переносил. |
| [JAR](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/system/framework/com.google.android.dialer.support.jar) и [XML](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/system/product/etc/permissions/com.google.android.dialer.support.xml) | JAR совпадает побайтно с оригиналом. В оригинале JAR лежит в `system/framework`, а XML указывает на `/product/framework`. Здесь путь XML соответствует фактическому положению JAR. Зарегистрированная библиотека ROM сохраняется. Для совместимости объявляется `com.google.android.apps.dialer.SUPPORTED`. Предкомпилированный arm64 VDEX и признаки Call Screen в ZIP отсутствуют. |

### Политика разрешений

Из разрешений, запрошенных APK и объявленных прошивкой как привилегированные разрешения платформы, модуль может разрешить только три права из политики AOSP Dialer:

- `CONTROL_INCALL_EXPERIENCE` — интеграция с InCallService.
- `MODIFY_PHONE_STATE` — операции системной телефонии.
- `READ_PRIVILEGED_PHONE_STATE` — доступ системной звонилки к состоянию телефонии.

Для остальных запрошенных привилегированных разрешений Android и CarService XML содержит `deny-permission`. Это даёт Android явное решение при строгой проверке привилегированных приложений на загрузке. Итоговое состояние прав зависит также от подписи, роли звонилки и политики ROM. Модуль не обещает доступность записи звонков и Call Screen. [Политика AOSP Dialer](https://android.googlesource.com/platform/frameworks/base/+/7cccac236b3c/data/etc/com.android.dialer.xml) · [Android Privileged Permission Allowlist](https://source.android.com/docs/core/permissions/perms-allowlist).

## Диагностика

Через две минуты после запуска Android отчёт должен появиться в `/data/adb/modules/google_dialer/diagnostics.log`. Прочитать его можно командой:

```sh
adb shell su -c 'cat /data/adb/modules/google_dialer/diagnostics.log'
```

| Строки отчёта | Значение |
| --- | --- |
| `mounted=`, `overlay_missing=`, `overlay_different=` | Проверка файлов в живом разделе, включая их SELinux-контексты. Если менеджер хранит источник отдельно и он недоступен, отчёт помечает читаемый путь как непроверенный. |
| `support_library_registered=`, `registered_jar=`, `dialer_supported_feature=` | Регистрация библиотеки в Package Manager, путь JAR, если Android вывел его, и наличие системного признака совместимости. |
| `installed=`, `system=`, `privileged=`, `package:` | Фактический статус и активный путь APK. После обновления через Google Play текущий APK может быть в `/data/app` при сохранении системного статуса. |
| `permission:allow:…:granted`, `permission:deny:…:not-granted`, `permission:rom:…` | Политика модуля и состояние разрешения, которое вернул Android. Права стороннего владельца зависят от прошивки. |

Если файлов нет в живом разделе на KernelSU, проверьте, что выбранный бэкенд монтирует используемый раздел до сканирования пакетов Android.

## Сборка и проверки

`bash build.sh` собирает ZIP в `dist/`. Нужны JDK 17+, Android SDK Build Tools 37.0.0, `zip` и `unzip`. Укажите SDK через `ANDROID_HOME` или задайте путь к `d8` через `D8`.

GitHub Actions запускает сценарии установщика и диагностики, собирает ZIP и запускает проверку Java через `app_process` на эмуляторе Android 17 (API 37). Эта проверка покрывает Binder Package Manager и Permission Manager. Системное монтирование и поведение модифицированных OEM-прошивок требуют проверки на устройстве с соответствующим менеджером.

Исходный JAR и загрузчик Magisk распространяются по [Apache License 2.0](module/LICENSE).
