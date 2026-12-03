import 'dart:async';

import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

typedef LedgerDetailData = ({LedgerTransaction entry, LedgerCatalog catalog});

final ledgerDetailDataProvider = FutureProvider.autoDispose
    .family<LedgerDetailData?, String>((ref, id) async {
      final entry = await ref.watch(ledgerDetailsProvider(id).future);
      if (entry == null) return null;
      final catalog = await ref.watch(
        catalogForBookProvider(entry.bookId).future,
      );
      return (entry: entry, catalog: catalog);
    });

final _opening = Expando<bool>();

Future<void> openLedgerDetails(
  BuildContext context,
  String id,
  LedgerTransitionOrigin? origin,
) async {
  final route = ModalRoute.of(context);
  if (route == null || !route.isCurrent || _opening[route] == true) return;
  _opening[route] = true;
  final router = GoRouter.of(context);
  final location = router.routerDelegate.currentConfiguration;
  final container = ProviderScope.containerOf(context, listen: false);
  ProviderSubscription<AsyncValue<LedgerDetailData?>>? subscription;
  try {
    LedgerTransitionOrigin? launch;
    if (origin != null && LedgerMotion.enabled(context)) {
      final provider = ledgerDetailDataProvider(id);
      subscription = container.listen(provider, (_, _) {});
      try {
        final data = await container
            .read(provider.future)
            .timeout(const Duration(milliseconds: 120));
        if (data != null && origin.available) {
          launch = origin;
        }
      } catch (_) {
        // The destination owns loading and retry when the read is slow or fails.
      }
    }
    if (context.mounted &&
        route.isCurrent &&
        router.routerDelegate.currentConfiguration == location) {
      unawaited(router.push<void>('/details/$id', extra: launch));
      await WidgetsBinding.instance.endOfFrame;
    }
  } finally {
    subscription?.close();
    _opening[route] = null;
  }
}
