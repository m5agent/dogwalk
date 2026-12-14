# 带狗去（DogWalk）— 遛狗、旅行、记录

一个本地优先、手表与手机双端联动的 iOS / watchOS 应用：专为记录带狗狗散步的 GPS 轨迹、时长、沿途排泄、社会化进度、体重变化与狗狗旅行日记而设计，并原生开放给个人 Agent 自由读取。

## 核心特性

- **Apple Watch + iPhone 三模式记录与健康保护**
  - **双端联动（主力）**：手表开启 `HKWorkoutSession` 与路线记录，实时镜像同步到 iPhone 锁屏实时活动 / 灵动岛，两端均可一键记尿/便/社会化/喝水/暂停，结束遛狗带二次确认防误触。
  - **护 VO2 Max 写入模式**：默认以「其他体能训练（`.other`）」写入 Apple 健康，照常闭合活动圆环、记心率与 GPS 路线，但避免狗狗闻草皮走走停停拉低主人的有氧适能（VO2 Max）；也可随时切换为「户外步行」或「仅本机保存」。
  - **忘关遛狗保护**：回到家停留超 8 分钟或长时间静止超 10 分钟，iPhone 与 Watch 自动提醒是否结束遛狗，防止把回家躺沙发也录进轨迹。
  - **手表独立（不带手机）与手机独立（不戴表）**：手表支持双频 GPS 离线队列回传，手机支持后台 CoreLocation 轨迹记录及从 Apple 健康补录历史步行。
- **温馨视觉主题与 Agent 声明式界面编排**
  - 内置 4 套治愈系主题（**暖阳草坪**、**燕麦奶咖**、**星夜 Ultra**、**落日海岸**）与 3 档卡片圆角，搭配时段问候、暖纸感卡片与圆环进度条。
  - **安全声明式界面接口（`ui_layout.json`）**：用户可手动或在个人 Agent 协助下通过 `dogwalk-mcp` 的 `get_ui_layout` / `propose_ui_layout` 编排 iPhone 首页模块顺序、主题、每日 Agent 贴士卡以及 Apple Watch 快捷按钮、默认屏与置顶社会化项（纯数据 JSON 草案，经 App 内确认后立即同步手机与手表，完全符合 App Store 规范）。
- **出门贴心工具与完整统计分享**
  - **出门气温与地面防烫爪微提示**：接入免费免注册 Open-Meteo 实时气象，结合日照估算柏油路面温度，针对夏日高温提供烫爪与雨天提示（可在设置随时关闭）。
  - **3:4 遛狗分享卡片与周/月统计**：内置 4 种高颜值 3:4 分享海报（支持「隐藏真实地点 / 抽象路线模式」保护家庭住址隐私），以及按周/月/全部/按狗筛选的 Swift Charts 统计与便便 1–7 性状分布。
  - **单次遛狗随手拍 & 就诊 1 页摘要**：遛狗详情页可直接附加随手拍照片；狗狗档案页支持一键导出近 14 天肠胃排便与体重 1 页长图给兽医。
- **快捷指令、锁屏组件与手表表盘复杂功能**
  - 内置全套 `App Intents`（开始遛狗、结束遛狗、记尿尿、记便便、记体重、查今日摘要/上次便便时间）与中文 Siri 短语。
  - 支持 iPhone 操作按钮、Apple Watch Ultra 操作按钮（`StartWorkoutIntent`）、控制中心 `ControlWidget`、iPhone 桌面与锁屏小组件（圆形/矩形/行内）、Apple Watch 表盘复杂功能（`DogWalkWatchWidgets`）与 NFC 贴纸自动化。
  - 排泄事件 `walkID` 可空：既可在遛狗中打点在轨迹上，也可平时在家/阳台独立随手记。
- **主角是狗：科学保护、足迹地图与旅行日记**
  - 幼犬保护模式（按每月龄 5 分钟单次上限，超量手表与手机双重提醒防过载）与成犬按品种能量等级目标；7 大类 40 项社会化清单与 3–16 周黄金窗口期提示。
  - 全轨迹叠加地图 + 自动地点聚类 + 离家超过 30 km 自动建议生成旅行日记。
- **多人遛狗预留与 Agent 开放生态（L0–L3）**
  - 原生支持多遛狗人署名、`.dogwalk` 与标准 GPX 1.1 导入导出及自动去重。
  - 零账号、零服务器：支持授权任意本地/iCloud Drive/NAS 文件夹作为 Agent 同步目录（原子写出 `llms.txt`、`manifest.json`、`index.json`、`ui_layout.json`、`walks/*.json/.md/.gpx`、`stats/daily.json`），默认开启家附近 200 m 隐私区脱敏。
  - 配套纯 Python 零依赖开源 MCP Server（`tools/dogwalk-mcp/dogwalk_mcp.py`，共 11 个工具），只读查询全部数据，写入类工具（`propose_entry`、`propose_ui_layout`）均仅向 `inbox/` 提交草案待用户在 App 内确认。

## 工程结构

```
dogwalk/
├── Packages/DogWalkCore/      # 共享领域模型、L0 Open Format、主题/布局规范、气象/统计/防忘关引擎、GPX 1.1 与单测
├── DogWalk/                   # iOS 26+ 主应用（SwiftUI + SwiftData + 主题系统 + WatchConnectivity + App Intents）
├── DogWalkWatch/              # watchOS 26+ Apple Watch 伴随端（HKWorkoutSession + Ultra 操作按钮 + 声明式手表布局）
├── DogWalkWidgets/            # Live Activity / 灵动岛 + 控制中心 ControlWidget + 桌面与锁屏小组件
├── DogWalkWatchWidgets/       # watchOS 表盘复杂功能（圆形 / 矩形 / 行内 / 边角）
├── Config/                    # 4 个 Target 的 Info.plist 与 Entitlements
├── design/icon/               # 浅色户外松绿 + 深色 Ultra 暗钛橙极简 SVG 源稿与预览
├── tools/dogwalk-mcp/         # 伴随本地 MCP Server（11 个工具：全量只读查询 + inbox 数据/布局草案投递）
└── docs/DESIGN.md             # 总体设计文档
```

## 运行与验证

1. 用 Xcode 27+ 打开 `DogWalk.xcodeproj`，为 `DogWalk`、`DogWalkWatch`、`DogWalkWidgets`、`DogWalkWatchWidgets` 选定自己的开发 Team（并确认 App Group `group.com.yunxuanwu.dogwalk` 与 HealthKit 权限）。
2. 运行核心单测：
   ```bash
   cd Packages/DogWalkCore && swift test
   ```
3. 启动本地 MCP Server（指向 App 授权的同步目录，例如 iCloud Drive 中的 `DogWalk-Agent`）：
   ```bash
   python3 tools/dogwalk-mcp/dogwalk_mcp.py ~/Library/Mobile\ Documents/com~apple~CloudDocs/DogWalk-Agent
   ```
