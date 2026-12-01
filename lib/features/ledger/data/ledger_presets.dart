part of 'drift_ledger_repository.dart';

extension LedgerPresets on DriftLedgerRepository {
  Future<List<StoredEntryPreset>> templates(String bookId) async => [
    for (final row in await _db.rows(
      'SELECT id, name, payload FROM entry_templates WHERE book_id = ? ORDER BY name, id',
      [bookId],
    ))
      (
        id: row.read<String>('id'),
        name: row.read<String>('name'),
        entry: EntryBlueprint.decode(row.read<String>('payload')),
      ),
  ];

  Future<void> saveTemplate(String bookId, String name, EntryBlueprint entry) =>
      _db.transaction(() async {
        await _validateBlueprint(bookId, entry);
        await _db.customStatement(
          'INSERT INTO entry_templates (id, book_id, name, payload) VALUES (?, ?, ?, ?)',
          [
            DriftLedgerRepository._uuid.v4(),
            bookId,
            DriftLedgerRepository._requiredText(name),
            entry.encode(),
          ],
        );
      });

  Future<void> removeTemplate(String bookId, String id) => _db.customStatement(
    'DELETE FROM entry_templates WHERE book_id = ? AND id = ?',
    [bookId, id],
  );

  Future<List<RecurringRule>> recurringRules(String bookId) async => [
    for (final row in await _db.rows(
      'SELECT * FROM recurring_rules WHERE book_id = ? ORDER BY enabled DESC, next_at, id',
      [bookId],
    ))
      _recurringRule(row),
  ];

  Future<void> saveRecurringRule({
    required String bookId,
    required String name,
    required EntryBlueprint entry,
    required RecurringInterval interval,
    required DateTime next,
    required bool enabled,
    required bool remind,
    RecurringRule? previous,
  }) => _db.transaction(() async {
    final id = previous?.id ?? DriftLedgerRepository._uuid.v4();
    final when = next.millisecondsSinceEpoch;
    final label = DriftLedgerRepository._requiredText(name);
    if (enabled) await _validateBlueprint(bookId, entry);
    if (previous == null) {
      await _db.customStatement(
        '''
        INSERT INTO recurring_rules (id, book_id, name, payload, cadence, anchor, next_at,
          occurrence, revision, enabled, remind)
        VALUES (?, ?, ?, ?, ?, ?, ?, 0, 1, ?, ?)
      ''',
        [
          id,
          bookId,
          label,
          entry.encode(),
          interval.name,
          when,
          when,
          enabled ? 1 : 0,
          remind ? 1 : 0,
        ],
      );
      return;
    }
    final row = await _db.one(
      'SELECT * FROM recurring_rules WHERE book_id = ? AND id = ?',
      [bookId, id],
    );
    if (row == null ||
        row.read<int>('revision') != previous.revision ||
        row.read<int>('next_at') != previous.next.millisecondsSinceEpoch) {
      throw const LedgerException(LedgerError.staleVersion);
    }
    final last = row.readNullable<int>('last_at');
    if (last != null && when <= last) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    final anchor =
        previous.interval == interval &&
            previous.next.millisecondsSinceEpoch == when
        ? row.read<int>('anchor')
        : when;
    // Sequence IDs continue even when the schedule changes.
    await _db.customStatement(
      '''
      UPDATE recurring_rules SET name = ?, payload = ?, cadence = ?, anchor = ?, next_at = ?,
        revision = revision + 1, enabled = ?, remind = ?, blocked = 0 WHERE id = ?
    ''',
      [
        label,
        entry.encode(),
        interval.name,
        anchor,
        when,
        enabled ? 1 : 0,
        remind ? 1 : 0,
        id,
      ],
    );
  });

  Future<void> removeRecurringRule(String bookId, String id) =>
      _db.customStatement(
        'DELETE FROM recurring_rules WHERE book_id = ? AND id = ?',
        [bookId, id],
      );

  Future<RecurringRun> generateDue(DateTime now, {int limit = 100}) async {
    var entered = 0;
    var reminders = 0;
    for (var index = 0; index < limit; index++) {
      final outcome = await _db.transaction(() async {
        final row = await _db.one(
          '''
          SELECT * FROM recurring_rules WHERE enabled = 1 AND blocked = 0 AND next_at <= ?
          ORDER BY next_at, id LIMIT 1
        ''',
          [now.millisecondsSinceEpoch],
        );
        if (row == null) return null;
        final rule = _recurringRule(row);
        final sequence = row.read<int>('occurrence');
        try {
          await _validateBlueprint(rule.bookId, rule.entry);
          await post(
            bookId: rule.bookId,
            draft: rule.entry.toDraft(),
            occurredAt: rule.next,
            memo: rule.entry.memo,
            source: (type: 'recurring', key: '${rule.id}/$sequence'),
          );
        } on LedgerException {
          await _db.customStatement(
            'UPDATE recurring_rules SET blocked = 1 WHERE id = ?',
            [rule.id],
          );
          return (entered: false, notify: false);
        }
        final anchor = DateTime.fromMillisecondsSinceEpoch(
          row.read<int>('anchor'),
        );
        final next = _nextOccurrence(anchor, rule.interval, rule.next);
        await _db.customStatement(
          '''
          UPDATE recurring_rules SET occurrence = ?, next_at = ?, last_at = ? WHERE id = ?
        ''',
          [
            sequence + 1,
            next.millisecondsSinceEpoch,
            rule.next.millisecondsSinceEpoch,
            rule.id,
          ],
        );
        return (entered: true, notify: rule.remind);
      });
      if (outcome == null) break;
      if (outcome.entered) entered++;
      if (outcome.notify) reminders++;
    }
    final next = (await _db.one('''
      SELECT MIN(next_at) AS next FROM recurring_rules WHERE enabled = 1 AND blocked = 0
    '''))!.readNullable<int>('next');
    return (
      entered: entered,
      reminders: reminders,
      next: next == null ? null : DateTime.fromMillisecondsSinceEpoch(next),
    );
  }

  Future<void> _validateBlueprint(String bookId, EntryBlueprint entry) async {
    final source = await wallet(entry.account.accountId);
    if (source.archived || source.account.bookId != bookId) {
      throw const LedgerException(LedgerError.invalidManagement);
    }
    final profiles = {
      for (final item in await categoryProfiles(bookId)) item.category.id: item,
    };
    for (final split in entry.allocations) {
      final item = profiles[split.categoryId];
      final parent = profiles[item?.parentId];
      if (item == null || item.archived || parent?.archived == true) {
        throw const LedgerException(LedgerError.invalidManagement);
      }
    }
    await _plan(await _book(bookId), entry.toDraft(), '');
  }

  static RecurringRule _recurringRule(QueryRow row) => (
    id: row.read<String>('id'),
    bookId: row.read<String>('book_id'),
    name: row.read<String>('name'),
    entry: EntryBlueprint.decode(row.read<String>('payload')),
    interval: RecurringInterval.values.byName(row.read<String>('cadence')),
    next: DateTime.fromMillisecondsSinceEpoch(row.read<int>('next_at')),
    enabled: row.read<int>('enabled') != 0,
    remind: row.read<int>('remind') != 0,
    blocked: row.read<int>('blocked') != 0,
    revision: row.read<int>('revision'),
  );

  static DateTime _nextOccurrence(
    DateTime anchor,
    RecurringInterval interval,
    DateTime current,
  ) {
    final start = DateTime.utc(anchor.year, anchor.month, anchor.day);
    final day = DateTime.utc(current.year, current.month, current.day);
    final distance = day.difference(start).inDays;
    final index = switch (interval) {
      RecurringInterval.daily => distance,
      RecurringInterval.weekly => distance ~/ 7,
      RecurringInterval.monthly =>
        (current.year - anchor.year) * 12 + current.month - anchor.month,
      RecurringInterval.yearly => current.year - anchor.year,
    };
    return occurrenceAt(anchor, interval, index + 1);
  }
}
