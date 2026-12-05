import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/recurring_worker.dart';
import 'package:accounting/features/desktop_widgets/application/widget_lifecycle.dart';

Future<void> main() => runAccountingApp();

@pragma('vm:entry-point')
Future<void> recurringWorker(List<String> args) => runRecurringWorker(args);

@pragma('vm:entry-point')
Future<void> widgetWorker(List<String> args) => runWidgetWorker(args);
