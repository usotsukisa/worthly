# 04 · 技术架构与 MVP 开发路线图（Technical Architecture & Roadmap）

> **架构目标**：以 **Flutter** 打造 60/120fps 极简顺滑的双端一致体验；以 **Local-First（本地优先）** 保证免登录零延迟与数据隐私；随着取消繁重的强制复盘引擎，整体工程复杂度显著降低，可在 **6~7 周**内高质量交付 V1.0。

---

## 1. 总体系统架构

```mermaid
flowchart TB
    subgraph Client["Flutter 客户端 (iOS / Android · Local-First)"]
        UI["表现层 (UI & CustomPainter)\n比例尺账单流 / Treemap / 统计轻核对 / 订阅管理"]
        Haptics["感官引擎\nMagnitudeHapticsService\n(iOS CoreHaptics / Android VibrationEffect)"]
        State["状态与领域层 (Riverpod + UseCases)\n定期入账引擎 / 心愿匹配引擎 / 本地正则解析"]
        Import["本地账单解析 Isolate\n微信 UTF-8 / 支付宝 GB18030 + 双层去重"]
        DB[("本地数据库 (Drift / SQLite)\n单事实源 + sync_outbox 变更队列")]
        STT["系统原生语音识别\n(iOS SFSpeech / Android SpeechRecognizer)"]
    end

    subgraph Cloud["可选云服务层 (仅登录后或主动使用 AI 解析时触发)"]
        Auth["身份认证服务\n(手机号/Apple/邮箱登录)"]
        SyncAPI["增量同步服务\n(Cursor Pull / Idempotent Push)"]
        AIProxy["AI 轻量结构化代理\n(文本 → 多笔账单 JSON Schema)"]
        PG[("PostgreSQL\n用户同步表 + Server Seq")]
        LLM["外部大模型 API"]
    end

    UI --> State
    UI --> Haptics
    STT --> State
    Import --> DB
    State <--> DB
    State -. "可选: 登录后静默同步" .-> Auth
    State -. "Pull / Push 增量变更" .-> SyncAPI
    SyncAPI <--> PG
    State -. "可选: 仅发送当前一句话文本" .-> AIProxy
    AIProxy --> LLM
```

---

## 2. Flutter 客户端分层与核心选型

### 2.1 Feature-First 分层目录结构
```text
lib/
├── core/
│   ├── theme/              # 普鲁士靛蓝 Porcelain Scale / Midnight Prussian Tokens, tabularFigures
│   ├── database/           # Drift 表定义 (含 recurring_rules)、Migration、DAOs、UUIDv7
│   ├── haptics/            # 4 档无感触觉震动服务与原生 MethodChannel 轻桥接
│   └── utils/              # 整型「分」格式化、幂函数比例尺公式、账期日期计算
├── features/
│   ├── quick_entry/        # 2~3 秒极速记账抽屉 (含单次/每月/每年) + 语音/一句话草稿卡
│   ├── ledger/             # 极简按日比例尺账单流 + 5pt 结构条 + Squarified Treemap
│   ├── insights/           # 月度统计页 + WishlistMappingEngine + 大额 Top 5 / 高频轻核对 + 长图分享
│   ├── recurring/          # 定期与订阅管理页 + 启动幂等自动入账引擎 + 月均/年化计算
│   ├── wishlist/           # 心愿清单管理 + 主心愿切换 + 「已购入」原子入账闭环
│   ├── import_csv/         # 微信/支付宝 CSV Isolate 本地解析 + 双层去重 + 重复扣款识别
│   ├── onboarding/         # 2 步极速冷启动（月预算 + 首个心愿）
│   └── sync_account/       # 可选登录、匿名数据合并、后台增量云同步
└── main.dart
```

### 2.2 关键技术栈选型

| 能力领域 | 选型方案 | 选型理由 |
| :--- | :--- | :--- |
| **跨平台框架** | **Flutter 3.x (Impeller)** | 比例尺、面积图、排版与双端微交互像素级一致，彻底消除首次着色器卡顿。 |
| **状态管理** | **Riverpod (`riverpod_annotation`)** | 与 Drift 流式 `watch()` 结合，在「账单」或「统计」页任一处轻点标 `不值`，顶部比例尺与心愿对照卡零延迟同步重算。 |
| **本地数据库** | **Drift (SQLite)** | 类型安全、编译期 SQL 校验、原生唯一约束保证 `recurring_rules` 幂等补账万无一失。 |
| **路由导航** | **go_router** | 声明式管理 4 Tab（`账单 / 统计 / 心愿 / 我的`）、Onboarding、以及小组件/快捷指令 Deep Link。 |
| **视觉可视化** | **原生 `CustomPainter`** | 比例尺细线与严线性 Squarified Treemap 轻量零依赖，120Hz 满帧渲染。 |
| **分级震动** | **`HapticFeedback` + 原生轻桥接** | 常规 3 档用 Flutter 内置接口，大额沉重双震通过 ~60 行 Swift (`CoreHaptics`) / Kotlin (`VibrationEffect`) 实现，旧机平滑降级。 |
| **CSV 解析** | **`charset` + `csv` + `Isolate.run`** | 完整兼容支付宝 GB18030/GBK 与微信 UTF-8，千行年度账单后台解析不卡 UI。 |
| **长图导出** | **`RepaintBoundary` + `share_plus`** | 高 DPI 离屏渲染月度卡片，支持一键切换「隐藏具体金额」隐私模式。 |

---

## 3. Local-First 与可选云同步协议

- **零登录可用**：所有记账、订阅自动入账、统计轻核对、心愿单与 CSV 导入均纯本地运行，绝不设登录墙。
- **匿名转登录合账**：首次登录后先全量 `Pull` 并按 UUIDv7 主键与 `updated_at`（LWW）合并本地，再将本地未同步记录分批 `Push` 上云。
- **极简 2 端点增量同步**：`GET /v1/sync/pull?cursor=...` + `POST /v1/sync/push`（含幂等 `client_batch_id`）；冷启动、回前台及写入后 5 秒防抖静默触发。
- **后端栈建议**：Supabase（PostgreSQL + Auth + Edge Functions）或轻量 Go/TypeScript + PostgreSQL。

---

## 4. AI 一句话 / 语音补录链路

1. **端侧语音转文字**：优先调用系统原生 `SFSpeechRecognizer` / `SpeechRecognizer`，免除音频流云端成本。
2. **极简无状态解析**：仅将当前一句话、本地时间戳和分类名清单发往 `/v1/ai/parse-expense`，严格按 JSON Schema 返回 `items[]`（金额、日期、分类、备注、可选周期 `monthly/yearly`）。
3. **静默本地兜底**：`3.5s` 超时或离线时自动切换本地正则与关键词词典抽取，弹出完全一致的草稿确认卡，且不在界面向用户暴露“离线降级”字样。

---

## 5. 隐私与安全底线

1. **原始 CSV 不离端**：微信/支付宝 CSV 仅在本地 Isolate 解析后立即释放文件引用，永不上传。
2. **最小化 AI 上下文**：语音/一句话解析不落库、不附带历史流水。
3. **100% 数据主权**：内置 JSON 全量备份 / CSV 流水导出与一键清空本地数据。
4. **分享脱敏**：导出的月度心愿对照卡片支持一键隐藏具体金额。

---

## 6. MVP 分阶段开发路线图（精简至 6~7 周）

| 阶段 | 周期 | 核心交付物 | 验收里程碑（Exit Criteria） |
| :--- | :--- | :--- | :--- |
| **Phase 0 · 基建与极速手感** | 第 1~2 周 | Flutter 脚手架、普鲁士靛蓝双色主题、Drift 表结构（含 `recurring_rules`）、**钱迹级 2~3 秒记账抽屉（12 分类 + 单次/每月/每年 + 「再记」 + 启动直达 + 4 档感官震动）** | 真机实测单笔记账 ≤ 3 秒；4 档触觉重量清晰可辨；记账顺手设订阅可即时生成规则。 |
| **Phase 1 · 账单、统计与心愿闭环 Alpha** | 第 3~4 周 | 极简按日比例尺账单流 + 严线性 Treemap + 一键退款冲销；**「定期与订阅」管理页与启动幂等补账引擎**；**「统计」页（心愿对照 Hero Card + 分类占比 + 大额 Top 5 & 高频品类 1 键标不值）**；心愿清单与「已购入」闭环 | **内部可自用完整闭环**：记账/自动订阅 → 比例尺体感 → 随手轻标不值 → 实时心愿对照；核心算法与幂等补账单元测试全覆盖。 |
| **Phase 2 · 轻通道补录与冷启动 Beta** | 第 5 周 | 主屏/锁屏小组件 + iOS 快捷指令 URL Scheme；AI 一句话/语音补录；微信/支付宝 CSV 本地解析（含重复扣款转定期提示）；2 步极速 Onboarding；月度脱敏长图导出 | iOS 快捷指令 1 秒唤起确认；导入千行 CSV `< 1.5s` 无乱码无重复。 |
| **Phase 3 · 同步与发布 V1.0** | 第 6~7 周 | 可选账号登录与增量云同步；万条流水滚动满帧优化；隐私政策与应用商店提审 | 双设备同步冲突测试通过；离线断网全功能零报错；完成 V1.0 发布。 |

---

## 7. 关键技术风险与应对策略

| 风险项 | 应对策略 |
| :--- | :--- |
| **定期自动入账在多设备同步下重复生成同月账单** | 除本地唯一索引 `(recurring_rule_id, billing_period)` 外，生成 `recurring` 流水时采用**确定性 ID 或账期唯一键查重**，双端离线同日启动后同步合并时按同一账期键去重。 |
| **微信/支付宝 CSV 表头微调** | 表头特征词动态扫描 + 列名别名映射表，规则抽离为可热更新 JSON 配置。 |
| **极值金额压缩常规列表视觉刻度** | 账单流采用基于月预算的幂函数封顶与超格加粗，全局线性比例忠实交给 Treemap。 |
| **多端离线编辑冲突** | 全表 UUIDv7 + `deleted_at` 软删除墓碑 + 字段/实体级 LWW + SQLite 原子事务。 |
