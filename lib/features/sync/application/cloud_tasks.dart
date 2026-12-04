import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/backup/data/ledger_backups.dart';
import 'package:accounting/features/sync/data/cloud_backups.dart';
import 'package:accounting/features/sync/data/cloud_sync.dart';
import 'package:accounting/features/sync/data/dav_client.dart';
import 'package:accounting/features/sync/data/sync_ledger.dart';
import 'package:accounting/features/sync/domain/cloud_profile.dart';
import 'package:flutter/services.dart';

enum CloudTask { backup, sync }

typedef CloudRun = ({String action, String result, DateTime at});

Future<CloudProfile?> loadCloudProfile(MethodChannel channel) async {
  final value = await channel.invokeMethod<String>('cloudProfile');
  return value == null ? null : CloudProfile.decode(value);
}

Future<void> writeCloudProfile(MethodChannel channel, CloudProfile? profile) =>
    channel.invokeMethod<void>('setCloudProfile', {
      'profile': profile?.encode(),
    });

int? earliestMaintenance(int? a, int? b) => switch ((a, b)) {
  (final int first, final int second) => min(first, second),
  _ => a ?? b,
};

final class CloudTasks {
  CloudTasks(this.profile, this.db, this.directory, this.channel);

  final CloudProfile profile;
  final LedgerDatabase db;
  final Directory directory;
  final MethodChannel channel;

  SyncLedger get ledger => SyncLedger(db, profile.scope);

  Future<bool> hasActiveSync() async =>
      await db.one(
        'SELECT 1 FROM sync_leases WHERE scope = ? AND expires_at > ?',
        [profile.scope, DateTime.now().millisecondsSinceEpoch],
      ) !=
      null;

  Future<T> connect<T>(
    Future<T> Function(DavClient dav) task, {
    bool automatic = false,
  }) async {
    final dav = DavClient(
      profile,
      network: () async {
        try {
          return CloudNetwork.values.asNameMap()[await channel
                  .invokeMethod<String>('cloudNetwork')] ??
              CloudNetwork.unknown;
        } on PlatformException {
          return CloudNetwork.unknown;
        } on MissingPluginException {
          return CloudNetwork.unknown;
        }
      },
      restrictToWifi: automatic && profile.wifiOnly,
    );
    try {
      return await task(dav);
    } finally {
      dav.close();
    }
  }

  Future<void> backup({bool automatic = false}) =>
      SyncLedger(db, '${profile.scope}:backup').withLease(
        () => _record(
          CloudTask.backup,
          () => connect(
            (dav) => CloudBackups(dav, LedgerBackups(directory, db)).upload(),
            automatic: automatic,
          ),
        ),
      );

  Future<SyncProgress> sync({bool automatic = false}) => _record(
    CloudTask.sync,
    () => connect(
      (dav) => CloudSync(dav, ledger, directory).run(),
      automatic: automatic,
    ),
  );

  Iterable<CloudTask> get _enabled => [
    if (profile.autoBackup) CloudTask.backup,
    if (profile.autoSync) CloudTask.sync,
  ];

  Future<int?> next() async {
    int? result;
    for (final task in _enabled) {
      result = earliestMaintenance(result, (await _state(task)).$1);
    }
    return result;
  }

  Future<bool> runDue() async {
    var synced = false;
    // Sync and full backup are scheduled and retried separately.
    for (final task in _enabled.toList().reversed) {
      if ((await _state(task)).$1 > DateTime.now().millisecondsSinceEpoch) {
        continue;
      }
      try {
        switch (task) {
          case CloudTask.backup:
            await backup(automatic: true);
          case CloudTask.sync:
            // Earlier batches can commit before a later request fails.
            synced = true;
            await sync(automatic: true);
        }
      } catch (_) {
        // The categorized status and retry time have already been persisted.
      }
    }
    return synced;
  }

  Future<(int, int)> _state(CloudTask task) async {
    final row = await db.one(
      '''
      SELECT next_at, failures FROM cloud_runs WHERE scope = ? AND task = ?
    ''',
      [profile.scope, task.name],
    );
    return (row?.read<int>('next_at') ?? 0, row?.read<int>('failures') ?? 0);
  }

  Future<T> _record<T>(CloudTask task, Future<T> Function() run) async {
    try {
      final value = await run();
      final interval = switch (task) {
        CloudTask.backup => const Duration(days: 1),
        CloudTask.sync =>
          value is SyncProgress && value.more
              ? const Duration(minutes: 5)
              : const Duration(minutes: 30),
      };
      await _store(task, 'success', 0, interval);
      return value;
    } catch (error) {
      final dav = error is DavFailure ? error : null;
      final issue = problemFor(error);
      // A competing run owns the schedule and will record its own result.
      if (issue == DavProblem.busy && await hasActiveSync()) rethrow;
      final count = min((await _state(task)).$2 + 1, 8);
      final backoff = switch (issue) {
        DavProblem.authorization ||
        DavProblem.permission => const Duration(hours: 6),
        DavProblem.wifi => const Duration(minutes: 30),
        DavProblem.busy => const Duration(minutes: 5),
        DavProblem.damaged || DavProblem.protocol => const Duration(hours: 1),
        _ => Duration(minutes: min(5 * (1 << (count - 1)), 240)),
      };
      final suggested = dav?.retryAfter;
      await _store(
        task,
        issue.name,
        count,
        suggested != null && suggested > backoff ? suggested : backoff,
      );
      rethrow;
    }
  }

  Future<void> _store(
    CloudTask task,
    String result,
    int failures,
    Duration wait,
  ) => db.transaction(() async {
    final now = DateTime.now();
    await db.customStatement(
      '''
          INSERT INTO cloud_runs (scope, task, next_at, failures, result) VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(scope, task) DO UPDATE SET next_at = excluded.next_at,
            failures = excluded.failures, result = excluded.result
        ''',
      [
        profile.scope,
        task.name,
        now.add(wait).millisecondsSinceEpoch,
        failures,
        result,
      ],
    );
    await db.customStatement(
      'INSERT INTO cloud_log (scope, action, result, happened_at) VALUES (?, ?, ?, ?)',
      [profile.scope, task.name, result, now.millisecondsSinceEpoch],
    );
    await db.customStatement(
      '''
          DELETE FROM cloud_log WHERE scope = ? AND rowid NOT IN (
            SELECT rowid FROM cloud_log WHERE scope = ? ORDER BY rowid DESC LIMIT 30
          )
        ''',
      [profile.scope, profile.scope],
    );
  });

  Future<List<CloudRun>> log() async => [
    for (final row in await db.rows(
      '''
      SELECT action, result, happened_at FROM cloud_log WHERE scope = ? ORDER BY rowid DESC
    ''',
      [profile.scope],
    ))
      (
        action: row.read<String>('action'),
        result: row.read<String>('result'),
        at: DateTime.fromMillisecondsSinceEpoch(row.read<int>('happened_at')),
      ),
  ];
}

DavProblem problemFor(Object error) => switch (error) {
  DavFailure(:final problem) => problem,
  SocketException() => socketProblem(error),
  TimeoutException() => DavProblem.timeout,
  HandshakeException() || TlsException() => DavProblem.tls,
  HttpException() => DavProblem.protocol,
  FormatException() ||
  StateError() ||
  TypeError() ||
  ArgumentError() => DavProblem.damaged,
  _ => DavProblem.protocol,
};
