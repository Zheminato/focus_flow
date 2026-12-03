/// SQLite 表结构与版本管理。
///
/// 设计原则：
/// 1. **一张表说一件事**：计时项、计时配置、计划、收集箱、计时集、计时集成员、
///    专注记录各自独立，不把业务数据塞进一个大 JSON 字符串；
/// 2. **时间一律存毫秒时间戳**：避免时区字符串解析歧义，本地日期由 Dart 侧换算；
/// 3. **建表语句幂等**：全部使用 `IF NOT EXISTS`，升级时可以直接重放一遍补表补索引。
library;

/// 当前数据库版本。
///
/// 1 = V0.5.0 首次接入 SQLite。
/// 2 = V0.6.0 计时集成员允许重复同一计时项：唯一键从 (group_id, task_id)
///     改为 (group_id, position)。
/// 3 = V1.0.0 多设备同步：实体版本、删除标记与冲突副本。
/// 4 = V1.1.0 计划能力扩展：重复计划、标签、计时模板、计划提醒、任务归档。
///     新增 5 张表 + 既有两表加列，全部是加法，不改任何已有列的类型或含义。
const int kDatabaseVersion = 4;

/// 建表与索引语句（按顺序执行，全部幂等）。
const List<String> kSchemaStatements = <String>[
  // 计时项。sort_order 用来保持「新建的在最上面」这个列表顺序，
  // 不依赖 rowid：rowid 在删除行后会被复用，顺序会乱。
  //
  // archived / last_used_at 是 V1.1.0 新增：
  // - archived 用软删除表达「归档」而不是物理删除，历史计时记录仍能关联；
  // - last_used_at 只在用户真正使用（启动计时、完成一次专注）时更新，
  //   「按最近使用排序」才不会因为打开列表就全体刷新。
  '''
  CREATE TABLE IF NOT EXISTS tasks (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    quadrant TEXT NOT NULL,
    tag TEXT NOT NULL DEFAULT '',
    is_done INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0,
    archived INTEGER NOT NULL DEFAULT 0,
    last_used_at INTEGER
  )
  ''',
  // 计时项自己的计时配置，与 tasks 一对一。
  // 单独一张表是为了让「计时参数」成为一类明确的数据，而不是附在待办上的几个散字段。
  '''
  CREATE TABLE IF NOT EXISTS task_timer_configs (
    task_id TEXT PRIMARY KEY,
    mode TEXT NOT NULL,
    countdown_minutes INTEGER NOT NULL,
    focus_minutes INTEGER NOT NULL,
    short_break_minutes INTEGER NOT NULL,
    long_break_minutes INTEGER NOT NULL,
    long_break_interval INTEGER NOT NULL,
    target_focus_rounds INTEGER NOT NULL,
    FOREIGN KEY (task_id) REFERENCES tasks (id) ON DELETE CASCADE
  )
  ''',
  // 计划。
  //
  // V1.1.0 新增列的语义（全部带默认值，老数据读出来就是「过去的样子」）：
  // - scheduled = 0：未安排任务，at 只是占位，不参与日历与「今天」；
  // - end_at：计划结束时刻，用来画周视图里的时间段；
  // - all_day = 1：全天任务，周视图放在顶部全天区；
  // - series_id + occurrence_key：属于哪个重复系列、哪一个槽位。
  //   occurrence_key 是「槽位键」（yyyy-MM-dd），移动周期只改 at 不改 key，
  //   因此原日期不会被再次生成；
  // - is_exception = 1：这一期被单独改过，「修改整个系列」时必须跳过；
  // - remind_before：开始前提醒的分钟数，-1 表示关闭；
  // - remind_due：到期提醒开关。
  '''
  CREATE TABLE IF NOT EXISTS plans (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    at INTEGER NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    quadrant TEXT NOT NULL,
    is_done INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    end_at INTEGER,
    all_day INTEGER NOT NULL DEFAULT 0,
    scheduled INTEGER NOT NULL DEFAULT 1,
    series_id TEXT,
    occurrence_key TEXT,
    is_exception INTEGER NOT NULL DEFAULT 0,
    archived INTEGER NOT NULL DEFAULT 0,
    remind_before INTEGER NOT NULL DEFAULT -1,
    remind_due INTEGER NOT NULL DEFAULT 0,
    last_used_at INTEGER,
    updated_at INTEGER NOT NULL DEFAULT 0
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS inbox_notes (
    id TEXT PRIMARY KEY,
    content TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    category TEXT NOT NULL DEFAULT ''
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS timer_groups (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    created_at INTEGER NOT NULL
  )
  ''',
  // 计时集成员：position 即执行顺序。
  //
  // 主键用 (group_id, position) 而不是 (group_id, task_id)：
  // V0.6.0 起允许同一项在一组里出现多次（例如「专注 25 分钟」连着做两轮），
  // 顺序才是这一行的身份，任务 id 只是内容。
  '''
  CREATE TABLE IF NOT EXISTS timer_group_items (
    group_id TEXT NOT NULL,
    task_id TEXT NOT NULL,
    position INTEGER NOT NULL,
    PRIMARY KEY (group_id, position),
    FOREIGN KEY (group_id) REFERENCES timer_groups (id) ON DELETE CASCADE
  )
  ''',
  // 专注记录。task_title_snapshot 是硬性要求：
  // 计时项被删除或改名后，历史记录仍要显示当时的名称。
  '''
  CREATE TABLE IF NOT EXISTS focus_sessions (
    id TEXT PRIMARY KEY,
    task_id TEXT,
    task_title_snapshot TEXT NOT NULL,
    timer_mode TEXT NOT NULL,
    started_at INTEGER NOT NULL,
    ended_at INTEGER NOT NULL,
    actual_focus_seconds INTEGER NOT NULL,
    target_seconds INTEGER NOT NULL,
    completed INTEGER NOT NULL DEFAULT 0,
    completion_reason TEXT NOT NULL DEFAULT 'targetReached',
    pomodoro_completed_rounds INTEGER NOT NULL DEFAULT 0,
    group_id TEXT,
    created_at INTEGER NOT NULL
  )
  ''',
  // 杂项键值对：活动计时状态、迁移标记、首次种子标记。
  // 这里只放「单条、整体读写」的小数据，业务列表一律走独立的表。
  '''
  CREATE TABLE IF NOT EXISTS app_kv (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
  )
  ''',
  // ---- V1.1.0 新增表 -------------------------------------------------------
  // 标签。计划和计时项**各用一套**，靠 scope 区分；两套同名不算重复，
  // 改一个也不影响另一个。一个计划可以有多个标签，关系在 plan_tags 里。
  '''
  CREATE TABLE IF NOT EXISTS tags (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    color INTEGER NOT NULL,
    scope TEXT NOT NULL DEFAULT 'plan',
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
  )
  ''',
  // 计划 ↔ 标签。删标签只删这一行，计划本身不动。
  '''
  CREATE TABLE IF NOT EXISTS plan_tags (
    plan_id TEXT NOT NULL,
    tag_id TEXT NOT NULL,
    PRIMARY KEY (plan_id, tag_id),
    FOREIGN KEY (plan_id) REFERENCES plans (id) ON DELETE CASCADE,
    FOREIGN KEY (tag_id) REFERENCES tags (id) ON DELETE CASCADE
  )
  ''',
  // 计时项 ↔ 标签。与 plan_tags 完全独立，两套标签不互通。
  '''
  CREATE TABLE IF NOT EXISTS task_tags (
    task_id TEXT NOT NULL,
    tag_id TEXT NOT NULL,
    PRIMARY KEY (task_id, tag_id),
    FOREIGN KEY (task_id) REFERENCES tasks (id) ON DELETE CASCADE,
    FOREIGN KEY (tag_id) REFERENCES tags (id) ON DELETE CASCADE
  )
  ''',
  // 计时模板。builtin = 1 的是内置三个（普通学习 / 深度工作 / 短时阅读），
  // 用户可以改参数但不能删除；个人模板 builtin = 0。
  '''
  CREATE TABLE IF NOT EXISTS timer_templates (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    builtin INTEGER NOT NULL DEFAULT 0,
    mode TEXT NOT NULL,
    countdown_minutes INTEGER NOT NULL,
    focus_minutes INTEGER NOT NULL,
    short_break_minutes INTEGER NOT NULL,
    long_break_minutes INTEGER NOT NULL,
    long_break_interval INTEGER NOT NULL,
    target_focus_rounds INTEGER NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL
  )
  ''',
  // 重复系列：只存「规则」，具体的每一期是 plans 里的行。
  // 这样日历读的还是同一张 plans 表，不会出现两套互不相干的数据。
  '''
  CREATE TABLE IF NOT EXISTS plan_series (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    quadrant TEXT NOT NULL,
    start_at INTEGER NOT NULL,
    end_at INTEGER,
    all_day INTEGER NOT NULL DEFAULT 0,
    freq TEXT NOT NULL,
    step INTEGER NOT NULL DEFAULT 1,
    by_weekday TEXT NOT NULL DEFAULT '',
    by_month_day INTEGER,
    until_at INTEGER,
    archived INTEGER NOT NULL DEFAULT 0,
    remind_before INTEGER NOT NULL DEFAULT -1,
    remind_due INTEGER NOT NULL DEFAULT 0,
    tag_ids TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL,
    updated_at INTEGER NOT NULL DEFAULT 0
  )
  ''',
  // 系列例外：只记「被删掉的槽位」和「被单独改过的槽位」。
  // skipped 的槽位即使行已经不在了也不会被重新生成；modified 的槽位
  // 在「修改整个系列」时会被跳过，不会静默覆盖用户的手改。
  '''
  CREATE TABLE IF NOT EXISTS plan_exceptions (
    series_id TEXT NOT NULL,
    occurrence_key TEXT NOT NULL,
    kind TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    PRIMARY KEY (series_id, occurrence_key)
  )
  ''',
  'CREATE INDEX IF NOT EXISTS idx_sessions_started ON focus_sessions (started_at)',
  'CREATE INDEX IF NOT EXISTS idx_sessions_task ON focus_sessions (task_id)',
  'CREATE INDEX IF NOT EXISTS idx_plans_at ON plans (at)',
  'CREATE INDEX IF NOT EXISTS idx_group_items_group ON timer_group_items (group_id, position)',
  // 同一系列的同一个槽位只能有一行：重复生成即使被并发调用也不会插重。
  // 部分索引（WHERE series_id IS NOT NULL）不影响历史非重复计划。
  '''
  CREATE UNIQUE INDEX IF NOT EXISTS idx_plans_occurrence
  ON plans (series_id, occurrence_key)
  WHERE series_id IS NOT NULL
  ''',
  'CREATE INDEX IF NOT EXISTS idx_plans_series ON plans (series_id, occurrence_key)',
  'CREATE INDEX IF NOT EXISTS idx_task_tags_tag ON task_tags (tag_id)',
  'CREATE INDEX IF NOT EXISTS idx_plan_tags_tag ON plan_tags (tag_id)',
  // 同步变更记录与业务表同事务写入。payload 是当前实体完整内容，deleted=1
  // 时即 tombstone；rev 是每台设备内的逻辑版本，origin 用于同版本并发裁决。
  '''
  CREATE TABLE IF NOT EXISTS sync_entities (
    entity TEXT NOT NULL,
    id TEXT NOT NULL,
    rev INTEGER NOT NULL,
    updated_at INTEGER NOT NULL,
    deleted INTEGER NOT NULL DEFAULT 0,
    origin TEXT NOT NULL DEFAULT '',
    payload TEXT,
    PRIMARY KEY (entity, id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS sync_conflicts (
    id TEXT PRIMARY KEY,
    entity TEXT NOT NULL,
    entity_id TEXT NOT NULL,
    local_json TEXT NOT NULL,
    remote_json TEXT NOT NULL,
    local_rev INTEGER NOT NULL,
    remote_rev INTEGER NOT NULL,
    created_at INTEGER NOT NULL,
    resolved INTEGER NOT NULL DEFAULT 0
  )
  ''',
  'CREATE INDEX IF NOT EXISTS idx_sync_entities_rev ON sync_entities (entity, rev)',
  'CREATE INDEX IF NOT EXISTS idx_sync_conflicts_open ON sync_conflicts (resolved, created_at)',
];

/// 版本升级时按目标版本追加执行的语句。
///
/// 规则：只做加法（建表 / 加列 / 建索引）；需要改约束时复制到新表再换名，
/// 并且把数据原样搬过去。升级完成后再跑一遍 [kSchemaStatements] 兜底。
const Map<int, List<String>> kUpgradeStatements = <int, List<String>>{
  // V1 → V2：计时集成员允许重复同一计时项。
  // SQLite 改不了主键，只能建新表、搬数据、换名；position 原样保留。
  2: <String>[
    '''
    CREATE TABLE timer_group_items_v2 (
      group_id TEXT NOT NULL,
      task_id TEXT NOT NULL,
      position INTEGER NOT NULL,
      PRIMARY KEY (group_id, position),
      FOREIGN KEY (group_id) REFERENCES timer_groups (id) ON DELETE CASCADE
    )
    ''',
    '''
    INSERT INTO timer_group_items_v2 (group_id, task_id, position)
    SELECT group_id, task_id, position FROM timer_group_items
    ORDER BY group_id, position
    ''',
    'DROP TABLE timer_group_items',
    'ALTER TABLE timer_group_items_v2 RENAME TO timer_group_items',
    'CREATE INDEX IF NOT EXISTS idx_group_items_group ON timer_group_items (group_id, position)',
  ],
  // V2 → V3：同步元数据独立成表，不改既有业务表，升级最安全。
  3: <String>[
    '''
    CREATE TABLE IF NOT EXISTS sync_entities (
      entity TEXT NOT NULL,
      id TEXT NOT NULL,
      rev INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      deleted INTEGER NOT NULL DEFAULT 0,
      origin TEXT NOT NULL DEFAULT '',
      payload TEXT,
      PRIMARY KEY (entity, id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS sync_conflicts (
      id TEXT PRIMARY KEY,
      entity TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      local_json TEXT NOT NULL,
      remote_json TEXT NOT NULL,
      local_rev INTEGER NOT NULL,
      remote_rev INTEGER NOT NULL,
      created_at INTEGER NOT NULL,
      resolved INTEGER NOT NULL DEFAULT 0
    )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_sync_entities_rev ON sync_entities (entity, rev)',
    'CREATE INDEX IF NOT EXISTS idx_sync_conflicts_open ON sync_conflicts (resolved, created_at)',
  ],
  // V3 → V4：V1.1.0 的计划能力扩展。
  //
  // 只加列、只建表。老行的新列全部落到默认值：

  // - 老计划 scheduled 默认 1（有日期，按原样出现在日历上）；
  // - archived 默认 0（不归档）；
  // - remind_before 默认 -1（不提醒），不会因为升级突然开始推送；
  // - 老任务的 archived 默认 0、last_used_at 为 NULL（排序时回落创建时间）。
  4: <String>[
    'ALTER TABLE tasks ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE tasks ADD COLUMN last_used_at INTEGER',
    'ALTER TABLE plans ADD COLUMN end_at INTEGER',
    'ALTER TABLE plans ADD COLUMN all_day INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE plans ADD COLUMN scheduled INTEGER NOT NULL DEFAULT 1',
    'ALTER TABLE plans ADD COLUMN series_id TEXT',
    'ALTER TABLE plans ADD COLUMN occurrence_key TEXT',
    'ALTER TABLE plans ADD COLUMN is_exception INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE plans ADD COLUMN archived INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE plans ADD COLUMN remind_before INTEGER NOT NULL DEFAULT -1',
    'ALTER TABLE plans ADD COLUMN remind_due INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE plans ADD COLUMN last_used_at INTEGER',
    'ALTER TABLE plans ADD COLUMN updated_at INTEGER NOT NULL DEFAULT 0',
    '''
    CREATE TABLE IF NOT EXISTS tags (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      color INTEGER NOT NULL,
      scope TEXT NOT NULL DEFAULT 'plan',
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS plan_tags (
      plan_id TEXT NOT NULL,
      tag_id TEXT NOT NULL,
      PRIMARY KEY (plan_id, tag_id),
      FOREIGN KEY (plan_id) REFERENCES plans (id) ON DELETE CASCADE,
      FOREIGN KEY (tag_id) REFERENCES tags (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS task_tags (
      task_id TEXT NOT NULL,
      tag_id TEXT NOT NULL,
      PRIMARY KEY (task_id, tag_id),
      FOREIGN KEY (task_id) REFERENCES tasks (id) ON DELETE CASCADE,
      FOREIGN KEY (tag_id) REFERENCES tags (id) ON DELETE CASCADE
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS timer_templates (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      builtin INTEGER NOT NULL DEFAULT 0,
      mode TEXT NOT NULL,
      countdown_minutes INTEGER NOT NULL,
      focus_minutes INTEGER NOT NULL,
      short_break_minutes INTEGER NOT NULL,
      long_break_minutes INTEGER NOT NULL,
      long_break_interval INTEGER NOT NULL,
      target_focus_rounds INTEGER NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS plan_series (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      quadrant TEXT NOT NULL,
      start_at INTEGER NOT NULL,
      end_at INTEGER,
      all_day INTEGER NOT NULL DEFAULT 0,
      freq TEXT NOT NULL,
      step INTEGER NOT NULL DEFAULT 1,
      by_weekday TEXT NOT NULL DEFAULT '',
      by_month_day INTEGER,
      until_at INTEGER,
      archived INTEGER NOT NULL DEFAULT 0,
      remind_before INTEGER NOT NULL DEFAULT -1,
      remind_due INTEGER NOT NULL DEFAULT 0,
      tag_ids TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL DEFAULT 0
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS plan_exceptions (
      series_id TEXT NOT NULL,
      occurrence_key TEXT NOT NULL,
      kind TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      PRIMARY KEY (series_id, occurrence_key)
    )
    ''',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS idx_plans_occurrence
    ON plans (series_id, occurrence_key)
    WHERE series_id IS NOT NULL
    ''',
    'CREATE INDEX IF NOT EXISTS idx_plans_series ON plans (series_id, occurrence_key)',
    'CREATE INDEX IF NOT EXISTS idx_task_tags_tag ON task_tags (tag_id)',
    'CREATE INDEX IF NOT EXISTS idx_plan_tags_tag ON plan_tags (tag_id)',
  ],
};

/// 业务表清单（迁移校验与测试用）。
const List<String> kBusinessTables = <String>[
  'tasks',
  'task_timer_configs',
  'plans',
  'inbox_notes',
  'timer_groups',
  'timer_group_items',
  'focus_sessions',
  'app_kv',
  'tags',
  'plan_tags',
  'task_tags',
  'timer_templates',
  'plan_series',
  'plan_exceptions',
];
