import 'package:accounting/design_system/glass/ledger_dock.dart';
import 'package:accounting/design_system/appearance_controls.dart';
import 'package:accounting/design_system/components.dart';
import 'package:accounting/design_system/ledger_glyphs.dart';
import 'package:accounting/design_system/tokens.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    return LedgerScroll(
      bottomSpace: LedgerDock.contentInset(context),
      heading: PageHeading(title: strings.profile),
      collapsible: true,
      children: [
        Text(strings.previewData),
        SectionHeading(strings.bookAndBudget),
        LedgerOption(title: strings.bookName, glyph: LedgerGlyphs.book),
        const LedgerRule(),
        LedgerOption(
          title: strings.remainingBudget,
          glyph: LedgerGlyphs.chart,
          onPressed: () => context.push('/budget'),
        ),
        const LedgerRule(),
        LedgerOption(
          title: strings.playground,
          glyph: LedgerGlyphs.glass,
          onPressed: () => context.push('/playground'),
        ),
        const SizedBox(height: LedgerSpace.sm),
        SectionHeading(strings.appearance),
        const AppearanceControls(),
      ],
    );
  }
}
