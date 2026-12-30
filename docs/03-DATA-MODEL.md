# 03 · 数据模型、状态机与核心算法规格（Data Model & Algorithms）

> **设计原则**：Local-First（本地 SQLite / Drift 为单一事实源）、所有金额以整型「分」存储（杜绝浮点误差）、全局使用客户端可离线生成的 **UUIDv7** 主键、全表支持软删除墓碑（Tombstone）保障多端增量同步无冲突。

---

## 1. 实体关系图（ER Diagram）

相比早期方案，彻底移除 `review_sessions`、冷却时间窗与刚需/复盘触发器字段，新增极简 `recurring_rules` 表支撑月付/年付自动入账：

```mermaid
erDiagram
    CATEGORIES ||--o{ TRANSACTIONS : "classifies"
    CATEGORIES ||--o{ RECURRING_RULES : "classifies"
    RECURRING_RULES ||--o{ TRANSACTIONS : "generates"
    WISHLIST_ITEMS ||--o| TRANSACTIONS : "fulfilled_by"
    IMPORT_BATCHES ||--o{ TRANSACTIONS : "originates"

    CATEGORIES {
        string id PK "UUIDv7"
        string name "分类名称"
        string type "expense | income"
        string icon_key "图标标识"
        int sort_order "排序权重"
        boolean is_system "是否内置分类"
        int updated_at "UTC ms"
        int deleted_at "nullable soft delete"
    }

    TRANSACTIONS {
        string id PK "UUIDv7"
        string type "expense | income"
        int amount_cents "金额(分, >0)"
        string category_id FK "分类ID"
        int occurred_at "消费发生时间 UTC ms"
        string note "备注(可选)"
        string value_status "normal | avoidable | worthwhile | refunded | not_applicable"
        string regret_reason "nullable: impulse | bundle | convenience | unused"
        int refunded_at "nullable 退款冲销时间 UTC ms"
        string wishlist_item_id FK "nullable 关联已购入心愿ID"
        string recurring_rule_id FK "nullable 关联定期规则ID"
        string billing_period "nullable 定期账期幂等键(YYYY-MM 或 YYYY)"
        string source "manual | recurring | voice_ai | shortcut | wechat_csv | alipay_csv | wishlist"
        string external_fingerprint "nullable 导入去重指纹"
        string import_batch_id FK "nullable 导入批次ID"
        int created_at "UTC ms"
        int updated_at "UTC ms"
        int deleted_at "nullable"
    }

    RECURRING_RULES {
        string id PK "UUIDv7"
        string title "订阅/固定支出名称"
        int amount_cents "单期金额(分, >0)"
        string category_id FK "分类ID"
        string cycle "monthly | yearly"
        int billing_day "每月扣款日(1~31)"
        int billing_month "nullable 年付扣款月(1~12)"
        string status "active | paused"
        int started_at "生效时间 UTC ms"
        int updated_at "UTC ms"
        int deleted_at "nullable"
    }

    WISHLIST_ITEMS {
        string id PK "UUIDv7"
        string title "心愿物品名称"
        int price_cents "目标价格(分)"
        string cover_type "icon | local_image | remote_image"
        string cover_ref "图标名或图片路径/URL"
        boolean is_primary "是否主心愿锚点"
        string status "active | fulfilled | archived"
        int sort_order "排序权重"
        int fulfilled_at "nullable 购入时间"
        int created_at "UTC ms"
        int updated_at "UTC ms"
        int deleted_at "nullable"
    }

    MONTHLY_BUDGETS {
        string id PK "UUIDv7"
        string month_key "YYYY-MM, 如 2026-12"
        int budget_cents "月支出预算参考线(分)"
        int updated_at "UTC ms"
        int deleted_at "nullable"
    }

    IMPORT_BATCHES {
        string id PK "UUIDv7"
        string source "wechat_csv | alipay_csv"
        string file_name "原始文件名"
        int imported_count "实际入账笔数"
        int skipped_duplicate_count "跳过重复笔数"
        int created_at "UTC ms"
    }
```

---

## 2. 关键索引与本地配置

### 2.1 `transactions` 核心索引
- `idx_tx_occurred_at` ON `(deleted_at, occurred_at DESC)` — 主账单流、历史月份切换与月度统计聚合；
- `idx_tx_status_month` ON `(deleted_at, value_status, occurred_at DESC)` — 就地筛选 `avoidable` 与心愿对照汇总；
- `idx_tx_recurring_period` UNIQUE ON `(recurring_rule_id, billing_period)` WHERE `recurring_rule_id IS NOT NULL AND deleted_at IS NULL` — **定期自动入账幂等唯一约束**，绝不重复生成；
- `idx_tx_fingerprint` ON `(external_fingerprint)` WHERE `external_fingerprint IS NOT NULL AND deleted_at IS NULL` — CSV 导入去重 O(1) 命中；
- `idx_tx_wishlist` ON `(wishlist_item_id)` WHERE `wishlist_item_id IS NOT NULL` — 心愿购入记录反向追溯。

### 2.2 `user_preferences`（本地配置键值）

| 配置键 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `default_monthly_budget_cents` | `600000`（¥6,000） | 支持任意自定义金额（分）；`0` 表示不设预算（比例尺与感官基准静默回退默认值 ¥600 / ¥200） |
| `haptics_enabled` | `true` | 是否开启记账触觉震动反馈 |
| `launch_to_entry` | `false` | 开启后冷启动 App 直接弹出极速记账面板 |
| `theme_mode` | `system` | 外观模式（`light | dark | system`） |
| `currency_symbol` | `¥` | 展示币种符号（V1 单币种） |
| `onboarding_completed` | `false` | 是否完成冷启动引导 |

### 2.3 `sync_outbox`（离线优先变更队列）
本地每次对可同步表（`categories`、`transactions`、`recurring_rules`、`wishlist_items`、`monthly_budgets`、`user_preferences`）执行写入或软删除时，在同一 SQLite 事务内追加一条 outbox 记录，供登录后增量同步。

---

## 3. 极简状态机设计

### 3.1 账单状态机（`transactions.value_status`）

```mermaid
stateDiagram-v2
    [*] --> not_applicable : 录入「收入」
    [*] --> normal : 录入「支出」(手记 / 定期 / 语音 / CSV / 心愿购入)

    normal --> avoidable : 账单行或统计页轻点「不值」\n(可选附带 regret_reason)
    normal --> worthwhile : 详情页可选轻点「值得」

    avoidable --> normal : 再次点击取消「不值」
    avoidable --> worthwhile : 详情页切换为「值得」
    worthwhile --> normal : 再次点击取消「值得」
    worthwhile --> avoidable : 切换为「不值」

    normal --> refunded : 详情页「已退款 / 冲销」
    avoidable --> refunded : 详情页「已退款 / 冲销」
    worthwhile --> refunded : 详情页「已退款 / 冲销」
    refunded --> normal : 撤销退款（恢复为正常支出）
```

> **核心不变量（Invariants）**：
> 1. 所有新建支出默认均为 `normal`，**不存在 `pending_review` 待办积压状态**。
> 2. 只有 `type == 'expense' AND deleted_at IS NULL AND value_status == 'avoidable'` 的账单金额计入「本月已标不值」及心愿等值对照。
> 3. `value_status == 'refunded'` 的账单自动剔除出月总支出、比例尺、面积图与统计排行，仅在按日流水中以极淡删除线留痕。

### 3.2 心愿清单生命周期（`wishlist_items.status`）

```mermaid
stateDiagram-v2
    [*] --> active : 创建心愿物品
    active --> fulfilled : 点击「已购入」\n(原子事务记入一笔 normal 支出)
    active --> archived : 放弃 / 归档
    archived --> active : 重新激活
    fulfilled --> active : 撤销已购入\n(可选同时软删关联账单)
```

---

## 4. 核心业务算法规格

### 4.1 定期与订阅自动入账与年化算法（Recurring Engine）

1. **到期补账算法（App 冷启动 / 前台恢复触发）**：
   - 扫描所有 `status == 'active' AND deleted_at IS NULL` 的 `recurring_rules`；
   - 计算自 `started_at` 至当前自然日之间所有已到期的账期：
     - `monthly`：账期键 `YYYY-MM`，当月扣款日为 `min(billing_day, daysInMonth(year, month))`（例如 31 日遇 2 月自动落在 28/29 日）；
     - `yearly`：账期键 `YYYY`，当年扣款日为 `(billing_month, min(billing_day, daysInMonth(year, billing_month)))`；
   - 仅当 `due_date <= today` 且 `(recurring_rule_id, billing_period)` 在 `transactions` 中不存在（利用唯一索引幂等校验）时，插入一笔 `source = 'recurring'`、`value_status = 'normal'` 的流水。
2. **月均与年化汇总算法**：
   - `monthlyEquivalentCents(rule) = rule.cycle == 'monthly' ? rule.amount_cents : round(rule.amount_cents / 12)`
   - `annualizedTotalCents = sum(rule.cycle == 'monthly' ? rule.amount_cents * 12 : rule.amount_cents)`（仅统计 `status == 'active'` 的规则）。
3. **修改历史隔离**：更新 `recurring_rules.amount_cents` 或切换为 `paused` 时，**绝不回写已生成的历史 `transactions` 记录**。

### 4.2 统计页「大额 Top 5」与「高频小额」筛选算法
- **本月大额 Top 5**：取当月有效支出（`type == 'expense' AND deleted_at IS NULL AND value_status != 'refunded'`），默认排除 `recurring_rule_id != NULL` 的固定大额（如房租，可切换包含），按 `amount_cents DESC` 取前 5 笔。
- **高频零散品类**：统计当月单笔 `< ¥150`（`15000` 分）的有效支出按 `category_id` 分组，筛选笔数 `>= 2` 的品类，按 `笔数 DESC, 总额 DESC` 排序，展示笔数与累计金额，点击可展开明细并逐笔标 `不值`。

### 4.3 心愿单智能映射算法（Wishlist Mapping Engine）

给定当月「已标不值总额」`avoidableTotalCents` 与 `status == 'active'` 的心愿清单 `activeWishes`：

```dart
enum MatchMode { noneMarked, noWishlist, fullCoverCombo, progressFill }

WishlistMatchResult computeWishlistMapping(
  int avoidableTotalCents,
  List<WishlistItem> activeWishes,
) {
  if (avoidableTotalCents <= 0) {
    return WishlistMatchResult.noneMarked();
  }
  if (activeWishes.isEmpty) {
    return WishlistMatchResult.noWishlist(avoidableTotalCents);
  }

  // 1. 全量单品对照列表（主心愿置顶，其余按覆盖度最接近 100% 排序）
  final allComparisons = activeWishes.map((w) => SingleWishRatio(
    item: w,
    ratio: avoidableTotalCents / w.priceCents,
  )).toList()
    ..sort((a, b) {
      if (a.item.isPrimary != b.item.isPrimary) return a.item.isPrimary ? -1 : 1;
      return (a.ratio - 1.0).abs().compareTo((b.ratio - 1.0).abs());
    });

  // 2. 完整覆盖组合（优先主心愿，再按价格降序贪心，最多 3 件）
  final primary = activeWishes.where((w) => w.isPrimary).firstOrNull;
  final covered = <WishlistItem>[];
  int remaining = avoidableTotalCents;

  if (primary != null && primary.priceCents <= remaining) {
    covered.add(primary);
    remaining -= primary.priceCents;
  }
  final othersByPriceDesc = activeWishes.where((w) => !covered.contains(w)).toList()
    ..sort((a, b) => b.priceCents.compareTo(a.priceCents));

  for (final wish in othersByPriceDesc) {
    if (covered.length >= 3) break;
    if (wish.priceCents <= remaining) {
      covered.add(wish);
      remaining -= wish.priceCents;
    }
  }

  if (covered.isNotEmpty) {
    final uncovered = activeWishes.where((w) => !covered.contains(w)).toList();
    WishlistItem? nextTarget;
    if (remaining > 0 && uncovered.isNotEmpty) {
      nextTarget = uncovered.where((w) => w.isPrimary).firstOrNull ??
          (uncovered..sort((a, b) => a.priceCents.compareTo(b.priceCents))).first;
    }
    return WishlistMatchResult.fullCoverCombo(
      avoidableTotalCents: avoidableTotalCents,
      coveredItems: covered,
      remainderCents: remaining,
      nextProgressItem: nextTarget,
      progressRatio: nextTarget != null ? remaining / nextTarget.priceCents : 0.0,
      allComparisons: allComparisons,
    );
  }

  // 3. 进度填充模式（若主心愿占比 < 5%，优先展示占比最有体感的最近单品）
  final nearest = (List<WishlistItem>.from(activeWishes)
        ..sort((a, b) => a.priceCents.compareTo(b.priceCents)))
      .first;
  final focus = (primary != null && (avoidableTotalCents / primary.priceCents) >= 0.05)
      ? primary
      : nearest;

  return WishlistMatchResult.progressFill(
    avoidableTotalCents: avoidableTotalCents,
    nextProgressItem: focus,
    progressRatio: avoidableTotalCents / focus.priceCents,
    allComparisons: allComparisons,
  );
}
```

### 4.4 微信 / 支付宝 CSV 本地解析与双层去重规则
- **编码与表头定位**：微信 UTF-8（去 BOM）、支付宝 GB18030/GBK 本地转码；动态定位表头行，自动过滤中性内部转账与已全额退款记录。
- **双层去重**：
  1. **精确去重**：`SHA256("${source}|${trimmed_trade_no}")` 命中 `external_fingerprint` 自动跳过；
  2. **手工防重软提示**：同自然日且 `amount_cents` 相等的手工/语音/定期记录默认置灰取消勾选；
  3. **潜在订阅发现**：若导入记录或结合近 60 天本地流水，发现同交易对方且相同金额在连续 2 个月出现，在预览页轻提示可一键创建每月定期规则。
