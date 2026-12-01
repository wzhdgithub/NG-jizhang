import 'package:accounting/app/bootstrap/app.dart';
import 'package:accounting/app/bootstrap/recurring_worker.dart';

void main() => runAccountingApp();

@pragma('vm:entry-point')
Future<void> recurringWorker(List<String> args) => runRecurringWorker(args);
