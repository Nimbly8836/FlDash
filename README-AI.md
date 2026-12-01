# 项目目标：FlClash Dashboard

实现一个基于 FlClash 原版 UI 的 Mihomo Web Dashboard，使其能够作为纯静态网页，通过 Mihomo 的 `external-ui` 和 `external-ui-url` 直接部署。

## 一、参考项目

- FlClash：https://github.com/concord-net/FlClash
- FlClash-web：https://github.com/libzonda/FlClash-web
- Mihomo：https://github.com/MetaCubeX/mihomo
- Zashboard：https://github.com/Zephyruso/zashboard
- MetaCubeXD：https://github.com/MetaCubeX/metacubexd

优先分析 FlClash-web 的源码，在现有 Flutter Web 实现的基础上进行改造。参考 Zashboard 和 MetaCubeXD 的 Mihomo API 通信实现，而不是参考它们的 UI 设计。

检查上游项目许可证，保留必要的版权声明。

## 二、核心设计原则

1. 最大限度保留 FlClash 原版的 UI、布局、组件、交互和 Material Design 3 / Material You 设计语言。
2. 优先复用现有代码，不要重新实现已经存在的 UI 组件。
3. 将 FlClash 原有的内核通信层替换为标准 Mihomo REST API 和 WebSocket API。
4. 最终产物必须是纯静态网页。
5. 不需要独立后端，不需要 Docker，不需要 Node.js 服务，不需要额外的 Go 服务。
6. 不内嵌、不启动、不管理任何 Mihomo 内核进程。
7. 不修改 Mihomo 源码，不依赖任何非标准 API。
8. 避免过度设计、过度抽象以及不必要的防御性编程。

## 三、最终使用方式

必须支持通过如下 Mihomo 配置直接运行：

```yaml
external-controller: 0.0.0.0:9090
external-ui: ./ui
external-ui-url: "https://github.com/Nimbly8836/FlDash/releases/latest/download/dist.zip"
secret: "your-secret"
```

用户启动 Mihomo 后，直接访问：

```text
http://192.168.1.1:9090/ui/
```

即可使用完整的 Dashboard，无需启动其他服务。

同时支持独立静态网站部署，以及连接远程 Mihomo External Controller。

## 四、架构改造

首先分析 FlClash 和 FlClash-web 中以下部分：

- UI 组件与页面结构
- 状态管理
- 内核通信层
- Flutter 平台相关代码
- Go 后端依赖
- 本地文件系统依赖
- 配置管理逻辑

在尽量不修改 UI 层的前提下，建立统一的 Mihomo API Client，替换现有内核通信实现。

目标架构：

```text
FlClash Flutter Web UI
          ↓
Existing State Management
          ↓
Mihomo API Client
     ↓          ↓
 REST API    WebSocket
     ↓          ↓
   External Mihomo Core
```

优先沿用原有状态管理方案，不要无理由替换框架或重构整个项目。

## 五、功能要求

### Dashboard

- 实时上传、下载速度
- 累计上传、下载流量
- 实时流量曲线
- 内存占用（内核支持时）
- 活跃连接数
- Mihomo 内核版本
- API 连接状态

### 代理与策略组

- 展示所有代理节点
- 展示所有策略组
- 切换策略组节点
- 单节点延迟测试
- 策略组延迟测试
- 节点搜索、排序、过滤
- 展示节点协议类型和延迟
- 展示 Proxy Provider
- 更新 Proxy Provider
- 保留 FlClash 原有的节点卡片设计

### 连接管理

- 实时连接列表
- 上传、下载速度
- 连接流量
- 目标域名与 IP
- 命中规则
- 代理链路
- 搜索和过滤连接
- 关闭单个连接
- 关闭全部连接

### 规则管理

- 展示当前规则
- 展示 Rule Provider
- 更新 Rule Provider
- 规则搜索与过滤

### 日志

- 实时日志
- 日志等级筛选
- 日志搜索
- 暂停与恢复
- 清空当前显示日志

### 内核配置

使用 Mihomo 标准 API 支持的功能，包括：

- Rule / Global / Direct 模式切换
- Allow LAN
- IPv6
- Log Level
- 其他可以通过标准 API 修改的配置

所有功能以实际 Mihomo API 能力为准。

## 六、移除不兼容功能

移除或隐藏依赖本地运行环境的功能：

- 内核进程启动和停止
- 内核下载安装
- 本地订阅文件管理
- 本地 YAML 文件管理
- 系统代理
- 本地 VPN 服务
- 原生平台权限申请
- 应用分流
- 桌面系统托盘
- 原生应用自动更新
- 其他依赖 FFI、MethodChannel、本地文件系统或 FlClash 专用后端的功能

如果某项功能无法通过 Mihomo 标准 API 实现，直接隐藏或移除，不要为了保留该功能而引入额外的后端，也不要使用模拟数据假装功能可用。

## 七、API 连接管理

参考 Mihomo 官方 API 文档以及 Zashboard 的实际实现。

支持：

- 自动识别当前页面所在的 Mihomo External Controller
- 手动设置远程 Controller 地址
- Secret 认证
- 多个 Controller 配置保存与切换
- 使用浏览器 LocalStorage 或现有 Web 兼容存储方案持久化设置
- WebSocket 自动重连
- HTTP / HTTPS
- WS / WSS

当页面通过 Mihomo 的 `/ui/` 路径访问时，默认使用当前页面的 Origin 作为 API 地址。

正确处理跨域、HTTPS 混合内容及 WebSocket 认证问题，不引入额外的反向代理服务作为必要依赖。

## 八、UI 与交互要求

FlClash 的设计是本项目的核心价值。

必须尽可能保留：

- Material Design 3
- Material You 动态主题
- 原有配色体系
- 深色和浅色主题
- 圆角与卡片样式
- 节点卡片
- 原有导航布局
- 图标体系
- 页面过渡动画
- 响应式布局
- 桌面端和移动端适配

不要将其改造成常见的 Admin Dashboard。

不要引入 Ant Design、Element Plus、shadcn/ui 或其他会改变原版视觉风格的组件库。

最终效果应该像是 FlClash 官方推出了一个 Web Dashboard 版本，而不是一个模仿 FlClash 的第三方后台管理系统。

## 九、构建与部署

最终使用 Flutter Web Release 构建生成静态文件。

要求：

- 支持部署在 `/ui/` 等非根路径下。
- 正确处理 base href、静态资源路径和页面路由。
- 不依赖服务器端路由回退。
- 不依赖第三方 CDN。
- 字体、图标、Flutter 渲染资源等运行时依赖应尽可能随构建产物分发。
- 支持离线局域网环境访问。
- 构建产物可以直接打包成 `dist.zip`。
- ZIP 解压后应直接包含 `index.html` 和其他静态资源，避免多余的外层目录。
- 提供 GitHub Actions 自动构建和发布 Release。

## 十、开发流程

不要立即开始大规模重构。

首先阅读相关项目的源码，输出：

1. FlClash-web 现有架构分析。
2. UI 与内核通信层之间的依赖关系。
3. 可以直接复用的模块。
4. 需要替换的模块。
5. 需要移除的模块。
6. 最小化改造方案。
7. 具体的实施步骤与验收标准。

然后直接实施改造，优先完成最小可用版本：

第一阶段：成功构建纯静态 Flutter Web 应用，并连接真实 Mihomo API。

第二阶段：实现 Dashboard、代理节点展示、策略组切换和延迟测试。

第三阶段：完成连接、规则、日志和配置管理。

第四阶段：恢复和完善原版 FlClash 的视觉细节、响应式布局及动画。

第五阶段：测试实际 Mihomo external-ui 部署方式，完成自动构建和 Release 发布流程。

## 十一、验收标准

- 可以直接作为 Mihomo external-ui 使用。
- 无任何额外后端服务。
- 不修改 Mihomo 内核。
- 使用真实 Mihomo API，而非模拟数据。
- 在 `/ui/` 路径下正常运行。
- 在局域网无互联网连接的环境下正常使用。
- 支持带 Secret 的 Mihomo Controller。
- 支持桌面和移动浏览器。
- UI 与原版 FlClash 尽可能保持一致。
- 代码简洁、易于维护，尽可能减少与上游源码的差异，方便未来同步上游更新。

实现过程中优先解决实际问题，不要为假想需求增加复杂度。以源码和实际运行结果为准，不要凭空假设上游项目的实现细节。
