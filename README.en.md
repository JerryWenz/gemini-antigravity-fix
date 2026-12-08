# Fix Gemini & Antigravity "not available in your country" on your Xray VPN server (Remnawave, 3x-ui, Marzban)

**🇷🇺 [Русская версия](./README.md)**

Gemini, Google AI Studio, **Antigravity**, NotebookLM or Jules won't open through your VPN server ("Gemini isn't available in your country", "not available in your region", error 1060)? This script sets up an exit on the server that Google trusts, checks that Gemini actually answers through it, and **prints a ready-made Xray config snippet** with instructions on where to paste it.

Works with Remnawave, 3x-ui, Marzban and plain Xray. **The script never touches your panel or config.** No API tokens, passwords or access needed. You decide what to paste.

## Run

On the server running Xray (Debian / Ubuntu), as root:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/JerryWenz/gemini-antigravity-fix/main/gemini-fix.sh)
```

A menu opens. Not sure what to pick? Choose **Auto**. After the first run the script saves itself as the `gemini-fix` command — next time just run `gemini-fix` or `gemini-fix check`.

The interface is in Russian. Or run a mode directly:

| Command | What it does |
|---|---|
| `auto` | picks an exit by itself: server IP → WARP → smart DNS → Psiphon, takes the first one that works |
| `warp` | Cloudflare WARP via [warp-native](https://github.com/distillium/warp-native); Gemini goes over WARP IPv6 |
| `dns` | MagicDNS smart DNS, for Gemini domains only |
| `psiphon [DE,NL]` | Psiphon via [vps-psiphon](https://github.com/Chara-Freedom/vps-psiphon) |
| `socks HOST:PORT[:USER:PASS]` | your own SOCKS5, e.g. a residential IP (IPv6 in brackets: `[2001:db8::1]:1080`) |
| `direct` | the server's own IP: tries the host's IPv6 first if there is one, then IPv4 |
| `youtube` | YouTube without ads via WARP IPv4 |
| `check` | what Google sees: direct, via WARP (IPv4 and IPv6), via Psiphon |
| `psiphon-menu` | change the Psiphon country or get a new exit |
| `psiphon-help` | Psiphon command cheat sheet |
| `remove [--purge]` | undo everything the script did (`--purge` removes WARP and Psiphon without asking) |

## WARP and IPv6

WARP IPv4 addresses are shared, and Google often places them in Russia. So the script enables IPv6 inside the WARP tunnel and sends Gemini over it.

- **Your host doesn't need to provide IPv6:** IPv6 travels inside the tunnel, and the tunnel itself reaches Cloudflare over IPv4.
- The IPv6 route is added only for the `warp` interface (separate table, `ip rule oif warp`), so the server's own IPv6, if any, is left alone.
- Backup of the config before editing: `/etc/wireguard/warp.conf.bak-gemini-fix`. If IPv6 doesn't come up, the script restores the config and stays on IPv4.
- If your Xray `dns` block has `"queryStrategy": "UseIPv4"`, remove it — otherwise the IPv6 exit won't work. The script reminds you.

## YouTube without ads

YouTube shows no ads in Russia, and Google often places WARP IPv4 addresses there. The `youtube` mode installs WARP (if missing), checks which country YouTube sees, and prints a `youtube-warp4` outbound with rules for `geosite:youtube`. Gemini keeps using its own exit.

## Psiphon: when the exit country stops working

```bash
vps-psiphon status            # current country
vps-psiphon rotate            # new exit
vps-psiphon region DE         # one specific country
vps-psiphon pool 'DE NL FR'   # rotate through a list
vps-psiphon region auto       # let Psiphon choose
```

No Xray config changes are needed after switching. The same actions are in the script menu, item 9.

## What you get

1. `gemini-out` and `gemini-block` outbounds for `outbounds`.
2. Two rules for 64 domains of Gemini, AI Studio, NotebookLM, Jules and other Google AI services — first in `routing.rules`.
3. For `dns` mode — a server for `dns.servers`.
4. A reminder to enable sniffing on inbounds.

All of it is also saved to `/root/gemini-fix-snippet.json` (YouTube: `/root/gemini-fix-youtube.json`).

## Uninstall

```bash
gemini-fix remove
```

Restores the WARP settings, removes WARP and Psiphon if you confirm, deletes the `gemini-fix` command and the saved JSON files. The script never touched your Xray config — remove the `gemini-*` and `youtube-*` outbounds and their rules yourself.

## FAQ

**Why does Gemini say it's not available in my country when my VPN server is in Europe?**
Google doesn't judge the country by IP alone. Many hosting ranges — and especially shared WARP IPv4 — are geolocated to restricted regions. The script finds an exit Google sees correctly and verifies it with a real Gemini request.

**Antigravity won't sign in / doesn't respond over VPN — does this help?**
Yes. The list covers Antigravity domains (`antigravity.google`, `antigravity-pa.googleapis.com`, etc.), Gemini Code Assist and Cloud Code — they all go through the same exit.

**Does the server need IPv6?**
No. WARP IPv6 works inside the tunnel. If your host does provide IPv6, the script tries it too.

**Is it free?**
Yes, MIT. Want a ready VPN where Gemini already works? [Revive VPN](https://getrevive.cc/?utm_source=github&utm_medium=readme&utm_campaign=gemini-fix) — 10-day free trial.

## Security

- Third-party installers (warp-native, vps-psiphon) are run as-is and **pinned to a commit**, so upstream updates can't change what runs.
- The script only talks to: Google/Gemini/YouTube (checks), Cloudflare (WARP check), GitHub (installers), MagicDNS (only in `dns` mode).

## Credits

- [warp-native](https://github.com/distillium/warp-native) — distillium, MIT
- [vps-psiphon](https://github.com/Chara-Freedom/vps-psiphon) — Chara Freedom, MIT (and the Gemini check algorithm)
- Domain list — [gemini-fix](https://github.com/RustForNew/gemini-fix) (MIT) and v2fly `google-deepmind`

---

**[Revive Network](https://getrevive.cc/?utm_source=github&utm_medium=readme&utm_campaign=gemini-fix)** · [getrevive.cc](https://getrevive.cc/?utm_source=github&utm_medium=readme&utm_campaign=gemini-fix) — VPN with servers in 7 countries, dedicated LTE servers and a 10-day free trial. Telegram: [@revivevpn](https://t.me/revivevpn).

MIT License.

<sub>Keywords: Gemini not working with VPN, Gemini isn't available in your country, Antigravity not working VPN, Antigravity region, Google AI Studio VPN, NotebookLM VPN, Gemini Xray, Gemini Remnawave, Gemini 3x-ui, Gemini Marzban, Cloudflare WARP IPv6 Gemini, Psiphon Xray, VLESS Reality Gemini.</sub>
