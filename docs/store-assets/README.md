# 带狗去（DogWalk）App Store 上传素材清单

制作日期：2026-12-14。全部原图由 iOS 27 / watchOS 27 模拟器在 `--store-demo-fixtures` 隔离内存夹具中真实渲染抓取（零真实私人数据、零伪造结果），经离线渲染管线排版并逐张校验为 **8-bit sRGB PNG、无 Alpha / 无 tRNS 透明通道**。

## 对照 App Store Connect 上传

| App Store Connect 位置 | 本地目录 / 文件 | 像素规格与数量 |
| --- | --- | --- |
| 带灵动岛的 iPhone（6.9 英寸大显示屏） | `screenshots/iphone-69/01_…png` 至 `06_…png` | `1320×2868`，6 张 |
| 带灵动岛的 iPhone（6.3 英寸中等显示屏） | `screenshots/iphone-63/01_…png` 至 `06_…png` | `1206×2622`，6 张 |
| Apple Watch（Ultra / 49mm） | `screenshots/apple-watch/01_…png` 至 `03_…png` | `422×514`，3 张（满屏原生界面） |

> **请勿上传** `screenshots/contact-sheet.png` 与 `screenshots/manifest.json`（仅用于本地总览审阅与 SHA-256 核验）。

## 展示顺序（iPhone 6 张）

1. **01_今日遛狗总览**：Apple WeatherKit 防烫爪提示、每日目标进度圆环、一键开遛与随手记尿便。
2. **02_实况轨迹与打点**：中国大陆精准纠偏实况 GPS 地图、尿尿/便便/社会化单手大按钮打点与 Apple Watch 联动。
3. **03_城市足迹与旅行**：常去公园自动聚类、家坐标标注与远途旅行归档。
4. **04_运动与排泄统计**：周/月趋势图表、多狗筛选与便便 1–7 性状分布。
5. **05_幼犬成长与社会化**：11 周龄幼犬保护上限、体重成长曲线与 16 周黄金社会化进度。
6. **06_AI界面自由定制**：零服务器与 MCP，一键复制提示词并粘贴 AI 返回 JSON 定制整套配色与布局。

## 复现渲染

```sh
./tools/store-artwork/render.sh \
  --devices iphone-69,iphone-63 \
  --raw-dir .build/store-assets/raw \
  --watch-dir .build/store-assets/raw/apple-watch \
  --output-dir docs/store-assets/screenshots
```
