# FlDash

[English](README.md) · [简体中文](README.zh-CN.md)

![FlDash logo](web/favicon.png)

FlDash is a static Flutter Web dashboard for the Mihomo external controller. It uses FlClash's Prism UI and connects directly to Mihomo over REST and WebSocket. It does not install, start or update the core, and needs no companion service.

## Install in Mihomo

```yaml
external-controller: 0.0.0.0:9090
external-ui: ./ui
external-ui-url: https://github.com/Nimbly8836/FlDash/releases/latest/download/dist.zip
secret: "replace-with-your-own-secret"
```

Open `http://<your-controller>:9090/ui/` and enter the Secret. Under `/ui/`, FlDash defaults to the page's origin. Bind the controller only to trusted interfaces; HTTP/WS does not encrypt credentials. Saved profiles and Secrets are kept in this browser's local storage.

To update, open **Settings → Panel version and updates** (`设置 → 面板版本与更新`), choose **Update UI** (`更新 UI`), then refresh. This replaces only the controller's external UI. For manual installation, extract [dist.zip](https://github.com/Nimbly8836/FlDash/releases/latest/download/dist.zip) into the UI directory so it contains `index.html` directly. The portable CanvasKit runtime and icons are local; uncached Roboto/Noto text needs access to `fonts.gstatic.com`.

## Standalone hosting and multiple controllers

Serve the extracted files at `/` or a subdirectory with a trailing slash. No server-side route fallback is required. Add HTTP(S) controller profiles in Settings and switch from the sidebar footer or the mobile header. For cross-origin hosting, allow your site's exact origin in Mihomo:

```yaml
external-controller-cors:
  allow-origins:
    - https://dashboard.example.com
  allow-private-network: true # Only if the browser needs local network access
```

An HTTPS dashboard needs a trusted HTTPS controller (WSS is selected automatically). If cross-origin access is unavailable, serve the dashboard from Mihomo's own `/ui/`.

## Features

- **Dashboard:** Live speed charts, transfer totals, mode controls, connection statistics, core memory (when available), version and connection status.
- **Proxies:** Separate groups, nodes and providers. Search all three tabs from one box. Space-separated words match any name; matching a group shows the whole group, while a member-only match opens just the matching nodes. The page menu controls name/latency sorting and hiding unavailable nodes. For LAN-only latency tests, set a URL reachable by the core.
- **Connections:** Search by host, IP, rule or chain; combine multiple column filters, hide matching chains/rules with a regular expression, and inspect active or recently closed connections. With filters active, bulk disconnect targets only the matched IDs after confirmation.
- **Rules and logs:** Browse rules, refresh rule providers and filter or pause live logs. Real-time feeds disconnect when the browser tab is hidden and resume when shown.
- **Settings:** Edit runtime mode, log level, LAN access, IPv6, TCP concurrency, sniffing, process matching and supported proxy listener ports. Runtime changes do not rewrite YAML. Configure the theme, accent, latency-test URL and controller profiles locally.

## Build and test

Use Flutter **3.50.1 stable**, Python 3 and `zip`:

```bash
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
bash scripts/build-web.sh
```

Serve `build/web/` or distribute `build/dist.zip`. The [release workflow](https://github.com/Nimbly8836/FlDash/actions/workflows/web.yml) publishes `dist.zip` on `v*` tags. For end-to-end tests, install Python Playwright and Chromium, then run `MIHOMO=/path/to/mihomo python scripts/smoke.py` (optionally set `CHROMIUM` to the browser executable). It uses a temporary configuration and loopback ports.

## Credits and references

| Repository | Role |
| --- | --- |
| [FlClash](https://github.com/concord-net/FlClash) | Dashboard layout, widgets and glyphs |
| [FlClash-web](https://github.com/libzonda/FlClash-web) | Flutter Web port studied during adaptation |
| [Prism UI](https://github.com/chen08209/prism_ui) | FlClash's widget library and design language |
| [Mihomo](https://github.com/MetaCubeX/mihomo) | External core and API contract |
| [Yacd-meta](https://github.com/MetaCubeX/Yacd-meta) | Runtime settings and connection sorting reference |
| [Zashboard](https://github.com/Zephyruso/zashboard) and [MetaCubeXD](https://github.com/MetaCubeX/metacubexd) | Controller communication and authentication references |

FlDash is distributed under [GPL-3.0](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md) and the [architecture notes (Chinese)](docs/architecture.md).
