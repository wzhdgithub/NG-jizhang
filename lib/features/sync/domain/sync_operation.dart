import 'dart:convert';

import 'package:accounting/core/money/money.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
bool isSyncUuid(String value) => _uuid.hasMatch(value);

String syncUuid(Object? value) {
  if (value is! String || !isSyncUuid(value)) {
    throw const FormatException('Invalid sync identifier');
  }
  return value;
}

List<Map<String, Object?>> syncRows(Object? value) => [
  for (final item in value as List<Object?>) item as Map<String, Object?>,
];

DateTime _date(Object? value) =>
    DateTime.fromMillisecondsSinceEpoch(value as int, isUtc: true);
Currency syncCurrency(Object? value) {
  final row = value as Map<String, Object?>;
  return Currency(row['code'] as String, row['scale'] as int);
}

int _minor(Object? value) => checkedMinor(BigInt.parse(value as String));

final class SyncOperation {
  SyncOperation.fromJson(this.wire)
    : id = syncUuid(wire['id']),
      device = syncUuid(wire['device']),
      parent = wire['parent'] == null ? null : syncUuid(wire['parent']),
      changed = _date(wire['changed']),
      snapshot = jsonDecode(wire['snapshot'] as String) as Map<String, Object?>,
      directory = wire['directory'] as Map<String, Object?> {
    if (snapshot['schema'] != 1 ||
        parent == version ||
        extraParents.contains(version) ||
        extraParents.contains(parent) ||
        extraParents.length > 8 ||
        extraParents.toSet().length != extraParents.length) {
      throw const FormatException('Invalid sync version');
    }
  }

  final Map<String, Object?> wire;
  final String id;
  final String device;
  final String? parent;
  final DateTime changed;
  final Map<String, Object?> snapshot;
  final Map<String, Object?> directory;

  String get transactionId => syncUuid(snapshot['id']);
  String get version => syncUuid(snapshot['version']);
  String get bookId => syncUuid(snapshot['bookId']);
  String get snapshotText => wire['snapshot'] as String;
  bool get deleted => snapshot['deletedAt'] != null;

  bool sameIdentity(SyncOperation other) =>
      id == other.id &&
      device == other.device &&
      changed == other.changed &&
      parent == other.parent &&
      snapshotText == other.snapshotText;
  List<String> get extraParents => [
    for (final parent in (snapshot['mergeParents'] as List<Object?>? ?? []))
      syncUuid(parent),
  ];
  List<String> get parents => [?parent, ...extraParents];

  Iterable<String> get tags =>
      syncRows(snapshot['tags'] ?? []).map((row) => syncUuid(row['id']));

  LedgerTransaction toTransaction() {
    final postings = syncRows(snapshot['entries']);
    final splits = syncRows(snapshot['splits']);
    if (postings.length > 8 || splits.length > 200) {
      throw const FormatException('Too many postings');
    }
    final original = snapshot['originalId'];
    final source = snapshot['source'] as Map<String, Object?>?;
    final plan = PostingPlan(
      kind: TransactionKind.values.byName(snapshot['kind'] as String),
      originalId: original == null ? null : syncUuid(original),
      postings: postings.map((row) {
        final rate = row['rate'] as Map<String, Object?>?;
        final account = row['accountId'];
        return (
          bucket: PostingBucket.values.byName(row['bucket'] as String),
          accountId: account == null ? null : syncUuid(account),
          currency: syncCurrency(row['currency']),
          minor: _minor(row['minor']),
          bookMinor: _minor(row['bookMinor']),
          rate: rate == null
              ? null
              : ExchangeRate(
                  BigInt.parse(rate['numerator'] as String),
                  BigInt.parse(rate['denominator'] as String),
                ),
        );
      }),
      allocations: splits.map(
        (row) => (
          categoryId: syncUuid(row['categoryId']),
          minor: _minor(row['minor']),
          bookMinor: _minor(row['bookMinor']),
        ),
      ),
    );
    return (
      id: transactionId,
      bookId: bookId,
      version: version,
      occurredAt: _date(snapshot['occurredAt']),
      memo: snapshot['memo'] as String?,
      source: source == null
          ? null
          : (type: source['type'] as String, key: source['key'] as String),
      deletedAt: deleted ? _date(snapshot['deletedAt']) : null,
      plan: plan,
    );
  }
}
