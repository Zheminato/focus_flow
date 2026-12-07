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
/// 4 = planner status, due dates and recurrence metadata.
const int kDatabaseVersion = 5;

/// 建表与索引语句（按顺序执行，全部幂等）。
const List<String> kSchemaStatements = <String>[
  // 计时项。sort_order 用来保持「新建的在最上面」这个列表顺序，
  // 不依赖 rowid：rowid 在删除行后会被复用，顺序会乱。
  '''
  CREATE TABLE IF NOT EXISTS tasks (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    created_at INTEGER NOT NULL,
    quadrant TEXT NOT NULL,
    tag TEXT NOT NULL DEFAULT '',
    is_done INTEGER NOT NULL DEFAULT 0,
    sort_order INTEGER NOT NULL DEFAULT 0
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
  '''
  CREATE TABLE IF NOT EXISTS plans (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    at INTEGER NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    quadrant TEXT NOT NULL,
    is_done INTEGER NOT NULL DEFAULT 0,
    created_at INTEGER NOT NULL,
    planner_metadata TEXT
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
    activity_intervals TEXT,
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
  'CREATE INDEX IF NOT EXISTS idx_sessions_started ON focus_sessions (started_at)',
  'CREATE INDEX IF NOT EXISTS idx_sessions_task ON focus_sessions (task_id)',
  'CREATE INDEX IF NOT EXISTS idx_plans_at ON plans (at)',
  'CREATE INDEX IF NOT EXISTS idx_group_items_group ON timer_group_items (group_id, position)',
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
];
