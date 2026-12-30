# Worthly（衡值）

一款极简、冷静、零说教的跨平台个人记账应用（Flutter · iOS / Android）——通过**日常视觉体量比例尺、隐形 4 档触觉重量、定期订阅年化**让人直观感受到支出的真实额度；不设繁重的待复盘任务队列，只需在翻账单或看月度「大额 Top 5 / 高频小额」时**随手标出少数「不值」的消费**，并实时等值对照到你自己的**心愿清单**。

## 核心特性（V1.0 · Phase 0 ~ Phase 3 全量落地）

- **极简普鲁士靛蓝视觉系统**：Porcelain Scale（浅色）与 Midnight Prussian（深色）双模式，全局等宽数字排版。
- **2~3 秒极速记账**：启动直达可选、时段智能预选分类、12 分类一屏铺开、`今天/昨天/前天`、支出/收入切换、键盘算式与「再记」连记、一句话多笔解析、4 档隐形触觉反馈。
- **轻通道补录与批量导入**：
  - **微信 / 支付宝 CSV 纯本地解析**（Isolate 后台解码 UTF-8 / GB18030，双层去重防重复，自动识别连续 2 月同商户扣款并推荐转为每月定期）；
  - **系统快捷指令 & 小组件深链**（已配置 Android/iOS `worthly://quick-add`、`worthly://quick-entry`、`worthly://voice-entry` 1 秒预填确认）。
- **定期与订阅管理**：记账抽屉 1 键切换 `单次 / 每月 / 每年`，扣款日本地幂等自动补账（含月末 28/29/30/31 钳位），修改金额或暂停不影响历史流水，顶部直观展示月均与年化总额。
- **日常视觉体量账单**：纯白按日分组比例尺账单流 + 严格线性面积图（Treemap）+ 一键退款冲销 + 自定义月度预算（支持「不设预算」）。
- **统计轻核对、心愿对照与高清脱敏长图**：零红点作业感；心愿等值 Hero Card、客观环比差额、大额支出 Top 5 与高频小额 1 键标不值、`RepaintBoundary` 3x DPI PNG 导出分享（内置隐私隐藏金额开关）。
- **数据主权与可选增量云同步**：全量 JSON 备份/LWW 恢复、UTF-8 BOM CSV 明细导出、清空本地数据；内置 Local-First 增量 `Pull/Push` 同步引擎（含匿名合账、软删除墓碑防复活、跨设备定期账期去重）及可直接部署的 Supabase SQL 脚本 [`supabase/migrations/001_worthly_sync.sql`](./supabase/migrations/001_worthly_sync.sql)。

## 文档导航

完整产品与技术设计文档位于 [`docs/`](./docs/)：

- [docs/README.md](./docs/README.md) — 定位与决策清单
- [docs/01-PRD.md](./docs/01-PRD.md) — 产品需求文档
- [docs/02-UX-DESIGN.md](./docs/02-UX-DESIGN.md) — 交互与视觉设计规格
- [docs/03-DATA-MODEL.md](./docs/03-DATA-MODEL.md) — 数据模型、状态机与核心算法
- [docs/04-TECH-ARCHITECTURE.md](./docs/04-TECH-ARCHITECTURE.md) — 技术架构与路线图

## 本地运行与测试

```bash
flutter pub get
dart run build_runner build
flutter analyze
flutter test
flutter run
```

## 发版与用户更新

推送语义化版本 Tag 后，[`.github/workflows/release.yml`](./.github/workflows/release.yml) 会自动执行静态分析、单测、编译 Android APK（含 `arm64-v8a` 与通用包）、生成 `SHA256SUMS.txt` 与 `version.json` 并发布到 GitHub Releases：

```bash
git tag v1.0.1
git push origin v1.0.1
```

应用内「我的 → 关于与更新」支持 24 小时静默检查、跳过指定版本、以及自动解析 GitHub Releases 或自定义静态 `version.json`（若仓库保持 Private，可将生成的 `version.json` 与安装包托管到公开分发源并在应用内填写更新源地址）。

> **Android 覆盖升级提示**：为确保多次自动构建出的 APK 支持直接覆盖安装不冲突，建议在 GitHub 仓库 Secrets 中配置固定签名密钥：`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`（未配置时默认回退 debug 签名便于测试）。

