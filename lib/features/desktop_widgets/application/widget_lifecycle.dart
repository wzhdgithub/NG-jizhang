import 'dart:async';
import 'dart:io';

import 'package:accounting/app/bootstrap/ledger_storage.dart';
import 'package:accounting/core/database/ledger_database.dart';
import 'package:accounting/features/desktop_widgets/application/widget_data.dart';
import 'package:accounting/features/ledger/application/insight_view_models.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final widgetCatalogRevisionProvider = NotifierProvider<LedgerRevision, int>(
  LedgerRevision.new,
);

class WidgetLifecycle extends ConsumerStatefulWidget {
  const WidgetLifecycle({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<WidgetLifecycle> createState() => _WidgetLifecycleState();
}

class _WidgetLifecycleState extends ConsumerState<WidgetLifecycle>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _running = false;
  bool _repeat = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widgetChannel.setMethodCallHandler((call) async {
      if (call.method == 'changed' && mounted) {
        ref.read(widgetCatalogRevisionProvider.notifier).changed();
        _queue();
      }
    });
    _queue();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(widgetCatalogRevisionProvider.notifier).changed();
      _queue();
    }
  }

  void _queue({bool dirty = false}) {
    _dirty |= dirty;
    _timer?.cancel();
    _timer = Timer(
      const Duration(milliseconds: 180),
      () => unawaited(_refresh()),
    );
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    if (_running) {
      _repeat = true;
      return;
    }
    _running = true;
    final database = ref.read(ledgerDatabaseProvider);
    try {
      do {
        _repeat = false;
        if (_dirty) {
          _dirty = false;
          await widgetChannel.invokeMethod<void>('dirty');
        }
        await publishWidgetData(database, background: false);
      } while (_repeat && mounted);
    } on MissingPluginException {
      // Supported only on Android.
    } catch (error) {
      debugPrint('Widget refresh: ${error.runtimeType}');
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    for (final revision in [
      ledgerRevisionProvider,
      catalogRevisionProvider,
      budgetRevisionProvider,
    ]) {
      ref.listen(revision, (_, _) => _queue(dirty: true));
    }
    return widget.child;
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widgetChannel.setMethodCallHandler(null);
    super.dispose();
  }
}

Future<void> runWidgetWorker(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = LedgerDatabase.open(
    File.fromUri(Directory(args.single).uri.resolve('ledger.sqlite')),
  );
  var success = false;
  try {
    success = await publishWidgetData(db, background: true);
  } catch (error) {
    debugPrint('Widget worker: ${error.runtimeType}');
  } finally {
    await db.close();
    await widgetChannel.invokeMethod<void>('complete', success);
  }
}
