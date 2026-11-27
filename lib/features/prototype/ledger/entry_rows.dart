import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:accounting/features/prototype/sample_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

class EntryRows extends StatelessWidget {
  const EntryRows({super.key, required this.entries});

  final Iterable<SampleEntry> entries;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.tones;
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: LedgerSpace.md),
        child: Text(strings.noDayEntries, style: LedgerType.body(colors.muted)),
      );
    }

    final byTime = entries.toList()
      ..sort((a, b) {
        final dateOrder = b.day.compareTo(a.day);
        return dateOrder == 0 ? b.time.compareTo(a.time) : dateOrder;
      });
    return Column(
      children: [
        for (final entry in byTime) ...[
          LedgerOption(
            title: entry.label(strings),
            subtitle: '${entry.category.label(strings)} · ${entry.time}',
            glyph: entry.category.glyph,
            trailing: Text(
              SampleLedger.money(strings, entry.cents, signed: true),
              style: LedgerType.amount(
                entry.cents > 0 ? colors.positive : colors.ink,
                emphasized: true,
              ),
            ),
            onPressed: () => context.push('/details/${entry.name}'),
          ),
          const LedgerRule(),
        ],
      ],
    );
  }
}
