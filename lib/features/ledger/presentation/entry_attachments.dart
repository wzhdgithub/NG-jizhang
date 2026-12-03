import 'dart:async';

import 'package:accounting/app/router/ledger_transition.dart';
import 'package:accounting/app/router/ledger_shared_surface.dart'
    show LedgerSharedElement, LedgerSharedSlot;
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/motion_section.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/data/drift_ledger_repository.dart'
    show BillAttachment;
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class EntryAttachments extends ConsumerStatefulWidget {
  const EntryAttachments(this.bill, {super.key});
  final LedgerTransaction bill;

  @override
  ConsumerState<EntryAttachments> createState() => _EntryAttachmentsState();
}

class _EntryAttachmentsState extends ConsumerState<EntryAttachments> {
  bool _busy = false;
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final bill = widget.bill;
    final provider = billAttachmentsProvider(bill.id);
    final actions = ref.read(extensionActionsProvider);
    final result = ref.watch(provider);
    if (!result.hasValue && !result.hasError) return const SizedBox.shrink();
    return LedgerResult(
      value: result,
      retainOnRefresh: true,
      retry: () => ref.invalidate(provider),
      builder: (items) {
        if (items.isEmpty && bill.deletedAt != null) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(strings.attachments),
            LedgerSection(
              child: Wrap(
                spacing: LedgerSpace.xs,
                runSpacing: LedgerSpace.xs,
                children: [
                  for (final item in items)
                    Builder(
                      key: ValueKey(item.id),
                      builder: (tile) => Semantics(
                        label: strings.viewAttachment,
                        button: true,
                        child: prism.PressSurface(
                          fill: context.tones.background,
                          shape: RoundedRectangleBorder(
                            borderRadius: LedgerSpace.tile,
                          ),
                          onPressed: _busy
                              ? null
                              : () => _view(
                                  item,
                                  actions,
                                  LedgerTransitionOrigin.capture(
                                    tile,
                                    color: tile.tones.background,
                                    radius: LedgerSpace.tile.topLeft.x,
                                  ),
                                ),
                          child: LedgerSharedElement(
                            LedgerSharedSlot.attachment,
                            radius: LedgerSpace.tile.topLeft.x,
                            child: ClipRRect(
                              borderRadius: LedgerSpace.tile,
                              child: Image.memory(
                                item.thumbnail,
                                width: 76,
                                height: 76,
                                fit: BoxFit.cover,
                                excludeFromSemantics: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (bill.deletedAt == null && items.length < 12)
                    LedgerButton(
                      label: strings.addAttachment,
                      glyph: LedgerGlyphs.add,
                      onPressed: _busy
                          ? null
                          : () => _withImage(() async {
                              final imported = await actions.importAttachment(
                                bill.id,
                              );
                              if (imported && context.mounted) {
                                LedgerMotion.haptic(context, confirm: true);
                              }
                            }),
                    ),
                ],
              ),
            ),
            LedgerSection(
              duration: LedgerMotion.quick,
              child: LedgerMotionSwap(
                alignment: AlignmentDirectional.topStart,
                child: _failed || _busy
                    ? Semantics(
                        key: ValueKey(_failed),
                        liveRegion: true,
                        child: Text(
                          _failed
                              ? strings.attachmentError
                              : strings.pleaseWait,
                          style: LedgerType.label(
                            _failed ? context.tones.warm : context.tones.muted,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _view(
    BillAttachment item,
    ExtensionActions actions,
    LedgerTransitionOrigin? origin,
  ) => _withImage(() async {
    final bill = widget.bill;
    final bytes = await actions.attachmentImage(bill.id, item.id);
    if (bytes == null || !mounted) return;
    final image = MemoryImage(bytes);
    var decoded = true;
    await precacheImage(image, context, onError: (_, _) => decoded = false);
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!decoded) {
      setState(() => _failed = true);
      return;
    }
    final duration = LedgerMotion.duration(context, LedgerMotion.emphasized);
    final reverse = LedgerMotion.duration(context, LedgerMotion.standard);
    final navigator = Navigator.of(context);
    unawaited(
      navigator.push<void>(
        LedgerPageRoute<void>(
          transitionDuration: duration,
          reverseTransitionDuration: reverse,
          origin: origin,
          background: (context) => context.tones.surface,
          builder: (viewer) {
            final strings = viewer.strings;
            return prism.Surface.transparent(
              textStyle: LedgerType.body(viewer.tones.ink),
              child: SafeArea(
                minimum: const EdgeInsets.all(LedgerSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeading(
                      title: strings.viewAttachment,
                      onBack: () => navigator.pop(),
                      compact: true,
                    ),
                    Expanded(
                      child: LedgerSharedElement(
                        LedgerSharedSlot.attachment,
                        destination: true,
                        child: InteractiveViewer(
                          minScale: 1,
                          maxScale: 5,
                          child: Image(
                            image: image,
                            width: double.infinity,
                            height: double.infinity,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                    if (bill.deletedAt == null)
                      LedgerButton(
                        label: strings.removeAttachment,
                        onPressed: () async {
                          final route = ModalRoute.of(viewer);
                          if (route == null || !route.isCurrent) return;
                          final removed = await showManagementForm(
                            viewer,
                            strings.removeAttachment,
                            (_, _) => [],
                            () => actions.removeAttachment(bill.id, item.id),
                          );
                          if (removed && viewer.mounted && route.isCurrent) {
                            navigator.pop();
                          }
                        },
                      ),
                    const SizedBox(height: LedgerSpace.xs),
                    LedgerButton(
                      label: strings.close,
                      onPressed: () => navigator.pop(),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  });

  Future<void> _withImage(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
