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
  try {
    final launch = origin?.available == true && LedgerMotion.enabled(context)
        ? origin
        : null;
    await context.push<void>('/details/$id', extra: launch);
  } finally {
    _opening[route] = null;
  }
}
