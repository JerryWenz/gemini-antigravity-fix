# Gemini и Antigravity не работают через VPN — исправление для Xray (Remnawave, 3x-ui, Marzban)

**🇬🇧 [English version](./README.en.md)**

Gemini, Google AI Studio, **Antigravity**, NotebookLM или Jules не открываются через ваш VPN-сервер («Gemini isn't available in your country», «not available in your region», ошибка 1060)? Скрипт поднимает на сервере выход, которому Google доверяет, проверяет, что Gemini через него отвечает, и **печатает готовый кусок конфига Xray** с инструкцией, куда его вставить.

Подходит для Remnawave, 3x-ui, Marzban и чистого Xray. **Скрипт не трогает вашу панель и конфиг.** Никаких API-токенов, паролей и доступов. Что вставлять — решаете вы.

## Запуск

На сервере с Xray (Debian / Ubuntu), от root:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/JerryWenz/gemini-antigravity-fix/main/gemini-fix.sh)
```

Откроется меню. Не знаете, что выбрать, — пункт **«Автоподбор»**. После первого запуска скрипт сохраняется как команда `gemini-fix` — дальше просто `gemini-fix` или `gemini-fix check`.

Или сразу режимом:

| Команда | Что делает |
|---|---|
| `auto` | подбирает выход сам: IP сервера → WARP → умный DNS → Psiphon, берёт первый рабочий |
| `warp` | Cloudflare WARP через [warp-native](https://github.com/distillium/warp-native), Gemini идёт по IPv6 WARP |
| `dns` | умный DNS MagicDNS — только для доменов Gemini |
| `psiphon [DE,NL]` | Psiphon через [vps-psiphon](https://github.com/Chara-Freedom/vps-psiphon) |
| `socks HOST:PORT[:USER:PASS]` | свой SOCKS5, например резидентский IP (IPv6 — в скобках: `[2001:db8::1]:1080`) |
| `direct` | IP самого сервера: если у хостинга есть IPv6, сначала пробуется он, потом IPv4 |
| `youtube` | YouTube без рекламы через WARP по IPv4 |
| `check` | что видит Google: напрямую, через WARP (IPv4 и IPv6), через Psiphon |
| `psiphon-menu` | сменить страну Psiphon или взять новый выход |
| `psiphon-help` | памятка с командами Psiphon |
| `remove [--purge]` | убрать всё, что сделал скрипт (`--purge` — без вопросов удалить и WARP, и Psiphon) |

## WARP и IPv6

IPv4-адреса WARP общие, и Google часто считает их российскими. Поэтому скрипт включает IPv6 внутри туннеля WARP и отправляет Gemini по нему.

- **Свой IPv6 от хостинга не нужен:** IPv6 идёт внутри туннеля, а сам туннель ходит к Cloudflare по IPv4.
- IPv6-маршрут добавляется только для интерфейса `warp` (отдельная таблица, `ip rule oif warp`) — собственный IPv6 сервера, если он есть, не меняется.
- Копия конфига до правки: `/etc/wireguard/warp.conf.bak-gemini-fix`. Если IPv6 не заработал, скрипт вернёт конфиг и останется на IPv4.
- Если в блоке `dns` вашего Xray стоит `"queryStrategy": "UseIPv4"`, уберите его — иначе выход по IPv6 не сработает. Скрипт об этом напомнит.

## YouTube без рекламы

В России YouTube рекламу не показывает, а IPv4-адреса WARP Google часто считает российскими. Пункт `youtube` ставит WARP (если его ещё нет), проверяет, какую страну видит YouTube, и печатает выход `youtube-warp4` с правилами для `geosite:youtube`. Gemini при этом продолжает ходить своим выходом.

## Psiphon: если страна перестала работать

```bash
vps-psiphon status            # какая страна сейчас
vps-psiphon rotate            # новый выход
vps-psiphon region DE         # одна конкретная страна
vps-psiphon pool 'DE NL FR'   # список стран по очереди
vps-psiphon region auto       # страну выбирает Psiphon
```

Конфиг Xray после смены страны менять не нужно. То же самое есть в меню скрипта, пункт 9.

## Что вы получите

1. Выход `gemini-out` и `gemini-block` — в `outbounds`.
2. Два правила для 64 доменов Gemini, AI Studio, NotebookLM, Jules и других ИИ-сервисов Google — первыми в `routing.rules`.
3. Для режима `dns` — сервер в `dns.servers`.
4. Напоминание включить sniffing на входах.

Всё это также сохраняется в `/root/gemini-fix-snippet.json` (для YouTube — `/root/gemini-fix-youtube.json`).

## Удаление

```bash
gemini-fix remove
```

Возвращает настройки WARP как были, по вопросу удаляет WARP и Psiphon, удаляет команду `gemini-fix` и сохранённые JSON. Ваш конфиг Xray скрипт не трогал — выходы `gemini-*` и `youtube-*` и их правила уберите из него сами.

## Частые вопросы

**Почему Gemini пишет «недоступен в вашей стране», хотя VPN-сервер в Европе?**
Google определяет страну не только по IP. Адреса многих хостингов, а особенно общие адреса WARP, он считает российскими. Скрипт находит выход, который Google видит правильно, и проверяет это настоящим запросом к Gemini.

**Antigravity не входит в аккаунт / не отвечает через VPN — поможет?**
Да. В список входят домены Antigravity (`antigravity.google`, `antigravity-pa.googleapis.com` и др.), Gemini Code Assist и Cloud Code — они идут через тот же выход.

**Нужен ли IPv6 на сервере?**
Нет. IPv6 WARP работает внутри туннеля. Если IPv6 у хостинга есть — скрипт попробует и его.

**Это бесплатно?**
Да, MIT. Если нужен готовый VPN, где Gemini уже работает, — [Revive VPN](https://getrevive.cc/?utm_source=github&utm_medium=readme&utm_campaign=gemini-fix): пробный период 10 дней.

## Безопасность

- Сторонние установщики (warp-native, vps-psiphon) вызываются как есть и **закреплены по коммиту** — их обновление не изменит то, что запускается.
- Скрипт обращается только к: Google/Gemini/YouTube (проверка), Cloudflare (проверка WARP), GitHub (установщики), MagicDNS (только в режиме `dns`).

## Благодарности

- [warp-native](https://github.com/distillium/warp-native) — distillium, MIT
- [vps-psiphon](https://github.com/Chara-Freedom/vps-psiphon) — Chara Freedom, MIT (и алгоритм проверки Gemini)
- Список доменов — [gemini-fix](https://github.com/RustForNew/gemini-fix) (MIT) и v2fly `google-deepmind`

---

**[Revive Network](https://getrevive.cc/?utm_source=github&utm_medium=readme&utm_campaign=gemini-fix)** · [getrevive.cc](https://getrevive.cc/?utm_source=github&utm_medium=readme&utm_campaign=gemini-fix) — VPN с серверами в 7 странах, отдельными LTE-серверами и пробным периодом 10 дней. Telegram: [@revivevpn](https://t.me/revivevpn).

Лицензия MIT.

<sub>Ключевые слова: Gemini не работает через VPN, Gemini недоступен в вашей стране, Gemini isn't available in your country, Antigravity не работает, Antigravity VPN, Google AI Studio VPN, NotebookLM VPN, Gemini Xray, Gemini Remnawave, Gemini 3x-ui, Gemini Marzban, WARP IPv6 Gemini, Psiphon Xray, VLESS Reality Gemini.</sub>
