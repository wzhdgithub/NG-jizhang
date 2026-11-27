import 'package:accounting/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class EnvironmentPage extends StatelessWidget {
  const EnvironmentPage({super.key, required this.onCheckGlass});

  final VoidCallback onCheckGlass;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return prism.Surface(
      color: prism.Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(strings.appName, style: const TextStyle(fontSize: 24)),
                const SizedBox(height: 12),
                Text(strings.bootstrapStatus),
                const SizedBox(height: 24),
                prism.TonalButton(
                  label: strings.glassCheck,
                  onPressed: onCheckGlass,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
