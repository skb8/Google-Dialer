# Google Dialer

Модуль Magisk для приложения «Телефон от Google» (`com.google.android.dialer`). Устанавливает библиотеку поддержки и переносит уже установленные APK, включая split APK, в системный раздел через Magisk. APK приложения в ZIP не входит.

## Установка

1. Скачайте `Google-Dialer-v*.zip` из раздела **Artifacts** последней успешной сборки в [GitHub Actions](https://github.com/skb8/Google-Dialer/actions/workflows/build.yml).
2. Откройте **Magisk → Модули → Установить из хранилища**, выберите ZIP и перезагрузите устройство. Требуются Android 9+ и Magisk 20.4+. Если активен Pixelify или Pixelify Next, отключите его и перезагрузитесь перед установкой.
3. Если приложения ещё нет, [установите его из Google Play](https://play.google.com/store/apps/details?id=com.google.android.dialer). Чтобы сделать приложение системным после установки из Google Play, снова установите ZIP через Magisk и перезагрузитесь.
4. Выберите «Телефон от Google» в настройках приложений по умолчанию.

Модуль размещает APK в системном `app`, чтобы установка не требовала привилегий из `priv-app`. Штатная звонилка остаётся доступной. Доступность функций Google зависит от версии приложения, устройства и региона.

## Сборка

GitHub Actions собирает ZIP при пуше в `main`, в pull request и по ручному запуску. Для локальной сборки выполните `bash build.sh` с установленными `zip` и `unzip`. Архив появится в `dist/`.

## Источник

Поиск и перенос установленных APK, библиотека поддержки, XML и загрузчик Magisk адаптированы из [BasGame1/Pixelify-Next](https://github.com/BasGame1/Pixelify-Next/tree/fcbe8c4db3543fa1ff6a34650e1ae7d4a1805214/beta/module). [Apache License 2.0](module/LICENSE).
