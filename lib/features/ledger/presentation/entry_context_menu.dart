import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/entry_editor.dart';
import 'package:accounting/features/ledger/application/ledger_view_models.dart';
import 'package:accounting/features/ledger/application/management_view_models.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/domain/ledger_management.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

enum _EntryCommand { edit, copy, category, delete }

final _preparing = Expando<bool>();

Future<void> showEntryContextMenu(
  BuildContext context,
  String id,
  Offset? press,
) async {
  final source = ModalRoute.of(context);
  final hostRoute = ModalRoute.of(Navigator.of(context).context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final host = navigator.context.findRenderObject();
  bool isCurrent() =>
      source?.isCurrent == true && hostRoute?.isCurrent != false;
  if (source == null ||
      host is! RenderBox ||
      !isCurrent() ||
      _preparing[source] == true) {
    return;
  }
  final strings = context.strings;
  final container = ProviderScope.containerOf(context, listen: false);
  final actions = container.read(entryActionsProvider);
  final management = container.read(managementActionsProvider);
  _preparing[source] = true;
  LedgerMotion.haptic(context);
  try {
    final entry = await actions.repository.find(id);
    if (!context.mounted ||
        !isCurrent() ||
        entry == null ||
        entry.deletedAt != null) {
      return;
    }
    final categories = entry.canChangeCategory
        ? await actions.repository.categoryProfiles(entry.bookId)
        : const <CategoryProfile>[];
    if (!context.mounted || !isCurrent()) return;
    final byId = {for (final item in categories) item.category.id: item};
    final current = entry.plan.allocations.singleOrNull?.categoryId;
    final kind = entry.plan.kind == TransactionKind.income
        ? CategoryKind.income
        : CategoryKind.expense;
    final choices = [
      for (final item in categories)
        if (item.category.kind == kind &&
            item.category.id != current &&
            !item.hidden &&
            !item.archived &&
            byId[item.parentId]?.hidden != true &&
            byId[item.parentId]?.archived != true)
          (
            item.category.id,
            [
              if (byId[item.parentId] case final parent?) parent.category.name,
              item.category.name,
            ].join(' · '),
          ),
    ];
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || !host.attached) {
      return;
    }
    final bounds = MatrixUtils.transformRect(
      box.getTransformTo(host),
      Offset.zero & box.size,
    );
    final position = press == null ? bounds.center : host.globalToLocal(press);
    final anchor = Offset(
      position.dx.clamp(bounds.left, bounds.right),
      position.dy.clamp(bounds.top, bounds.bottom),
    );
    _EntryCommand? command;
    final popup = _EntryPopup(
      motion: LedgerMotion.enabled(context),
      barrierLabel: strings.close,
      placement: prism.PopupPlacement.belowPoint,
      anchorOf: () => anchor & Size.zero,
      avoid: bounds,
      builder: (_) => prism.PopupMenu(
        items: [
          if (entry.canEditEntry)
            prism.PopupMenuItem(
              label: strings.editEntry,
              glyph: LedgerGlyphs.edit,
              onPressed: () => command = _EntryCommand.edit,
            ),
          if (entry.canCopyEntry)
            prism.PopupMenuItem(
              label: strings.copyEntry,
              glyph: LedgerGlyphs.copy,
              onPressed: () => command = _EntryCommand.copy,
            ),
          if (choices.isNotEmpty)
            prism.PopupMenuItem(
              label: strings.changeEntryCategory,
              glyph: LedgerGlyphs.tag,
              onPressed: () => command = _EntryCommand.category,
            ),
          prism.PopupMenuItem(
            label: strings.deleteEntry,
            glyph: LedgerGlyphs.delete,
            danger: true,
            onPressed: () => command = _EntryCommand.delete,
          ),
        ],
      ),
    );
    await navigator.push(popup);
    if (command == null) return;
    await popup.completed;
    if (!context.mounted || !isCurrent()) return;
    switch (command) {
      case _EntryCommand.edit:
        await context.push<void>('/edit/$id');
      case _EntryCommand.copy:
        await context.push<void>('/copy/$id');
      case _EntryCommand.category:
        final choice = await selectLedgerOption(
          context,
          strings.changeEntryCategory,
          choices,
        );
        if (choice != null && context.mounted && isCurrent()) {
          await management.batchEdit([
            (id: id, version: entry.version),
          ], category: choice);
        }
      case _EntryCommand.delete:
        if (await confirmLedgerAction(
              context,
              strings.deleteConfirm,
              strings.deleteEntry,
              danger: true,
            ) &&
            context.mounted &&
            isCurrent()) {
          await actions.remove(entry);
        }
      case null:
        break;
    }
  } catch (error) {
    if (context.mounted && isCurrent()) {
      await showLedgerDialog<void>(
        context,
        title: strings.details,
        body: (_) => Text(managementProblem(strings, error)),
      );
    }
  } finally {
    _preparing[source] = null;
  }
}

class _EntryPopup extends prism.AnchoredPopupRoute<void> {
  _EntryPopup({
    required this.motion,
    required super.barrierLabel,
    required super.placement,
    required super.anchorOf,
    required super.avoid,
    required super.builder,
  });

  final bool motion;

  @override
  Duration get transitionDuration =>
      motion ? super.transitionDuration : Duration.zero;

  @override
  Duration get reverseTransitionDuration =>
      motion ? super.reverseTransitionDuration : Duration.zero;
}
