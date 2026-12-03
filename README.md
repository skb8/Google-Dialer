# Google Dialer

Модуль Magisk для приложения «Телефон от Google» (`com.google.android.dialer`). Устанавливает библиотеку поддержки и переносит уже установленные APK, включая split APK, в системный `priv-app`. APK приложения в ZIP не входит.

## Установка

1. Скачайте `Google-Dialer-v*.zip` из раздела **Artifacts** последней успешной сборки в [GitHub Actions](https://github.com/skb8/Google-Dialer/actions/workflows/build.yml).
2. Откройте **Magisk → Модули → Установить из хранилища**, выберите ZIP и перезагрузите устройство. Требуются Android 9+ и Magisk 20.4+. Если активен Pixelify или Pixelify Next, отключите его и перезагрузитесь перед установкой.
3. Если приложения ещё нет, [установите его из Google Play](https://play.google.com/store/apps/details?id=com.google.android.dialer). Затем снова установите ZIP через Magisk и перезагрузитесь, чтобы применить привилегированные разрешения.
4. Выберите «Телефон от Google» в настройках приложений по умолчанию.

## Разрешения и SELinux

- Файлы модуля в системном разделе принадлежат `root:root`. Режим каталогов — `0755`, файлов — `0644`.
- Для `priv-app`, `framework`, `etc` и `etc/permissions` установщик использует SELinux-контексты соответствующих каталогов ROM. Базовый контекст — `u:object_r:system_file:s0`.
- Перед переносом установщик проверяет сертификат `google_dialer` и сверяет пути APK. Если сертификат неизвестен, установка останавливается.
- Установщик формирует `privapp-permissions-com.google.android.dialer.xml` из разрешений, запрошенных установленной версией. XML и APK размещаются на одном разделе. Android применяет список при загрузке и выдаёт разрешения в соответствии с их уровнем защиты. Разрешения роли звонилки Android назначает при выборе приложения по умолчанию.

Штатная звонилка остаётся доступной. Доступность функций Google зависит от версии приложения, устройства и региона.

## Сборка

GitHub Actions собирает ZIP при пуше в `main`, в pull request и по ручному запуску. Для локальной сборки выполните `bash build.sh` с установленными JDK 17+, Android SDK Build Tools 35.0.0, `zip` и `unzip`. Укажите путь к SDK через `ANDROID_HOME` или путь к `d8` через `D8`. Архив появится в `dist/`.

## Источник

Поиск и перенос установленных APK, библиотека поддержки, XML и загрузчик Magisk адаптированы из [BasGame1/Pixelify-Next](https://github.com/BasGame1/Pixelify-Next/tree/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module). Список разрешений формируется по принципу функции [`set_perm_app`](https://github.com/BasGame1/Pixelify-Next/blob/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module/utils.sh#L652). [Apache License 2.0](module/LICENSE).
