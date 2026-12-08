#!/usr/bin/env bash
# Revive Gemini Fix — выход для Gemini и Antigravity на вашем VPN-сервере. Без API панелей и без токенов.
# Revive VPN · https://getrevive.cc · MIT License
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/JerryWenz/gemini-antigravity-fix/main/gemini-fix.sh)
#
#   gemini-fix.sh warp                      Cloudflare WARP через warp-native, Gemini по IPv6 WARP
#   gemini-fix.sh dns                       умный DNS MagicDNS только для доменов Gemini
#   gemini-fix.sh psiphon [CC,CC]           Psiphon через vps-psiphon, по умолчанию DE,NL,FR,GB,SE
#   gemini-fix.sh socks HOST:PORT[:USER:PASS]   свой SOCKS5 (например резидентский IP)
#   gemini-fix.sh direct                    IP сервера: сначала свой IPv6 хостинга, потом IPv4
#   gemini-fix.sh auto                      подобрать выход самому: IP сервера → WARP → DNS → Psiphon
#   gemini-fix.sh youtube                   YouTube без рекламы через WARP по IPv4
#   gemini-fix.sh check                     что видит Google с этого сервера
#   gemini-fix.sh remove [--purge]          убрать всё, что сделал скрипт (--purge: ещё WARP и Psiphon)
#   gemini-fix.sh psiphon-menu              сменить страну Psiphon, взять новый выход
#   gemini-fix.sh psiphon-help              памятка с командами Psiphon
#
# Скрипт НЕ трогает ваш Xray, панель и её базу. Он поднимает выход, проверяет, что Gemini
# через него отвечает, и печатает готовые куски JSON с инструкцией, куда их вставить.
#
# Чужой код, который вызывается как есть (версии закреплены коммитами):
#   warp-native  — github.com/distillium/warp-native (MIT)
#   vps-psiphon  — github.com/Chara-Freedom/vps-psiphon (MIT, Copyright (c) 2026 Chara Freedom)
# Проверка «спросить Gemini без входа» — алгоритм vps-psiphon gemini-check (MIT).
# Список доменов — из gemini-fix (github.com/RustForNew/gemini-fix, MIT) и v2fly google-deepmind.
set -uo pipefail

VERSION=1.0
WARP_NATIVE_REF=0e72d8e594c6c22aecf2e0842c2730eb470e1a71   # warp-native, 04.10.2026
PSIPHON_REF=81bb52b62d2967b68f8c5d257c341d5200549c7d       # vps-psiphon 1.5
PSIPHON_POOL="DE,NL,FR,GB,SE"
MAGIC_DOH=https://dns.magicdns.ru/dns-query
BAD_REGIONS=" RUS BLR CHN HKG IRN PRK CUB SYR VEN "
UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36'

DOMAINS=(
  accountcapabilities-pa.googleapis.com agentaicode.googleapis.com ai.google.dev ai.studio
  aicode.googleapis.com aida.googleapis.com aisandbox-pa.googleapis.com aistudio.google.com
  alkalicore-pa.clients6.google.com alkalimakersuite-pa.clients6.google.com alkalimining-pa.googleapis.com
  antigravity-pa.googleapis.com antigravity-unleash.goog antigravity.google antigravity.google.com
  antigravity.googleapis.com appsgenaiserver-pa.clients.google.com appsgenaiserver-pa.clients6.google.com
  appsgenaiserver-pa.googleapis.com bard.google.com cloudaicompanion.googleapis.com cloudcode-pa.googleapis.com
  codeassist.google.com daily-cloudcode-pa.googleapis.com deepmind.com deepmind.google flow.google
  flow.google.com geller-pa.googleapis.com gemini.google gemini.google.com gemini.gstatic.com
  geminiweb-pa.clients.google.com geminiweb-pa.clients6.google.com gemma.ai generativeai.google
  generativelanguage.googleapis.com jules.google jules.google.com labs.google labs.google.com
  labstailwind.pa.googleapis.com makersuite.google.com notebook.google notebook.google.com
  notebooklm-pa.googleapis.com notebooklm.google notebooklm.google.com notebooklm.googleapis.com
  ogads-pa.clients6.google.com opal.google opal.google.com proactivebackend-pa.googleapis.com
  robinfrontend-pa.googleapis.com save-pa.googleapis.com searchlabspartnerservice-pa.googleapis.com
  signaler-pa.clients6.google.com signaler-pa.googleapis.com stitch.withgoogle.com
  subscriptionsfirstparty-pa.googleapis.com taskassist-pa.googleapis.com waa-pa.clients6.google.com
  webchannel-alkalimakersuite-pa.clients6.google.com xga-serving-pa.googleapis.com
)

# ---------------------------------------------------------------- вывод
if [ -t 1 ]; then G=$'\033[1;32m'; Y=$'\033[1;33m'; R=$'\033[1;31m'; C=$'\033[1;36m'; B=$'\033[1m'; N=$'\033[0m'
else G= Y= R= C= B= N=; fi
say()  { printf '%s==>%s %s\n' "$G" "$N" "$*"; }
note() { printf '    %s\n' "$*"; }
warn() { printf '%s!!%s %s\n' "$Y" "$N" "$*" >&2; }
die()  { printf '%sОшибка:%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
need_root() { [ "$(id -u)" = 0 ] || die "запустите от root (sudo -i)"; }

apt_install() {
  local miss=() p
  for p in "$@"; do dpkg -s "$p" >/dev/null 2>&1 || miss+=("$p"); done
  [ ${#miss[@]} -eq 0 ] && return 0
  command -v apt-get >/dev/null || die "нужны пакеты ${miss[*]}, а apt-get нет. Скрипт для Debian и Ubuntu"
  say "ставлю ${miss[*]}"
  DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null 2>&1
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${miss[@]}" >/dev/null 2>&1 || die "не поставились ${miss[*]}"
}

# ---------------------------------------------------------------- проверка Gemini
region() {  # $@ — доп. параметры curl (путь). Печатает страну (3 буквы), которую видит Google
  curl -s --max-time 25 -A "$UA" "$@" https://gemini.google.com/app 2>/dev/null \
    | grep -oE ',200,"[A-Z]{3}"' | head -1 | cut -d'"' -f2
}

# 0 ответил, 1 отказал (1060), 2 непонятно, 3 капча. Текст — в ASK.
ASK=""
ask_gemini() {
  local d code bl sid errs where i=0 rc
  d="$(mktemp -d)" || { ASK="нет временной папки"; return 2; }
  local CC=(-s "$@" -A "$UA" -H 'Accept-Language: en-US,en;q=0.9' -b "$d/jar" -c "$d/jar")
  code="$(curl "${CC[@]}" --max-time 30 -o "$d/app" -w '%{http_code}' https://gemini.google.com/app 2>/dev/null || true)"
  bl="$(grep -oE '"cfb2h":"[^"]+"' "$d/app" 2>/dev/null | head -1 | cut -d'"' -f4)"
  sid="$(grep -oE '"FdrFJe":"[^"]+"' "$d/app" 2>/dev/null | head -1 | cut -d'"' -f4)"
  if [ -z "$bl" ] || [ -z "$sid" ]; then ASK="страница Gemini не открылась (ответ ${code:-нет})"; rm -rf "$d"; return 2; fi
  local U='https://gemini.google.com/_/BardChatUi/data/assistant.lamda.BardFrontendService/StreamGenerate'
  local H=(-H 'Content-Type: application/x-www-form-urlencoded;charset=utf-8'
           -H 'Origin: https://gemini.google.com' -H 'Referer: https://gemini.google.com/' -H 'X-Same-Domain: 1')
  # второй запрос по тому же соединению шлёт по байту, чтобы прокси с таймаутом простоя дождался ответа
  while ! grep -q message-done "$d/w" 2>/dev/null && [ "$i" -lt 65 ]; do sleep 2; printf x; i=$((i + 1)); done |
    curl --parallel "${CC[@]}" "${H[@]}" --max-time 130 -o "$d/out" -w '%{stderr}message-done' \
      --data-urlencode 'f.req=[null,"[[\"hi\"],null,null]"]' \
      "$U?bl=${bl}&f.sid=${sid}&hl=en&_reqid=$(( RANDOM * 10 + 100000 ))&rt=c" \
      --next "${CC[@]}" "${H[@]}" -X POST -T - --max-time 130 -o /dev/null "$U?rt=c" \
      >/dev/null 2>"$d/w"
  errs="$(grep -oE 'BardErrorInfo",\[[0-9]+' "$d/out" 2>/dev/null | grep -oE '[0-9]+' | sort -u | tr '\n' ' ')"
  where="$(grep -oE '\\"[^"\\]+\\",\\"SWML_DESCRIPTION' "$d/out" 2>/dev/null | head -1 | cut -d'"' -f2 | tr -d '\\')"
  if [[ " $errs " == *" 1060 "* ]]; then ASK="Gemini отказал: для него это неподдерживаемая страна (ошибка 1060)"; rc=1
  elif [ -n "$where" ]; then ASK="Gemini ответил, считает, что вы в стране: $where"; rc=0
  elif grep -q '"wrb.fr",null,"\[' "$d/out" 2>/dev/null; then ASK="Gemini ответил"; rc=0
  elif grep -qiE 'google\.[a-z.]+/sorry/' "$d/out" 2>/dev/null; then
    ASK="Google показал капчу на запрос без браузера: в браузере, скорее всего, будет работать"; rc=3
  else ASK="ответа нет${errs:+ (ошибки $errs)}"; rc=2; fi
  rm -rf "$d"; return $rc
}

judge() {  # $@ — путь. 0 — путь подходит
  local reg rc
  reg="$(region "$@")"
  note "Google видит страну: ${reg:-не удалось узнать}"
  if [ -z "$reg" ] || [[ "$BAD_REGIONS" == *" $reg "* ]]; then return 1; fi
  note "спрашиваю Gemini (до двух минут)…"
  ask_gemini "$@"; rc=$?
  printf '\n'; note "$ASK"
  [ $rc -eq 0 ] || [ $rc -eq 3 ]
}

# ---------------------------------------------------------------- выходы
OUT_JSON=""; DNS_JSON=""; PROBE=(); MODE=""; MODE_NOTE=""

# Есть ли у сервера свой внешний IPv6 от хостинга (не WARP).
has_v6() {
  ip -6 route show default 2>/dev/null | grep -v 'dev warp' | grep -q . &&
    curl -6 -s --max-time 8 -o /dev/null https://www.google.com/ 2>/dev/null
}

# IP самого сервера. Если у хостинга есть IPv6, сначала пробуем его: Google часто
# определяет страну IPv6-адреса иначе, чем IPv4. Подошёл — Gemini пойдёт только по IPv6.
JUDGED=0
exit_direct() {
  if has_v6; then
    say "у сервера есть свой IPv6 — проверяю Gemini по нему"
    if judge -6; then
      OUT_JSON='{"tag":"gemini-out","protocol":"freedom","settings":{"domainStrategy":"ForceIPv6"}}'
      PROBE=(-6); JUDGED=1; MODE_NOTE="по IPv6 сервера"; return
    fi
    warn "по IPv6 сервера Gemini не ответил — пробую IPv4"
  else
    note "своего IPv6 у сервера нет — проверяю IPv4"
  fi
  OUT_JSON='{"tag":"gemini-out","protocol":"freedom","settings":{"domainStrategy":"ForceIPv4"}}'
  PROBE=(-4); MODE_NOTE="по IPv4 сервера"
}

warp_install() {
  if ! ip link show warp >/dev/null 2>&1; then
    say "ставлю WARP через warp-native (github.com/distillium/warp-native)"
    local f; f="$(mktemp)"
    curl -fsSL "https://raw.githubusercontent.com/distillium/warp-native/$WARP_NATIVE_REF/install.sh" -o "$f" \
      || die "не скачался установщик warp-native"
    printf '2\n' | bash "$f" || { rm -f "$f"; die "warp-native не установился"; }   # 2 — русский язык
    rm -f "$f"
    ip link show warp >/dev/null 2>&1 || die "интерфейса warp нет после установки"
  else
    note "WARP уже стоит (интерфейс warp), ставить заново не нужно"
  fi
}

exit_warp() {
  warp_install
  # IPv4 у WARP общий, Google часто считает его Россией. Gemini пускаем по IPv6 WARP.
  if warp_v6; then
    OUT_JSON='{"tag":"gemini-out","protocol":"freedom","settings":{"domainStrategy":"ForceIPv6"},"streamSettings":{"sockopt":{"interface":"warp","mark":51888,"tcpFastOpen":true}}}'
    PROBE=(--interface warp -6)
  else
    warn "IPv6 у WARP не поднялся — остаюсь на IPv4"
    OUT_JSON='{"tag":"gemini-out","protocol":"freedom","settings":{"domainStrategy":"ForceIPv4"},"streamSettings":{"sockopt":{"interface":"warp","mark":51888,"tcpFastOpen":true}}}'
    PROBE=(--interface warp -4)
  fi
}

# IPv6 внутри туннеля WARP. Свой IPv6 от хостинга НЕ нужен: IPv6-пакеты идут внутри
# WireGuard, а он ходит к Cloudflare по IPv4. warp-native вырезает IPv6 из конфига —
# возвращаем адрес из профиля wgcf, который warp-native сам сгенерировал.
# Маршрут кладём в отдельную таблицу только для интерфейса warp (ip rule oif warp),
# поэтому собственный IPv6 сервера, если он есть, не меняется.
WARP_CONF=/etc/wireguard/warp.conf
WARP_TABLE=51888
warp_v6() {
  if curl -6 -s --max-time 10 --interface warp https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep -q '^warp=on'; then
    note "IPv6 через WARP уже работает"; return 0
  fi
  local prof v6
  for prof in /opt/warp-native/wgcf/wgcf-profile.conf /root/wgcf-profile.conf; do
    [ -r "$prof" ] && break
  done
  [ -r "$prof" ] || { warn "не нашёл wgcf-profile.conf от warp-native"; return 1; }
  v6="$(grep -E '^Address' "$prof" | grep -oE '[0-9a-fA-F:]*:[0-9a-fA-F:]+/128' | head -1)"
  [ -n "$v6" ] || { warn "в профиле WARP нет IPv6-адреса"; return 1; }
  [ -f "$WARP_CONF" ] || { warn "нет $WARP_CONF — WARP ставил не warp-native, IPv6 не трогаю"; return 1; }
  grep -q '^Table *= *off' "$WARP_CONF" || { warn "в $WARP_CONF нет «Table = off» — IPv6 не включаю, чтобы не пустить весь IPv6 сервера через WARP"; return 1; }
  say "включаю IPv6 внутри WARP ($v6)"
  # копия оригинала — один раз и без наших строк
  [ -e "$WARP_CONF.bak-gemini-fix" ] || grep -v '# gemini-fix v6' "$WARP_CONF" > "$WARP_CONF.bak-gemini-fix"
  sed -i '/# gemini-fix v6/d' "$WARP_CONF"
  sed -i "s|^AllowedIPs = .*|AllowedIPs = 0.0.0.0/0, ::/0|" "$WARP_CONF"
  sed -i "/^\[Interface\]/a\\
PostUp = sysctl -qw net.ipv6.conf.warp.disable_ipv6=0 || true; ip -6 addr replace $v6 dev warp || true; ip -6 route replace default dev warp table $WARP_TABLE || true; ip -6 rule del oif warp table $WARP_TABLE 2>/dev/null; ip -6 rule add oif warp table $WARP_TABLE || true # gemini-fix v6\\
PostDown = ip -6 rule del oif warp table $WARP_TABLE 2>/dev/null || true; ip -6 route flush table $WARP_TABLE 2>/dev/null || true # gemini-fix v6" "$WARP_CONF"
  systemctl restart wg-quick@warp
  sleep 3
  if curl -6 -s --max-time 15 --interface warp https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep -q '^warp=on'; then
    note "IPv6 WARP работает: $(curl -6 -s --max-time 10 --interface warp https://www.cloudflare.com/cdn-cgi/trace | sed -n 's/^ip=//p')"
    return 0
  fi
  warn "IPv6 через WARP не ответил, возвращаю конфиг как был"
  cp -a "$WARP_CONF.bak-gemini-fix" "$WARP_CONF"; systemctl restart wg-quick@warp
  return 1
}

exit_dns() {
  curl -s --max-time 10 -o /dev/null --doh-url "$MAGIC_DOH" https://gemini.google.com/ 2>/dev/null \
    || warn "curl не смог спросить MagicDNS (нет поддержки DoH?), проверка будет неточной"
  OUT_JSON='{"tag":"gemini-out","protocol":"freedom","settings":{"domainStrategy":"UseIPv4"}}'
  DNS_JSON="$(jq -nc --argjson d "$DOMS" '{address: "https+local://dns.magicdns.ru/dns-query", domains: $d, skipFallback: true}')"
  PROBE=(--doh-url "$MAGIC_DOH")
}

exit_psiphon() {
  if ! command -v docker >/dev/null; then apt_install docker.io; systemctl enable --now docker >/dev/null 2>&1; fi
  if ! command -v vps-psiphon >/dev/null; then
    say "ставлю Psiphon через vps-psiphon (github.com/Chara-Freedom/vps-psiphon), страны: $PSIPHON_POOL"
    local f; f="$(mktemp)"
    curl -fsSL "https://raw.githubusercontent.com/Chara-Freedom/vps-psiphon/$PSIPHON_REF/psiphon_install.sh" -o "$f" \
      || die "не скачался установщик vps-psiphon"
    bash "$f" --region "$PSIPHON_POOL" </dev/null || { rm -f "$f"; die "vps-psiphon не установился"; }
    rm -f "$f"
  else
    note "Psiphon уже стоит (vps-psiphon)"
  fi
  [ -r /etc/default/vps-psiphon ] || die "нет /etc/default/vps-psiphon"
  local bind port
  bind="$(sed -n 's/^BIND=//p' /etc/default/vps-psiphon | tail -1 | tr -d "\"'")"; bind="${bind:-127.0.0.1}"
  port="$(sed -n 's/^SOCKS_PORT=//p' /etc/default/vps-psiphon | tail -1 | tr -d "\"'")"; port="${port:-1080}"
  OUT_JSON="$(jq -nc --arg h "$bind" --argjson p "$port" '{tag: "gemini-out", protocol: "socks", settings: {servers: [{address: $h, port: $p}]}}')"
  PROBE=(--socks5-hostname "$bind:$port")
}

SOCKS_ARG=""
exit_socks() {
  local h p u w
  if [[ "$SOCKS_ARG" =~ ^\[([0-9a-fA-F:]+)\]:(.*)$ ]]; then   # [IPv6]:PORT[:USER:PASS]
    h="${BASH_REMATCH[1]}"; IFS=: read -r p u w <<<"${BASH_REMATCH[2]}"
  else
    IFS=: read -r h p u w <<<"$SOCKS_ARG"   # w забирает остаток: двоеточие в пароле не мешает
  fi
  [ -n "$h" ] && [[ "$p" =~ ^[0-9]+$ ]] || die "нужно так: socks HOST:PORT или HOST:PORT:USER:PASS (IPv6 — в скобках: [2001:db8::1]:1080)"
  local hp="$h:$p"; [[ "$h" == *:* ]] && hp="[$h]:$p"   # curl хочет IPv6 в скобках
  if [ -n "${u:-}" ]; then
    OUT_JSON="$(jq -nc --arg h "$h" --argjson p "$p" --arg u "$u" --arg w "$w" \
      '{tag: "gemini-out", protocol: "socks", settings: {servers: [{address: $h, port: $p, users: [{user: $u, pass: $w}]}]}}')"
    PROBE=(--socks5-hostname "$hp" --proxy-user "$u:$w")
  else
    OUT_JSON="$(jq -nc --arg h "$h" --argjson p "$p" '{tag: "gemini-out", protocol: "socks", settings: {servers: [{address: $h, port: $p}]}}')"
    PROBE=(--socks5-hostname "$hp")
  fi
}

mode_name() {
  case "$1" in
    direct) echo "IP самого сервера (IPv6, если есть)";; warp) echo "Cloudflare WARP";; dns) echo "умный DNS (MagicDNS)";;
    psiphon) echo "Psiphon";; socks) echo "свой SOCKS-прокси";; *) echo "$1";;
  esac
}

# ---------------------------------------------------------------- готовый JSON
print_snippet() {
  local rules
  rules="$(jq -n --argjson d "$DOMS" '[
    {type: "field", network: "udp", port: "443", domain: $d, outboundTag: "gemini-block"},
    {type: "field", domain: $d, outboundTag: "gemini-out"}]')"
  echo
  printf '%s══════════ Что вставить в конфиг Xray ══════════%s\n' "$C" "$N"
  note "Где конфиг: Remnawave — Профили конфигурации → профиль ноды; 3x-ui — Настройки Xray → «Расширенный шаблон»;"
  note "Marzban — Core Settings; чистый Xray — /usr/local/etc/xray/config.json."
  note "Если серверов несколько — этот же выход ($(mode_name "$MODE")) нужен на КАЖДОМ, где стоит такой конфиг."
  echo
  printf '%s1. В массив "outbounds" — два выхода (через запятую с остальными):%s\n' "$B" "$N"
  jq -n --argjson o "$OUT_JSON" '$o, {tag: "gemini-block", protocol: "blackhole"}'
  echo
  printf '%s2. В "routing" → "rules" — два правила САМЫМИ ПЕРВЫМИ, выше всех остальных:%s\n' "$B" "$N"
  jq . <<<"$rules"
  if [ -n "$DNS_JSON" ]; then
    echo
    printf '%s3. В "dns" → "servers" — первым элементом (если блока "dns" нет, создайте: "dns": {"servers": [ЭТО, "localhost"]}):%s\n' "$B" "$N"
    jq . <<<"$DNS_JSON"
  fi
  echo
  printf '%s%s. На входах (inbounds) включите sniffing:%s\n' "$B" "$([ -n "$DNS_JSON" ] && echo 4 || echo 3)" "$N"
  echo '"sniffing": { "enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false }'
  echo
  note "Сохраните конфиг и перезапустите Xray (в панели — кнопка перезапуска)."
  note "Первое правило блокирует QUIC для Gemini: браузер перейдёт на TCP, и запрос уйдёт через выход."
  if grep -q ForceIPv6 <<<"$OUT_JSON"; then
    echo
    printf '%s!! Выход работает по IPv6.%s Если в блоке "dns" вашего конфига стоит "queryStrategy": "UseIPv4",\n' "$Y" "$N"
    note "уберите эту строку или поставьте \"UseIP\" — иначе Xray не найдёт IPv6-адрес Gemini и он не откроется."
  fi
  echo
  local f=/root/gemini-fix-snippet.json
  jq -n --argjson o "$OUT_JSON" --argjson r "$rules" --argjson dns "${DNS_JSON:-null}" \
    '{outbounds: [$o, {tag: "gemini-block", protocol: "blackhole"}], routing: {rules: $r}}
     + (if $dns then {dns: {servers: [$dns, "localhost"]}} else {} end)' > "$f" 2>/dev/null \
    && note "Всё то же самое сохранено в $f"
  printf '%sRevive Network · getrevive.cc%s\n' "$C" "$N"
}

# ---------------------------------------------------------------- команды
DOMS=""
prep() {
  need_root; apt_install curl jq
  DOMS="$(printf 'domain:%s\n' "${DOMAINS[@]}" | jq -R . | jq -sc .)"
}

# Поднять выход и проверить. 0 — Gemini через него отвечает.
try_mode() {
  MODE="$1"
  say "выход для Gemini: $(mode_name "$MODE")"
  case "$MODE" in
    direct) exit_direct ;; warp) exit_warp ;; dns) exit_dns ;;
    psiphon) exit_psiphon ;; socks) exit_socks ;;
  esac
  [ "$JUDGED" = 1 ] && return 0
  say "проверяю выход"
  judge "${PROBE[@]}"
}

finish() {
  print_snippet
  install_self
  [ -x "$SELF" ] && note "Скрипт сохранён как команда: gemini-fix — меню, gemini-fix check — проверка."
  [ "$MODE" = psiphon ] && psiphon_help
  return 0
}

cmd_auto() {
  prep
  say "подбираю выход сам: IP сервера → WARP → умный DNS → Psiphon. Первый рабочий и возьму."
  local m st; st="$(mktemp)"
  for m in direct warp dns psiphon; do
    if [ "$m" = psiphon ] && [ -t 0 ]; then
      read -r -p "Остался Psiphon: он ставит Docker и контейнер. Пробовать? [Y/n] " a
      [[ "$a" =~ ^[NnНн] ]] && break
    fi
    # каждая попытка в подоболочке: сбой установки не обрывает подбор
    if ( try_mode "$m" && declare -p OUT_JSON DNS_JSON MODE MODE_NOTE > "$st" ); then
      . "$st"; rm -f "$st"
      echo; say "${B}Подошёл выход: $(mode_name "$MODE")${MODE_NOTE:+ ($MODE_NOTE)}.${N}"
      finish; return 0
    fi
    warn "«$(mode_name "$m")» не подошёл, пробую следующий"
  done
  rm -f "$st"
  die "ни один выход не подошёл. Остаётся свой прокси с резидентским IP: пункт «Свой SOCKS-прокси»"
}

# ---------------------------------------------------------------- YouTube без рекламы
# В России YouTube рекламу не показывает. IPv4-адреса WARP Google часто считает российскими —
# пускаем YouTube через WARP по IPv4. Gemini при этом идёт своим выходом (по IPv6).
cmd_youtube() {
  prep
  say "YouTube через WARP по IPv4"
  warp_install
  local gl
  gl="$(curl -4 -s --max-time 20 --interface warp -A "$UA" -H 'Accept-Language: ru' https://www.youtube.com/ 2>/dev/null \
        | grep -oE '"GL":"[A-Z]{2}"' | head -1 | cut -d'"' -f4)"
  note "YouTube через WARP IPv4 видит страну: ${gl:-не удалось узнать}"
  if [ "$gl" = RU ]; then
    say "${B}YouTube считает этот адрес российским — рекламы не будет.${N}"
  else
    warn "YouTube видит не Россию (${gl:-?}) — реклама, скорее всего, будет."
    note "У WARP адрес иногда меняется: попробуйте позже (warp restart) и запустите снова."
    if [ -t 0 ]; then
      read -r -p "Всё равно показать JSON? [y/N] " a
      [[ "$a" =~ ^[YyДд] ]] || return 1
    else return 1; fi
  fi
  local out rules
  out='{"tag":"youtube-warp4","protocol":"freedom","settings":{"domainStrategy":"ForceIPv4"},"streamSettings":{"sockopt":{"interface":"warp","mark":51888,"tcpFastOpen":true}}}'
  rules='[{"type":"field","network":"udp","port":"443","domain":["geosite:youtube"],"outboundTag":"youtube-block"},{"type":"field","domain":["geosite:youtube"],"outboundTag":"youtube-warp4"}]'
  echo
  printf '%s══════════ YouTube: что вставить в конфиг Xray ══════════%s\n' "$C" "$N"
  note "Где конфиг: Remnawave — Профили конфигурации → профиль ноды; 3x-ui — «Расширенный шаблон»; Marzban — Core Settings."
  echo
  printf '%s1. В "outbounds":%s\n' "$B" "$N"
  jq -n --argjson o "$out" '$o, {tag: "youtube-block", protocol: "blackhole"}'
  echo
  printf '%s2. В "routing" → "rules" — после правил Gemini, но выше остальных:%s\n' "$B" "$N"
  jq . <<<"$rules"
  echo
  note "Включите sniffing на входах (как для Gemini). Первое правило блокирует QUIC: иначе видео пойдёт мимо WARP."
  note "geosite:youtube берётся из geosite.dat — он есть в Xray и во всех популярных панелях."
  jq -n --argjson o "$out" --argjson r "$rules" '{outbounds: [$o, {tag: "youtube-block", protocol: "blackhole"}], routing: {rules: $r}}' \
    > /root/gemini-fix-youtube.json 2>/dev/null && note "Сохранено в /root/gemini-fix-youtube.json"
  install_self
  printf '%sRevive Network · getrevive.cc%s\n' "$C" "$N"
}

# ---------------------------------------------------------------- удаление
ask_yn() {  # $1 вопрос, $2 ответ по умолчанию без терминала (y|n)
  if [ -t 0 ]; then read -r -p "$1 [y/N] " a; [[ "$a" =~ ^[YyДд] ]]; else [ "$2" = y ]; fi
}

cmd_remove() {
  need_root
  local purge=n; [ "${1:-}" = --purge ] && purge=y
  if [ -e "$WARP_CONF.bak-gemini-fix" ]; then
    say "возвращаю настройки WARP как были (без IPv6)"
    cp -a "$WARP_CONF.bak-gemini-fix" "$WARP_CONF" && rm -f "$WARP_CONF.bak-gemini-fix"
    ip -6 rule del oif warp table "$WARP_TABLE" 2>/dev/null; ip -6 route flush table "$WARP_TABLE" 2>/dev/null
    systemctl is-active -q wg-quick@warp && systemctl restart wg-quick@warp
  fi
  if ip link show warp >/dev/null 2>&1 || [ -f "$WARP_CONF" ]; then
    if ask_yn "Удалить WARP (warp-native) целиком? Если им пользуется что-то ещё на сервере — отвечайте N." "$purge"; then
      local f; f="$(mktemp)"
      if curl -fsSL "https://raw.githubusercontent.com/distillium/warp-native/$WARP_NATIVE_REF/uninstall.sh" -o "$f"; then
        printf '2\n' | bash "$f" || warn "удаление warp-native завершилось с ошибкой"
      else warn "не скачался uninstall.sh от warp-native"; fi
      rm -f "$f"
    fi
  fi
  if command -v vps-psiphon >/dev/null; then
    ask_yn "Удалить Psiphon (vps-psiphon)?" "$purge" && { say "удаляю Psiphon"; vps-psiphon uninstall; }
  fi
  rm -f /root/gemini-fix-snippet.json /root/gemini-fix-youtube.json "$SELF"
  echo
  say "${B}Готово.${N} С сервера убрано то, что ставил скрипт."
  note "Остался ваш конфиг Xray — его скрипт не трогал. Удалите оттуда сами:"
  note "выходы gemini-out, gemini-block (и youtube-warp4, youtube-block), а также правила с этими тегами."
  note "Если выход был WARP или Psiphon и вы их удалили, а правила оставили, — Gemini перестанет открываться."
  printf '%sRevive Network · getrevive.cc%s\n' "$C" "$N"
}

cmd_fix() {
  prep
  if try_mode "$1"; then
    say "${B}Через этот выход Gemini работает${MODE_NOTE:+ ($MODE_NOTE)}.${N}"
  else
    warn "Через этот выход Gemini не ответил."
    case "$MODE" in
      warp) note "У WARP бывает «плохой» адрес. Попробуйте: dns, psiphon или socks." ;;
      psiphon) note "Возьмите новый выход: vps-psiphon rotate — и запустите проверку снова." ;;
      direct) note "IP сервера Google не нравится — выберите warp, dns, psiphon или socks." ;;
    esac
    if [ -t 0 ]; then
      read -r -p "Всё равно показать JSON для этого выхода? [y/N] " a
      [[ "$a" =~ ^[YyДд] ]] || exit 1
    else exit 1; fi
  fi
  finish
}

cmd_check() {
  need_root; apt_install curl
  say "сам сервер, по IPv4"
  judge -4 || true
  if has_v6; then say "сам сервер, по IPv6 (свой IPv6 хостинга)"; judge -6 || true
  else note "своего IPv6 у сервера нет"; fi
  if ip link show warp >/dev/null 2>&1; then
    say "через WARP по IPv4"; judge --interface warp -4 || true
    say "через WARP по IPv6"; judge --interface warp -6 || true
  fi
  if command -v vps-psiphon >/dev/null; then
    local bind port
    bind="$(sed -n 's/^BIND=//p' /etc/default/vps-psiphon | tail -1 | tr -d "\"'")"
    port="$(sed -n 's/^SOCKS_PORT=//p' /etc/default/vps-psiphon | tail -1 | tr -d "\"'")"
    say "через Psiphon"; judge --socks5-hostname "${bind:-127.0.0.1}:${port:-1080}" || true
  fi
}

# ---------------------------------------------------------------- Psiphon: управление
psiphon_help() {
  cat <<EOF

${B}Памятка Psiphon${N} (команды на сервере):
  vps-psiphon status              какая страна выхода сейчас и жив ли туннель
  vps-psiphon rotate              взять новый выход (если Gemini перестал работать)
  vps-psiphon region DE           зафиксировать одну страну (DE, NL, FR, GB, SE, PL, FI…)
  vps-psiphon region auto         страну выбирает Psiphon
  vps-psiphon pool 'DE NL FR'     список стран: при каждой смене берётся следующая
  vps-psiphon speed               замерить скорость
  vps-psiphon logs                журнал туннеля
  vps-psiphon watchdog            журнал «сторожа» (он сам меняет выход, если тот сломался)
  vps-psiphon uninstall           удалить Psiphon

После смены страны конфиг Xray менять не нужно: адрес и порт прокси те же.
Проверить, что Gemini снова отвечает: gemini-fix check   (меню Psiphon: gemini-fix psiphon-menu)
EOF
}

SELF_URL="https://raw.githubusercontent.com/JerryWenz/gemini-antigravity-fix/main/gemini-fix.sh"
SELF=/usr/local/bin/gemini-fix
# Сохраняем себя как команду gemini-fix, чтобы потом не скачивать заново.
install_self() {
  [ "$(id -u)" = 0 ] || return 0
  [ "$0" = "$SELF" ] && return 0
  if [ -f "$0" ] && [[ "$0" != /dev/fd/* ]] && [[ "$0" != /proc/* ]]; then
    install -m 755 "$0" "$SELF" 2>/dev/null
  else
    curl -fsSL "$SELF_URL" -o "$SELF.tmp" 2>/dev/null && bash -n "$SELF.tmp" && install -m 755 "$SELF.tmp" "$SELF"
    rm -f "$SELF.tmp"
  fi
  return 0
}

pause() { [ -t 0 ] && read -r -p "Enter — вернуться в меню " _; }

psiphon_menu() {
  command -v vps-psiphon >/dev/null || { warn "Psiphon не установлен. Сначала пункт «Psiphon» или «Автоподбор» в главном меню"; return 1; }
  local c cc
  while true; do
    echo
    echo "${B}Psiphon${N}"
    echo "  1) Что сейчас (страна, состояние)"
    echo "  2) Сменить выход (новый адрес)"
    echo "  3) Выбрать страну"
    echo "  4) Задать список стран"
    echo "  5) Страну выбирает Psiphon (auto)"
    echo "  6) Проверить Gemini через Psiphon"
    echo "  7) Памятка с командами"
    echo "  9) Назад"
    echo "  0) Выход"
    read -r -p "Выберите: " c || exit 0
    case "$c" in
      1) vps-psiphon status ;;
      2) vps-psiphon rotate ;;
      3) read -r -p "Код страны (например DE, NL, FR, PL): " cc; [ -n "$cc" ] && vps-psiphon region "${cc^^}" ;;
      4) read -r -p "Страны через пробел (например DE NL FR): " cc; [ -n "$cc" ] && vps-psiphon pool "${cc^^}" ;;
      5) vps-psiphon region auto ;;
      6) (cmd_check) ;;
      7) psiphon_help ;;
      9) return 0 ;;
      0) exit 0 ;;
      "") continue ;;
      *) warn "нет такого пункта"; continue ;;
    esac
    pause
  done
}

banner() {
  printf '%s' "$G"
  cat <<'EOF'

 ██████╗ ███████╗██╗   ██╗██╗██╗   ██╗███████╗
 ██╔══██╗██╔════╝██║   ██║██║██║   ██║██╔════╝
 ██████╔╝█████╗  ██║   ██║██║██║   ██║█████╗
 ██╔══██╗██╔══╝  ╚██╗ ██╔╝██║╚██╗ ██╔╝██╔══╝
 ██║  ██║███████╗ ╚████╔╝ ██║ ╚████╔╝ ███████╗
 ╚═╝  ╚═╝╚══════╝  ╚═══╝  ╚═╝  ╚═══╝  ╚══════╝
EOF
  printf '%s' "$N"
}

menu() {
  local c
  banner
  while true; do
    echo
    echo "${B}Gemini Fix${N}  (версия $VERSION) · Revive Network · getrevive.cc"
    echo "  1) Автоподбор: скрипт сам найдёт рабочий выход"
    echo "  2) WARP по IPv6 (warp-native)"
    echo "  3) Умный DNS (MagicDNS)"
    echo "  4) Psiphon"
    echo "  5) Свой SOCKS-прокси"
    echo "  6) IP сервера (свой IPv6 или IPv4) — без доп. выхода"
    echo "  7) YouTube без рекламы (WARP по IPv4)"
    echo "  8) Проверить, что видит Google"
    echo "  9) Управление Psiphon (сменить страну, памятка)"
    echo " 10) Удалить всё, что сделал скрипт"
    echo "  0) Выход"
    read -r -p "Выберите: " c || exit 0
    # каждое действие в подоболочке: ошибка в нём возвращает в меню, а не закрывает скрипт
    case "$c" in
      1) (cmd_auto) ;; 2) (cmd_fix warp) ;; 3) (cmd_fix dns) ;; 4) (cmd_fix psiphon) ;;
      5) read -r -p "SOCKS в виде HOST:PORT или HOST:PORT:USER:PASS: " SOCKS_ARG; (cmd_fix socks) ;;
      6) (cmd_fix direct) ;; 7) (cmd_youtube) ;; 8) (cmd_check) ;;
      9) psiphon_menu; continue ;;
      10) (cmd_remove); echo; exit 0 ;;
      0) echo "Revive Network · getrevive.cc"; exit 0 ;;
      "") continue ;;
      *) warn "нет такого пункта"; continue ;;
    esac
    pause
  done
}

case "${1:-}" in
  "")        [ -t 0 ] && menu || die "укажите режим: auto | warp | dns | psiphon | socks HOST:PORT | direct | youtube | check | remove" ;;
  auto)      cmd_auto ;;
  youtube)   cmd_youtube ;;
  remove)    cmd_remove "${2:-}" ;;
  warp|dns|direct) cmd_fix "$1" ;;
  psiphon)   [ -n "${2:-}" ] && PSIPHON_POOL="$2"; cmd_fix psiphon ;;
  socks)     SOCKS_ARG="${2:-}"; cmd_fix socks ;;
  check)     cmd_check ;;
  psiphon-menu) psiphon_menu ;;
  psiphon-help) psiphon_help ;;
  -h|--help|help) sed -n '2,26p' "$0" 2>/dev/null ;;
  *)         die "не знаю команду «$1». Помощь: help" ;;
esac
