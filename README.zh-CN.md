# FlDash

[English](README.md) · [简体中文](README.zh-CN.md)

![FlDash 标志](web/favicon.png)

使用 FlClash 原版 Prism UI 的 Mihomo Web Dashboard。Flutter Web 产物是纯静态文件，浏览器直接访问 Mihomo 标准 REST / WebSocket API。不需要额外后端，也不会安装、启动或管理内核。

## 用 Mihomo 直接部署

可直接使用 [FlDash 最新 Release](https://github.com/Nimbly8836/FlDash/releases/latest) 提供的静态包。建议将控制器绑定到实际需要访问的局域网地址，并将示例 Secret 换为自己的强密码：

```yaml
external-controller: 0.0.0.0:9090
external-ui: ./ui
external-ui-url: https://github.com/Nimbly8836/FlDash/releases/latest/download/dist.zip
secret: "replace-with-your-own-secret"
```

访问 `http://192.168.1.1:9090/ui/`，点击连接状态或 Controller 卡片输入 Secret。`/ui/` 下默认连接当前页面的 Origin。

**更新面板：** 在「设置 → 面板版本与更新」查看当前页面的 FlDash 版本，点击「更新 UI」并确认。Mihomo 会从 `external-ui-url` 下载并替换它托管的面板，不会更新内核或独立静态网站。更新成功后刷新 `/ui/`。如果旧版没有此按钮，首次升级请手动解压新版 `dist.zip` 覆盖 UI 目录。

离线部署时，先[下载 `dist.zip`](https://github.com/Nimbly8836/FlDash/releases/latest/download/dist.zip)，拷贝到 Mihomo 主机并解压到 `external-ui` 指定的目录，确保 `ui/index.html` 存在。CanvasKit 渲染器和图标随包分发；正文字体（Roboto 和按需加载的 Noto 字形）由浏览器从 `https://fonts.gstatic.com/s/` 获取。即使手动部署 ZIP，首次加载或出现未缓存字符时仍需能访问该 CDN，否则文字可能缺失。默认测速 URL 同样需要内核能访问互联网，可在「设置 → 延迟测试 URL」改用局域网测试地址。

> 不要把 HTTP 控制器暴露到公网。HTTP/WS 不会加密 Secret。Dashboard 将已保存的 Secret 保存在当前浏览器的 LocalStorage 中；在共享浏览器上使用后，请删除记录或清除站点数据。

## 独立部署或连接其他 Controller

将 `dist.zip` 解压至静态网站的根目录或任意子目录，以带尾部 `/` 的 URL 访问。静态服务器只需提供文件，不需要路由回退。进入「设置 → 添加 Controller」输入完整的 `http://` 或 `https://` 地址和 Secret，可保存多个 Controller。之后可从桌面侧栏底部或手机顶栏的后端菜单直接切换。

如果 Dashboard 与 Controller 不同源，在 Mihomo 上允许 Dashboard 页面的实际 Origin，例如：

```yaml
external-controller-cors:
  allow-origins:
    - https://dashboard.example.com
  allow-private-network: true # 浏览器访问局域网 Controller 时按需启用
```

HTTPS 页面连接远程 Controller 时，Controller 也需要 HTTPS 和浏览器信任的证书；WebSocket 会自动使用 WSS。浏览器可能额外要求本地网络访问权限。无法调整 CORS、TLS 或权限时，优先通过 Mihomo 自己的 `/ui/` 使用。

## 功能

- **仪表盘**：上传/下载速度、累计流量、实时曲线、连接数、内存（内核提供时）、版本和连接状态。
- **代理**：策略组、节点与提供者共用页顶搜索；多个词命中任一即可。匹配组名显示整组，仅匹配成员时自动展开对应节点。显示设置统一控制隐藏不可用节点、原始顺序、名称或延迟升降序。
- **连接**：域名/IP、规则、链路、实时速率和流量、查看活跃或最近关闭的连接，支持多列多选、按规则或链路正则隐藏、按速度或流量排序。筛选时批量关闭仅针对确认时的匹配连接。
- **规则与日志**：规则及 Rule Provider 更新；日志等级和内容筛选、暂停、恢复与清空显示。
- **设置**：Controller 管理，内核模式、IPv6、Allow LAN、日志等级、TCP 并发、嗅探、进程匹配及代理监听端口的运行时配置，以及深浅主题和动态配色。Web 版主题可跟随浏览器的深浅色偏好，但不能直接读取操作系统的壁纸配色。

## 构建与验收

需要 Flutter **3.50.1 stable**、Python 3 和 `zip`。构建时需要拉取 Flutter 依赖。发布包保留通用 CanvasKit，不包含其他渲染器和正文字体。

```bash
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
bash scripts/build-web.sh
```

- `build/web/`：可直接部署的静态目录。
- `build/dist.zip`：ZIP 根目录直接包含 `index.html`。同一包可以部署到 `/ui/` 或独立静态网站。
- [GitHub Actions](https://github.com/Nimbly8836/FlDash/actions/workflows/web.yml) 为推送和 PR 构建。推送 `v*` 标签后，工作流会自动发布 Release 并上传 `dist.zip`。

真实内核验收（另需 Python Playwright、Chromium 和本地 Mihomo 二进制）：

```bash
python -m pip install playwright # 建议在虚拟环境中运行
python -m playwright install chromium
MIHOMO=/path/to/mihomo python scripts/smoke.py
# 可用 CHROMIUM=/path/to/chromium 指定系统 Chromium
```

测试使用临时目录和回环端口，不改动已有 Mihomo 配置。它让 Mihomo 通过 `external-ui-url` 下载实际 `dist.zip`，用 Chromium 验证同源与跨域连接、桌面与移动布局、Secret 和关键读写操作，并验证只有字体 CDN 可接收浏览器的外部资源请求。

## 参考项目

- [FlClash](https://github.com/concord-net/FlClash)、[FlClash-web](https://github.com/libzonda/FlClash-web)、[Prism UI](https://github.com/chen08209/prism_ui)：页面布局、Web 移植参考和组件库。
- [Mihomo](https://github.com/MetaCubeX/mihomo)：外部内核及标准控制接口。
- [Yacd-meta](https://github.com/MetaCubeX/Yacd-meta)：运行配置和连接排序的功能参考。
- [Zashboard](https://github.com/Zephyruso/zashboard)、[MetaCubeXD](https://github.com/MetaCubeX/metacubexd)：Controller 通信与认证参考。

实现取舍和上游版本见 [架构分析](docs/architecture.md)，许可证见 [第三方声明](THIRD_PARTY_NOTICES.md)。
