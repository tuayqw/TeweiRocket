# Facet 真实信号格实验版（0.2.5-exp.1）

基于开源项目 [huami1314/Facet](https://github.com/huami1314/Facet) v0.2.5
（2026-12-16，GPL-3.0-only，本仓库保留原 LICENSE 与出处）修改的实验分支。
Bundle ID、widget 扩展、entitlements 均保持原版，未做证书适配。

版本号：`MARKETING_VERSION` 保持原版 `0.2.5`（CFBundleShortVersionString
只允许数字分段，不能带 `-exp` 后缀），`CURRENT_PROJECT_VERSION` 改为 `2`，
App 内「关于」页版本显示为 `0.2.5-exp.1` 以便区分。

## 问题

iOS 27 状态栏覆盖（StatusBarOverrides.archive）按条目整体替换。原版改
网络制式（卫星 / 5G UW 等）时写入完整的蜂窝条目，其中信号格字段
`displayValue` / `rawValue` 被写成固定值（未开「蜂窝信号格数」开关时
默认 4 格），系统此后按覆盖值显示，不再跟随真实信号，结果永远满格。

## 实验改动

- 新增配置项 `realBarsExperimental`（默认关，旧配置 JSON 无此键时按关
  解码，兼容已保存配置）。
- 状态栏页面新增开关「真实信号格（实验）」（仅 iOS 27 archive 路径显示），
  附中文说明。
- 开启时，蜂窝条目省略整数条目的信号格字段：
  `displayRawValue`、`displayValue`、`rawValue` 全部不写，
  希望 SpringBoard 自行填入真实格数。
  - 保留 `status = 5`：它是条目激活状态（Wi-Fi 条目同样写 5），
    不是格数；删掉可能导致整个条目失效。
  - `type`（网络制式）、运营商名等字段照常写入。
- 开启时仅选网络制式也能应用：实验开关本身即可触发写入主卡
  `cellularEntry`（原版必须开运营商名或固定格数开关才写）。
- 优先级：实验开关开启时忽略主/副卡固定格数开关的数值；
  副卡条目若因副卡名称/格数开关而存在，同样省略格数字段；
  实验开关本身不会凭空生成副卡条目（避免出现假副卡）。
- 关闭时行为与原版完全一致（固定格数照常写入）。
- 测试：`Tests/StatusBarArchiveTests.swift` 新增
  `checkRealBarsExperimental()`，覆盖实验开时归档不含
  displayValue/rawValue/displayRawValue、仅制式可生成 cellularEntry、
  实验开覆盖固定格数（主+副卡）、实验关保持固定值、旧配置解码默认关。
  本地无 Xcode/Swift 工具链时用 `scripts/test-status-bar.sh` 在
  macOS / CI 上跑。

## 风险与恢复

- 效果**未经真机验证**：系统可能填真实格数，也可能信号格消失、
  显示 0 格、制式不生效，或覆盖被系统规范化。属显示层实验，
  不改基带与真实信号。
- 试之前建议先备份；异常时在 Facet 状态栏页面点
  「恢复原始状态栏」，按提示**立即重启设备、不要刷新 SpringBoard**
  （iOS 27 恢复后刷新会把旧覆盖写回，App 内已有提示）。
- 若信号格消失但制式生效，说明省略字段这条路不通，
  关掉实验开关即回到原版固定格数行为。

## 构建

仓库自带 `.github/workflows/build.yml`（macOS `xcode-27` runner，
`CODE_SIGNING_ALLOWED=NO`），push 到 main / 手动触发即可产出未签名
`Facet_0.2.5.ipa`（及 .tipa）artifact，自行签名安装。
