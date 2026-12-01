# 架构分析与实施记录

## 上游现状与依赖

- **FlClash-web `316ac86`**：仓库通过子模块固定 FlClash `deba70d`。`scripts/prepare_web.py` 在编译前应用 `overlay/`，将 `dart:io`、FFI、原生插件、Drift 等入口重写为 Web shim。`web_shim/js_bridge.dart`、`vfs.dart` 和 `web_core_bridge.dart` 适配浏览器文件、进程和 RPC 行为；`overlay/core/web_server.go` 与 `overlay/core/cmd/flclash-web/main.go` 提供配套服务。虽然页面用 Flutter Web 编译，但原有功能需要 Go 服务和内嵌内核，不能把其 Flutter 输出直接放进 Mihomo 的 `/ui/`。
- **FlClash `deba70d`**：`application.dart`、`pages/home.dart` 和 `views/` 构成页面与导航，`providers/` 使用 Riverpod。流量、代理切换、延迟、配置等操作通过 provider/action 调用 `core/controller.dart` 的专用接口；启动由 `main.dart` 和 `bootstrap.dart` 管理。原版代理卡片还读取本地 profile、使用全局测量器及本地代理管理动作。配置管理与 Drift、YAML 文件和本机内核生命周期有依赖，不能整体移植。
- **API 参考**：核对了 Mihomo 官方 [API 文档](https://wiki.metacubex.one/en/api/) 与 [v1.19.34 的路由源码](https://github.com/MetaCubeX/mihomo/tree/v1.19.34/hub/route)。参考 Zashboard `a35833e` 的 `src/api/clash.ts` 和 MetaCubeXD `747de39` 的 `packages/ui/composables/useWebSocket.ts`，不使用两者的 UI 或模拟数据。

## 最小化改造

| 处理方式 | 模块 |
| --- | --- |
| 直接复用 | FlClash 的图标与延迟配色、响应式仪表盘密度、Prism UI 的侧栏/底栏、主题、卡片、曲线与按压动效；保留 Riverpod。 |
| 适配 | 原版的流量卡片用 Mihomo 数据替代本地内核 provider；节点卡片保留圆角、选中标记和协议/延迟布局，把选择和测速接到 API。 |
| 替换 | `lib/api/mihomo.dart` 统一处理 REST、Bearer 认证和带 token 的 WebSocket；`lib/state.dart` 管理 Controller、实时数据和设置；`lib/main.dart` 提供无原生启动流程的 Web 导航。 |
| 不移植 | Go 后端、自定义 RPC、VFS、Drift、本地订阅/YAML、内核生命周期、系统代理、VPN、应用分流、原生权限/托盘/更新。 |

保留上游文件的视觉逻辑，替换其应用专用 provider 和本地操作，不在静态包中携带一整套从不使用的 Web shim。`packages/prism_ui/` 固定在上游子模块版本 `cae9a43`；唯一源码兼容补丁是为 Flutter Web 的 `pushClipRSuperellipse` 显式传入 `clipBehavior`。升级上游时可按该版本比较源文件和本项目的适配。

## 数据流与验收

| 阶段 | 实现 | 验收 |
| --- | --- | --- |
| 静态连接 | `/version` 验证认证；`/ui/` 首次默认同源；远程地址和 Secret 保存在浏览器。 | 用真实 Mihomo 验证拒绝未认证请求、存储后刷新继续连接、跨域配置后独立页面可用。 |
| Dashboard / 代理 | `/traffic`、`/connections`、`/memory` 流；`/proxies`、`/group/{name}/delay`、`/providers/proxies`。 | 确认流数据和版本来自内核；选中策略节点后读取 `/proxies` 核实；使用局域网目标实际测速。 |
| 连接 / 规则 / 日志 / 配置 | 按连接快照间隔计算每条连接速率；`DELETE /connections[/{id}]`；`/rules`、`/providers/rules`、`/logs`、`PATCH /configs`。 | 浏览器用真实流和 REST 完成规则读取、Provider 更新、连接关闭与配置修改。 |
| 视觉 | 桌面侧栏、移动底栏、响应式卡片、Material 3 控件与原版 Prism 视觉。 | 用 Chromium 桌面及窄屏视口走查导航与仪表盘。 |
| 发布 | Release 构建，用相对 base 打包，通用 CanvasKit 与图标本地分发，正文字体由浏览器按需从 CDN 获取。 | 真实 Mihomo 下载和解包后访问 `/ui/`；仅允许外部字体请求并核验下载；重启内核验证 WS 重连。推送标签可触发 Release。 |

自动验收入口：`flutter test` 及 `scripts/smoke.py`。WebSocket 只在 `/version` 返回可用版本后连接；切换 Controller 会释放旧订阅。切到后台时释放实时流，恢复可见时重新连接；首页每 3 秒只保留连接摘要，连接页才按秒计算每条连接的速度。流量图保留最近 60 个采样，日志页最多保留 500 条（每条最多显示 4096 个字符及省略号）；配置修改只作用于正在运行的内核，不写会在重启时重新读取的 YAML 文件。
