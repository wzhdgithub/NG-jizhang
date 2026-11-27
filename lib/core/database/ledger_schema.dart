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
