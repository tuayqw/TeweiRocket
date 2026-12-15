# 特威火箭 Tewei Rocket（iOS）

原创 iOS 代理客户端：SwiftUI 主 App + Packet Tunnel 网络扩展，隧道核心使用开源
sing-box 的 libbox 库（锁定 v1.13.14）。支持扫码导入、订阅 URL、文件、粘贴、
手动添加节点，协议包括 VMess、VLESS、Shadowsocks（ss）、Trojan、SOCKS5（袜5）、
HTTP/HTTPS 代理、Hysteria2。

界面布局借鉴开源软件 FlClash 安卓版的形态（见下文「界面说明」），代码、图标、
文案均为原创，未复制 Shadowrocket 或 FlClash 的代码与素材。

> ## ⚠️ 先看这里：签名与权限（最重要）
>
> - 本工程在 GitHub Actions（macOS）上产出的是**未签名 IPA**
>   `TeweiRocket-unsigned.ipa`。本地开发机是 Linux、没有 Xcode，**没有**在这里
>   编译出 IPA，也没有真机验证过。
> - Packet Tunnel 是 Network Extension 权限：**免费 Apple ID 无法签这种权限**，
>   普通证书（只有 App ID、没有 Network Extension 能力）即使能装上也**连不了**。
> - 必须用**付费 Apple Developer 证书**，或带 **Network Extension
>   （packet-tunnel-provider）+ App Group** 权限的证书自签，扩展才能启动。
> - 签名时主 App 与扩展的 Bundle ID、App Group 必须与证书里开通的一致。
>   工程占位值：主 App `cn.teweikj.teweirocket`，扩展
>   `cn.teweikj.teweirocket.PacketTunnel`，App Group
>   `group.cn.teweikj.teweirocket`。如果你的证书用的是别的 ID，
>   需要改 `project.yml`、`Shared/ProxyNode.swift` 里的 `SharedConstants`
>   和两个 `.entitlements` 文件，再重新构建；只改 IPA 里的 ID 而证书没开通
>   对应 App Group，扩展读不到共享配置（已做 providerConfiguration 兜底，
>   但日志与状态回写会失效）。

## 界面说明（对应 FlClash 安卓版四页）

底部四栏导航，SwiftUI `TabView` + SF Symbols：

| 页面 | 内容 |
| --- | --- |
| 仪表盘 | 顶部出站模式分段切换（规则 / 全局 / 直连）；中央大圆形启动/停止按钮（未连接灰色、连接中转圈、已连接主题色）；下方连接状态与时长、当前节点卡片。上传/下载速率**尚未接入核心统计，如实显示「— 统计未接入」，不编造数字** |
| 代理 | 按协议分组的卡片，节点双列小卡片网格，选中态高亮；延迟按绿（<200ms）/黄（<500ms）/红着色，右上角测速入口。延迟是**TCP 直连握手测量**（手机到节点服务器），不是经代理的延迟；Hysteria2 等 UDP 协议测不出会显示超时。长按节点可看详情、编辑、删除 |
| 配置 | 配置/订阅卡片列表（名称、来源、节点数、更新时间、选中态）；右下角悬浮 **+** 按钮弹出导入菜单：**扫码导入、URL 导入、文件导入、粘贴导入、手动添加**。长按订阅卡片可更新订阅、重命名、删除 |
| 工具 | 外观（跟随系统/浅色/深色）、语言（简体中文）、VPN 状态、引擎日志、备份导出/导入（JSON）、关于与开源许可证 |

视觉为 Material You 式柔和配色、大圆角卡片、浅色背景 + 主题色点缀，
支持深色模式、安全区与动态字体。

## 功能与导入格式

- **扫码导入**：相机扫描二维码（AVFoundation，含相机权限文案与无权限引导）。
- **URL 导入（订阅）**：base64 订阅、明文多行链接、Clash/Mihomo YAML、
  sing-box JSON；同 URL 再次导入会更新原配置。
- **文件导入**：`.txt` / `.conf` / `.json` / `.yaml` 等文本文件。
- **粘贴导入**：多行链接、整段 base64、Shadowrocket/Surge 风格 `.conf`
  的 `[Proxy]` 段、Clash YAML、sing-box JSON。
- **手动添加**：图形化表单，按协议显示字段（UUID/密码/加密方式/alterId/
  flow/传输层/TLS/SNI/ALPN/uTLS 指纹/Reality 等）。
- 链接解析：`vmess://`（v2rayN base64 JSON 与 Xray URI）、`vless://`
  （含 reality/ws/grpc/flow）、`ss://`（SIP002、旧版整段 base64、plugin）、
  `trojan://`、`socks5://` / `socks://`、`http://` / `https://`、
  `hysteria2://` / `hy2://`。解析失败给出中文错误，不崩溃；
  多行导入时坏行不影响其它节点。
- **Clash/Mihomo YAML**：解析 `proxies:` 列表的常见字段
  （ss/vmess/vless/trojan/socks5/http/hysteria2，含 ws-opts/grpc-opts/
  reality-opts/tls/servername/skip-cert-verify 等）。这是极简 YAML 子集解析，
  不支持锚点、合并键等高级语法；`proxy-groups` 与分流规则不导入，
  出站模式用 App 内的规则/全局/直连。
- **出站模式**：
  - 规则：中国大陆域名/IP 直连，其余走节点。用 sing-box 官方远程 rule-set
    （`geosite-geolocation-cn` / `geoip-cn` / `geosite-geolocation-!cn`），
    **首次连接需要下载 rule-set**（直连下载并缓存）；网络到不了
    raw.githubusercontent.com 时规则模式连接会失败，可先用全局模式。
  - 全局：全部走节点（局域网/私有 IP 直连），不依赖 rule-set。
  - 直连：全部直连，不走节点。
- 选中节点转换成 sing-box JSON 写入 App Group 共享容器
  （`current-config.json`），同时备份一份在 VPN 配置的
  `providerConfiguration` 里；通过 `NETunnelProviderManager` 保存并连接。
  扩展运行时扫描 `PlugIns/*.appex` 读取真实扩展 Bundle ID，
  兼容重签名工具改写 ID 的情况。

## 工程结构

```
project.yml                  XcodeGen 工程定义（CI 生成 .xcodeproj）
Shared/                      Foundation-only：节点模型、链接解析、sing-box 配置生成
TeweiRocket/                 SwiftUI 主 App（四栏界面、扫码、存储、VPN 管理）
PacketTunnel/                Packet Tunnel 扩展（libbox 平台接口实现）
Frameworks/                  Libbox.xcframework 由脚本构建后放这里（不随源码分发）
scripts/build-libbox.sh      从官方源码构建 Libbox.xcframework
.github/workflows/build-ipa.yml  macOS 未签名 IPA 构建
Tests/                       解析器自动化测试（swiftc 可跑）
```

## 构建未签名 IPA（GitHub Actions）

1. 把本目录推到你自己的 GitHub 仓库（需要你授权推送，本工程未自动推送）。
2. 打开仓库的 Actions 页，运行 **Build unsigned IPA**（或推送到 main 自动触发）。
3. 工作流会：装 Go 1.24.7 → `scripts/build-libbox.sh` 从
   SagerNet/sing-box **v1.13.14** + sagernet/gomobile **v0.1.12** 构建
   `Libbox.xcframework`（ios + iossimulator，精简标签：
   `with_gvisor,with_quic,with_utls,with_low_memory` 等）→
   XcodeGen 生成工程 → `xcodebuild` ad-hoc 签名构建
   （`CODE_SIGN_IDENTITY="-"`，失败自动回退未签名构建后手动 codesign，
   主 App / PacketTunnel 扩展 / Libbox 框架都带完整签名结构，entitlements
   由 ldid 嵌入（Apple codesign ad-hoc 签名会剥离网络扩展等受限权限），
   方便第三方签名工具重签）→ 打包 `Payload/*.app` 为
   `TeweiRocket-unsigned.ipa` 并上传 artifact（含 SHA-256）。
4. 在 Actions 运行结果里下载 artifact `TeweiRocket-unsigned-ipa`。

本地 macOS 构建：装 Xcode、Go 1.24.7、XcodeGen 后依次运行
`bash scripts/build-libbox.sh`、`xcodegen generate`，再用 Xcode 打开工程；
真机调试需要付费开发者账号并在 Signing 里选好带 Network Extension 的描述文件。

## 签名与安装

1. 准备带 **Network Extension（packet-tunnel-provider）+ App Group** 权限的证书
   与描述文件（付费 Apple Developer 账号在开发者后台给 App ID 与扩展 ID
   分别开通 Network Extensions 和 App Groups 能力）。
2. 用你惯用的签名工具（如自签工具/证书签名流程）给
   `TeweiRocket-unsigned.ipa` 签名（IPA 已 ad-hoc 签名，带完整签名结构，
   工具只需替换证书）：主 App 与扩展（插件）都要签，保留原 entitlements
   （`packet-tunnel-provider` 与 App Group），不要用智能压缩/瘦身删文件，
   也不要改 Bundle ID（改了 App Group 与扩展 ID 对不上，VPN 会 permission denied）。
3. 安装到 iPhone 后首次打开：到「配置」页点 + 导入节点 →
   「代理」页选中节点 → 「仪表盘」选模式点大圆按钮 →
   系统弹出 VPN 配置添加确认，允许后开始连接。

## 首次连接测试清单

1. 先用**全局**模式 + 一个确定可用的节点小流量测试（打开网页看出口 IP）。
2. 再切**规则**模式：首次会下载大陆 rule-set，稍等片刻；
   国内站点应直连、国外站点走节点。
3. 连不上时到「工具 → 引擎日志」看 sing-box 日志与扩展状态；
   常见原因：证书没有 Network Extension 权限、App Group 不一致、
   节点本身不可用、规则模式 rule-set 下载失败。
4. 切换节点/模式后需要断开再重新连接才会生效。

## 本地验证（已做 / 未做）

已做（Linux + Swift 6.1.2 工具链）：

- 解析器自动化测试 35 项全部通过：vmess/vless/ss（SIP002/旧版/plugin）/
  trojan/socks5/http/https/hysteria2 样例链接、base64 订阅、多行容错、
  Shadowrocket conf、Clash YAML、sing-box JSON、坏链接中文报错、
  三种模式的 sing-box 配置生成。运行 `bash Tests/run-parser-tests.sh`。
- 全部 Swift 源码通过 `swiftc -parse` 语法检查；
  plist/entitlements/YAML/JSON 语法检查见 `scripts/validate.py`。
- libbox API 签名依据上游 v1.13.14 源码（`experimental/libbox`）与
  gomobile v0.1.12 的 ObjC 生成规则核对。

未做（如实说明）：

- **没有在 macOS/Xcode 上真实编译过**，CI 首次运行可能暴露签名、链接或
  API 细节问题；构建脚本会在日志打印生成的 `Libbox.objc.h` 协议头便于对照修正。
- 没有真机验证：扫码、VPN 连接、真实节点流量、规则模式 rule-set 下载、
  扩展内存占用都未在 iPhone 上测过。
- 流量速率统计未接入；延迟为 TCP 直连测量，非代理内延迟。

## 许可证

- 本工程原创代码以 MIT 授权（见 `LICENSE`）。
- 隧道核心 sing-box / libbox 为 GPL-3.0-or-later，构建时从官方仓库拉取，
  见 `THIRD_PARTY_NOTICES.md`。分发包含 libbox 的 IPA 时需遵守 GPL 要求
  （提供对应源码等）。
- 界面形态借鉴 FlClash（GPL-3.0）与 Shadowrocket 的功能概念，
  未复制其代码、图标或素材。
