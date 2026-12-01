import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_dialog.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/ledger/application/extension_actions.dart';
import 'package:accounting/features/ledger/domain/ledger.dart';
import 'package:accounting/features/ledger/presentation/ledger_pages.dart';
import 'package:accounting/features/ledger/presentation/management_components.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    return LedgerResult(
      value: ref.watch(provider),
      retry: () => ref.invalidate(provider),
      builder: (items) {
        if (items.isEmpty && bill.deletedAt != null) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(strings.attachments),
            Wrap(
              spacing: LedgerSpace.xs,
              runSpacing: LedgerSpace.xs,
              children: [
                for (final item in items)
                  Semantics(
                    label: strings.viewAttachment,
                    container: true,
                    button: true,
                    child: GestureDetector(
                      onTap: _busy
                          ? null
                          : () => _withImage(() async {
                              final bytes = await actions.attachmentImage(
                                bill.id,
                                item.id,
                              );
                              if (bytes == null || !context.mounted) return;
                              await showLedgerDialog<void>(
                                context,
                                title: strings.viewAttachment,
                                body: (dialog) => Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(
                                      height:
                                          (MediaQuery.sizeOf(dialog).height *
                                                  .48)
                                              .clamp(120.0, 480.0),
                                      child: InteractiveViewer(
                                        minScale: 1,
                                        maxScale: 5,
                                        child: Image.memory(
                                          bytes,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                    if (bill.deletedAt == null)
                                      LedgerButton(
                                        label: strings.removeAttachment,
                                        onPressed: () async {
                                          final done = await showManagementForm(
                                            dialog,
                                            strings.removeAttachment,
                                            (_, _) => [],
                                            () => actions.removeAttachment(
                                              bill.id,
                                              item.id,
                                            ),
                                          );
                                          if (done && dialog.mounted) {
                                            Navigator.of(dialog).pop();
                                          }
                                        },
                                      ),
                                    LedgerButton(
                                      label: strings.close,
                                      onPressed: () =>
                                          Navigator.of(dialog).pop(),
                                    ),
                                  ],
                                ),
                              );
                            }),
                      child: ClipRRect(
                        borderRadius: LedgerSpace.tile,
                        child: Image.memory(
                          item.thumbnail,
                          width: 76,
                          height: 76,
                          fit: BoxFit.cover,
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
                            await actions.importAttachment(bill.id);
                          }),
                  ),
              ],
            ),
            if (_failed)
              Text(
                strings.attachmentError,
                style: LedgerType.label(context.tones.warm),
              ),
            if (_busy)
              Text(
                strings.pleaseWait,
                style: LedgerType.label(context.tones.muted),
              ),
          ],
        );
      },
    );
  }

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
