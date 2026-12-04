// Schema history is append-only. Version 1 is the baseline used by upgrade tests.
const ledgerSchemaV1 = [
  '''
  CREATE TABLE currencies (
    code TEXT PRIMARY KEY CHECK(length(code) = 3 AND code GLOB '[A-Z][A-Z][A-Z]'),
    scale INTEGER NOT NULL CHECK(scale BETWEEN 0 AND 6)
  ) STRICT
  ''',
  '''
  CREATE TABLE books (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL CHECK(length(trim(name)) > 0),
    currency_code TEXT NOT NULL REFERENCES currencies(code)
  ) STRICT
  ''',
  '''
  CREATE TABLE accounts (
    id TEXT PRIMARY KEY,
    book_id TEXT NOT NULL REFERENCES books(id),
    name TEXT NOT NULL CHECK(length(trim(name)) > 0),
    currency_code TEXT NOT NULL REFERENCES currencies(code),
    kind TEXT NOT NULL CHECK(kind IN ('asset', 'liability')),
    UNIQUE(book_id, id, currency_code)
  ) STRICT
  ''',
  '''
  CREATE TABLE categories (
    id TEXT PRIMARY KEY,
    book_id TEXT NOT NULL REFERENCES books(id),
    name TEXT NOT NULL CHECK(length(trim(name)) > 0),
    kind TEXT NOT NULL CHECK(kind IN ('expense', 'income')),
    UNIQUE(book_id, id)
  ) STRICT
  ''',
  '''
  CREATE TABLE transactions (
    id TEXT PRIMARY KEY,
    book_id TEXT NOT NULL REFERENCES books(id),
    version_id TEXT NOT NULL UNIQUE,
    kind TEXT NOT NULL CHECK(kind IN (
      'expense', 'income', 'refund', 'transfer', 'opening', 'adjustment'
    )),
    occurred_at INTEGER NOT NULL,
    memo TEXT,
    original_id TEXT,
    deleted_at INTEGER,
    UNIQUE(book_id, id),
    CHECK((kind = 'refund') = (original_id IS NOT NULL)),
    FOREIGN KEY(book_id, original_id) REFERENCES transactions(book_id, id)
  ) STRICT
  ''',
  '''
  CREATE TABLE transaction_entries (
    transaction_id TEXT NOT NULL,
    book_id TEXT NOT NULL,
    ordinal INTEGER NOT NULL CHECK(ordinal >= 0),
    bucket TEXT NOT NULL CHECK(bucket IN ('account', 'expense', 'income', 'equity', 'exchange')),
    account_id TEXT,
    currency_code TEXT NOT NULL REFERENCES currencies(code),
    minor INTEGER NOT NULL CHECK(minor <> -9223372036854775808),
    book_minor INTEGER NOT NULL CHECK(book_minor <> -9223372036854775808),
    rate_numerator TEXT,
    rate_denominator TEXT,
    PRIMARY KEY(transaction_id, ordinal),
    CHECK(minor <> 0 OR book_minor <> 0),
    CHECK(
      (bucket = 'account' AND account_id IS NOT NULL AND rate_numerator IS NOT NULL
        AND rate_denominator IS NOT NULL AND minor <> 0)
      OR (bucket <> 'account' AND account_id IS NULL AND rate_numerator IS NULL
        AND rate_denominator IS NULL)
    ),
    FOREIGN KEY(book_id, transaction_id) REFERENCES transactions(book_id, id) ON DELETE CASCADE,
    FOREIGN KEY(book_id, account_id, currency_code) REFERENCES accounts(book_id, id, currency_code)
  ) STRICT
  ''',
  '''
  CREATE TABLE transaction_splits (
    transaction_id TEXT NOT NULL,
    book_id TEXT NOT NULL,
    category_id TEXT NOT NULL,
    minor INTEGER NOT NULL CHECK(minor > 0),
    book_minor INTEGER NOT NULL CHECK(book_minor >= 0),
    PRIMARY KEY(transaction_id, category_id),
    FOREIGN KEY(book_id, transaction_id) REFERENCES transactions(book_id, id) ON DELETE CASCADE,
    FOREIGN KEY(book_id, category_id) REFERENCES categories(book_id, id)
  ) STRICT
  ''',
  'CREATE INDEX transactions_by_date ON transactions(book_id, occurred_at DESC, id DESC) WHERE deleted_at IS NULL',
  'CREATE INDEX active_refunds_by_original ON transactions(original_id) WHERE deleted_at IS NULL AND kind = \'refund\'',
  'CREATE INDEX entries_by_account ON transaction_entries(account_id, transaction_id) WHERE account_id IS NOT NULL',
  'CREATE INDEX splits_by_category ON transaction_splits(category_id, transaction_id)',
  '''
  CREATE TABLE sync_devices (
    id TEXT PRIMARY KEY,
    local_slot INTEGER UNIQUE CHECK(local_slot IS NULL OR local_slot = 1)
  ) STRICT
  ''',
  '''
  CREATE TABLE sync_outbox (
    sequence INTEGER PRIMARY KEY AUTOINCREMENT,
    operation_id TEXT NOT NULL UNIQUE,
    device_id TEXT NOT NULL REFERENCES sync_devices(id),
    transaction_id TEXT NOT NULL REFERENCES transactions(id),
    version_id TEXT NOT NULL UNIQUE,
    parent_version_id TEXT,
    kind TEXT NOT NULL CHECK(kind IN ('upsert', 'delete')),
    created_at INTEGER NOT NULL,
    payload TEXT NOT NULL CHECK(json_valid(payload)),
    sent_at INTEGER,
    CHECK(parent_version_id IS NULL OR parent_version_id <> version_id)
  ) STRICT
  ''',
  '''
  CREATE TRIGGER immutable_outbox_payload
  BEFORE UPDATE OF sequence, operation_id, device_id, transaction_id, version_id,
    parent_version_id, kind, created_at, payload ON sync_outbox
  BEGIN
    SELECT RAISE(ABORT, 'Cannot change an outbox payload');
  END
  ''',
  'CREATE INDEX pending_operations ON sync_outbox(sequence) WHERE sent_at IS NULL',
];

const ledgerSchemaV2 = [
  // Keep the dedupe record independent of subsequent edits and deletions.
  '''
  CREATE TABLE transaction_sources (
    book_id TEXT NOT NULL,
    source_type TEXT NOT NULL CHECK(length(trim(source_type)) > 0),
    source_key TEXT NOT NULL CHECK(length(trim(source_key)) > 0),
    transaction_id TEXT NOT NULL UNIQUE,
    intent TEXT NOT NULL CHECK(json_valid(intent)),
    PRIMARY KEY(book_id, source_type, source_key),
    FOREIGN KEY(book_id, transaction_id) REFERENCES transactions(book_id, id)
  ) STRICT
  ''',
  'CREATE INDEX deleted_transactions_by_date ON transactions(book_id, occurred_at DESC, id DESC) WHERE deleted_at IS NOT NULL',
];

const ledgerSchemaV3 = [
  '''
  CREATE TABLE entry_drafts (
    book_id TEXT NOT NULL REFERENCES books(id),
    scope TEXT NOT NULL CHECK(length(scope) > 0),
    payload TEXT NOT NULL CHECK(json_valid(payload)),
    PRIMARY KEY(book_id, scope)
  ) STRICT
  ''',
];

const ledgerSchemaV4 = [
  "ALTER TABLE books ADD COLUMN purpose TEXT NOT NULL DEFAULT 'personal'",
  "ALTER TABLE books ADD COLUMN symbol TEXT NOT NULL DEFAULT 'book'",
  "ALTER TABLE books ADD COLUMN tint TEXT NOT NULL DEFAULT 'green'",
  "ALTER TABLE accounts ADD COLUMN wallet_type TEXT NOT NULL DEFAULT 'custom'",
  "UPDATE accounts SET wallet_type = 'customLiability' WHERE kind = 'liability'",
  """
  UPDATE accounts SET wallet_type = CASE
    WHEN kind = 'asset' AND name IN ('现金', 'Cash') THEN 'cash'
    WHEN kind = 'asset' AND name IN ('储蓄卡', 'Debit card') THEN 'bank'
    WHEN kind = 'asset' AND name IN ('微信钱包', 'WeChat Wallet') THEN 'wechat'
    WHEN kind = 'asset' AND name IN ('支付宝', 'Alipay') THEN 'alipay'
    WHEN kind = 'liability' AND name IN ('信用卡', 'Credit card') THEN 'creditCard'
    ELSE wallet_type END
  """,
  'ALTER TABLE accounts ADD COLUMN archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0, 1))',
  'ALTER TABLE accounts ADD COLUMN limit_minor INTEGER CHECK(limit_minor > 0)',
  'ALTER TABLE accounts ADD COLUMN statement_day INTEGER CHECK(statement_day BETWEEN 1 AND 31)',
  'ALTER TABLE accounts ADD COLUMN payment_day INTEGER CHECK(payment_day BETWEEN 1 AND 31)',
  'ALTER TABLE accounts ADD COLUMN reminder INTEGER NOT NULL DEFAULT 0 CHECK(reminder IN (0, 1))',
  'ALTER TABLE accounts ADD COLUMN valuation_rate TEXT',
  'ALTER TABLE categories ADD COLUMN parent_id TEXT REFERENCES categories(id)',
  'ALTER TABLE categories ADD COLUMN merged_id TEXT REFERENCES categories(id)',
  'ALTER TABLE categories ADD COLUMN position INTEGER NOT NULL DEFAULT 0',
  'ALTER TABLE categories ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0 CHECK(hidden IN (0, 1))',
  'ALTER TABLE categories ADD COLUMN archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0, 1))',
  "ALTER TABLE categories ADD COLUMN symbol TEXT NOT NULL DEFAULT 'shopping'",
  "UPDATE categories SET symbol = CASE kind WHEN 'income' THEN 'income' ELSE 'shopping' END",
  "ALTER TABLE categories ADD COLUMN tint TEXT NOT NULL DEFAULT 'green'",
  '''
  CREATE TABLE active_book (
    slot INTEGER PRIMARY KEY CHECK(slot = 1),
    book_id TEXT NOT NULL REFERENCES books(id)
  ) STRICT
  ''',
  '''
  CREATE TABLE tags (
    id TEXT PRIMARY KEY,
    book_id TEXT NOT NULL REFERENCES books(id),
    name TEXT NOT NULL CHECK(length(trim(name)) > 0),
    archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0, 1)),
    UNIQUE(book_id, name), UNIQUE(book_id, id)
  ) STRICT
  ''',
  '''
  CREATE TABLE transaction_tags (
    book_id TEXT NOT NULL,
    transaction_id TEXT NOT NULL,
    tag_id TEXT NOT NULL,
    PRIMARY KEY(transaction_id, tag_id),
    FOREIGN KEY(book_id, transaction_id) REFERENCES transactions(book_id, id),
    FOREIGN KEY(book_id, tag_id) REFERENCES tags(book_id, id)
  ) STRICT
  ''',
  'CREATE INDEX transaction_tags_by_tag ON transaction_tags(tag_id, transaction_id)',
  'CREATE INDEX categories_by_group ON categories(book_id, parent_id, position)',
  'CREATE INDEX active_transactions_all_books ON transactions(occurred_at DESC, id DESC) WHERE deleted_at IS NULL',
];

const ledgerSchemaV5 = [
  '''
  CREATE TABLE budgets (
    id TEXT PRIMARY KEY,
    book_id TEXT NOT NULL REFERENCES books(id),
    category_id TEXT,
    starts_at INTEGER NOT NULL,
    ends_at INTEGER NOT NULL CHECK(ends_at > starts_at),
    limit_minor INTEGER NOT NULL CHECK(limit_minor > 0),
    monthly INTEGER NOT NULL CHECK(monthly IN (0, 1)),
    rollover INTEGER NOT NULL CHECK(rollover IN (0, 1) AND (monthly = 1 OR rollover = 0)),
    revision INTEGER NOT NULL CHECK(revision >= 1),
    FOREIGN KEY(book_id, category_id) REFERENCES categories(book_id, id)
  ) STRICT
  ''',
  'CREATE INDEX budgets_by_book_period ON budgets(book_id, starts_at, ends_at)',
  "CREATE UNIQUE INDEX budget_period_scope ON budgets(book_id, IFNULL(category_id, ''), monthly, starts_at)",
];

const ledgerSchemaV6 = [
  '''
  CREATE TABLE entry_templates (
    id TEXT PRIMARY KEY, book_id TEXT NOT NULL REFERENCES books(id),
    name TEXT NOT NULL, payload TEXT NOT NULL CHECK(json_valid(payload))
  ) STRICT
  ''',
  'CREATE INDEX entry_templates_by_book ON entry_templates(book_id, name, id)',
  '''
  CREATE TABLE recurring_rules (
    id TEXT PRIMARY KEY, book_id TEXT NOT NULL REFERENCES books(id),
    name TEXT NOT NULL, payload TEXT NOT NULL CHECK(json_valid(payload)),
    cadence TEXT NOT NULL CHECK(cadence IN ('daily', 'weekly', 'monthly', 'yearly')),
    anchor INTEGER NOT NULL, next_at INTEGER NOT NULL, last_at INTEGER,
    occurrence INTEGER NOT NULL CHECK(occurrence >= 0),
    revision INTEGER NOT NULL CHECK(revision > 0),
    enabled INTEGER NOT NULL CHECK(enabled IN (0,1)),
    remind INTEGER NOT NULL CHECK(remind IN (0,1)),
    blocked INTEGER NOT NULL DEFAULT 0 CHECK(blocked IN (0,1))
  ) STRICT
  ''',
  'CREATE INDEX recurring_rules_due ON recurring_rules(next_at, id) WHERE enabled = 1 AND blocked = 0',
  'CREATE INDEX recurring_rules_by_book ON recurring_rules(book_id)',
  '''
  CREATE TABLE reimbursement_claims (
    transaction_id TEXT PRIMARY KEY REFERENCES transactions(id) ON DELETE CASCADE
  ) STRICT
  ''',
  '''
  CREATE TABLE attachments (
    id TEXT PRIMARY KEY, transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
    image BLOB NOT NULL CHECK(length(image) BETWEEN 1 AND 4194304),
    thumbnail BLOB NOT NULL CHECK(length(thumbnail) BETWEEN 1 AND 524288),
    created_at INTEGER NOT NULL
  ) STRICT
  ''',
  'CREATE INDEX attachments_by_bill ON attachments(transaction_id, created_at, id)',
];

const ledgerSchemaV7 = [
  '''
  CREATE TABLE sync_assets (
    sequence INTEGER PRIMARY KEY AUTOINCREMENT, attachment_id TEXT NOT NULL,
    transaction_id TEXT NOT NULL, removed INTEGER NOT NULL CHECK(removed IN (0, 1))
  ) STRICT
  ''',
  'INSERT INTO sync_assets(attachment_id, transaction_id, removed) SELECT id, transaction_id, 0 FROM attachments',
  '''
  CREATE TABLE sync_asset_tombstones (
    attachment_id TEXT PRIMARY KEY, transaction_id TEXT NOT NULL
  ) STRICT
  ''',
  '''
  CREATE TABLE sync_asset_waiting (
    scope TEXT NOT NULL, attachment_id TEXT NOT NULL, transaction_id TEXT NOT NULL,
    image BLOB NOT NULL, thumbnail BLOB NOT NULL, created_at INTEGER NOT NULL,
    PRIMARY KEY(scope, attachment_id)
  ) STRICT
  ''',
  '''
  CREATE TABLE sync_state (
    scope TEXT NOT NULL, peer TEXT NOT NULL,
    ordinal INTEGER NOT NULL DEFAULT 0,
    outbox_cursor INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(scope, peer)
  ) STRICT
  ''',
  '''
  CREATE TABLE sync_inbox (
    scope TEXT NOT NULL, operation_id TEXT NOT NULL,
    version_id TEXT NOT NULL, transaction_id TEXT NOT NULL,
    payload TEXT NOT NULL CHECK(json_valid(payload)),
    status TEXT NOT NULL CHECK(status IN ('waiting', 'applied', 'conflict', 'resolved')),
    PRIMARY KEY(scope, operation_id), UNIQUE(scope, version_id)
  ) STRICT
  ''',
  'CREATE INDEX sync_inbox_pending ON sync_inbox(scope, status, transaction_id)',
  '''
  CREATE TABLE sync_leases (
    scope TEXT PRIMARY KEY, holder TEXT NOT NULL, expires_at INTEGER NOT NULL
  ) STRICT
  ''',
  '''
  CREATE TABLE cloud_log (
    scope TEXT NOT NULL, action TEXT NOT NULL, result TEXT NOT NULL, happened_at INTEGER NOT NULL
  ) STRICT
  ''',
  '''
  CREATE TABLE cloud_runs (
    scope TEXT NOT NULL, task TEXT NOT NULL,
    next_at INTEGER NOT NULL, failures INTEGER NOT NULL, result TEXT NOT NULL,
    PRIMARY KEY(scope, task)
  ) STRICT
  ''',
];

const ledgerSchemaV8 = [
  '''
  CREATE TABLE capture_candidates (
    fingerprint TEXT PRIMARY KEY CHECK(length(fingerprint) = 64),
    source TEXT NOT NULL CHECK(source IN ('wechat', 'alipay', 'ocr')),
    kind TEXT CHECK(kind IN ('expense', 'income')),
    minor INTEGER CHECK(minor > 0),
    occurred_at INTEGER,
    captured_at INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'pending' CHECK(state IN ('pending', 'confirmed', 'dismissed'))
  ) STRICT
  ''',
  "CREATE INDEX capture_recent_pending ON capture_candidates(captured_at DESC, fingerprint) WHERE state = 'pending'",
];

const ledgerSchemaV9 = [
  '''
  CREATE TABLE receipt_images (
    fingerprint TEXT PRIMARY KEY,
    data BLOB NOT NULL CHECK(length(data) BETWEEN 1 AND 4194304),
    added_at INTEGER NOT NULL
  ) STRICT
  ''',
  'ALTER TABLE capture_candidates ADD COLUMN merchant TEXT',
  'ALTER TABLE capture_candidates ADD COLUMN account_hint TEXT',
  'ALTER TABLE capture_candidates ADD COLUMN payment_channel TEXT',
  'ALTER TABLE capture_candidates ADD COLUMN external_order TEXT',
  'ALTER TABLE capture_candidates ADD COLUMN payment_status TEXT',
  'ALTER TABLE capture_candidates ADD COLUMN uncertain INTEGER NOT NULL DEFAULT 0 CHECK(uncertain IN (0, 1))',
  'ALTER TABLE capture_candidates ADD COLUMN image_key TEXT REFERENCES receipt_images(fingerprint) ON DELETE SET NULL',
  'CREATE INDEX capture_image ON capture_candidates(image_key)',
];

const ledgerSchemaV10 = [
  'ALTER TABLE capture_candidates RENAME TO capture_candidates_v9',
  'DROP INDEX capture_recent_pending',
  'DROP INDEX capture_image',
  '''
  CREATE TABLE capture_candidates (
    fingerprint TEXT PRIMARY KEY CHECK(length(fingerprint) = 64),
    source TEXT NOT NULL CHECK(source IN ('wechat', 'alipay', 'ocr')),
    kind TEXT CHECK(kind IN ('expense', 'income', 'transfer', 'refund')),
    minor INTEGER CHECK(minor > 0),
    occurred_at INTEGER,
    captured_at INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'pending' CHECK(state IN ('pending', 'confirmed', 'dismissed')),
    merchant TEXT,
    account_hint TEXT,
    payment_channel TEXT,
    external_order TEXT,
    payment_status TEXT,
    uncertain INTEGER NOT NULL DEFAULT 0 CHECK(uncertain IN (0, 1)),
    image_key TEXT REFERENCES receipt_images(fingerprint) ON DELETE SET NULL,
    clock_hint TEXT,
    target_hint TEXT,
    note_hint TEXT
  ) STRICT
  ''',
  '''
  INSERT INTO capture_candidates
    (fingerprint, source, kind, minor, occurred_at, captured_at, state, merchant,
     account_hint, payment_channel, external_order, payment_status, uncertain, image_key)
  SELECT fingerprint, source, kind, minor, occurred_at, captured_at, state, merchant,
    account_hint, payment_channel, external_order, payment_status, uncertain, image_key
  FROM capture_candidates_v9
  ''',
  'DROP TABLE capture_candidates_v9',
  "CREATE INDEX capture_recent_pending ON capture_candidates(captured_at DESC, fingerprint) WHERE state = 'pending'",
  'CREATE INDEX capture_image ON capture_candidates(image_key)',
  '''
  CREATE TABLE receipt_corrections (
    book_id TEXT NOT NULL,
    merchant_key TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN ('expense', 'income')),
    category_id TEXT,
    account_id TEXT,
    account_hint_key TEXT,
    PRIMARY KEY (book_id, merchant_key, kind)
  ) STRICT
  ''',
];
