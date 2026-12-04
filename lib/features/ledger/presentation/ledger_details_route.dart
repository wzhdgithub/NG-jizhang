import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/core/money/money.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/icons/glyph.dart';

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

typedef LedgerDetailsPreview = ({
  String title,
  Glyph glyph,
  Color? tint,
  Money? amount,
  TransactionKind kind,
});

class LedgerDetailsLaunch {
  LedgerDetailsLaunch(this.origin, this.preview);

  final LedgerTransitionOrigin? origin;
  final LedgerDetailsPreview? preview;
  Future<void>? completed;
}

Future<void> openLedgerDetails(
  BuildContext context,
  String id,
  LedgerTransitionOrigin? origin, {
  LedgerDetailsPreview? preview,
}) async {
  final route = ModalRoute.of(context);
  if (route == null || !route.isCurrent || _opening[route] == true) return;
  _opening[route] = true;
  try {
    final anchor = origin?.available == true && LedgerMotion.enabled(context)
        ? origin
        : null;
    final launch = LedgerDetailsLaunch(anchor, anchor == null ? null : preview);
    await context.push<void>('/details/$id', extra: launch);
    await launch.completed;
  } finally {
    _opening[route] = null;
  }
}
