import 'entry_workflow_android_test.dart' as entry;
import 'insights_android_test.dart' as insights;
import 'ledger_android_test.dart' as ledger;
import 'management_android_test.dart' as management;
import 'review_android_test.dart' as review;

void main() {
  review.main();
  entry.main();
  management.main();
  insights.main();
  ledger.main();
}
