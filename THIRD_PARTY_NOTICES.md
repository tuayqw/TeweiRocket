# 第三方开源说明

## sing-box / libbox（隧道核心）

- 项目：sing-box（SagerNet/sing-box），iOS 集成库为其 `experimental/libbox`。
- 本工程锁定版本：**v1.13.14**，用 sagernet/gomobile **v0.1.12** 在构建时
  从官方仓库 https://github.com/SagerNet/sing-box 拉取源码编译为
  `Libbox.xcframework`，不随本源码包分发预编译产物。
- 许可证：GNU General Public License v3.0 or later（GPL-3.0-or-later），
  版权归 nekohasekai / SagerNet 及其贡献者。完整许可证文本见上游仓库
  `LICENSE` 文件。
- 分发包含 libbox 的 IPA 时，须遵守 GPL：向接收者提供对应版本的
  sing-box 源码（或获取方式）与许可证文本。
- 构建标签精简说明见 `scripts/build-libbox.sh` 注释；
  规则模式用到的远程 rule-set 来自 SagerNet/sing-geoip 与
  SagerNet/sing-geosite 仓库，运行时下载。

## 界面形态参考

- FlClash（https://github.com/chen08209/FlClash ，GPL-3.0）：
  本工程借鉴其安卓版的四栏布局与交互形态（仪表盘/代理/配置/工具、
  中央大圆按钮、卡片式节点网格、悬浮导入按钮），
  未复制其代码、图标、素材或文案，SwiftUI 实现为原创。
- Shadowrocket：仅参考「扫码/手动导入多协议节点」的功能概念，
  未复制其名称、图标、界面或专有代码。

## 其它

- App 图标为本工程原创绘制（几何火箭图形），未使用第三方素材。
- 系统框架（SwiftUI、NetworkExtension、AVFoundation 等）为 Apple SDK。
