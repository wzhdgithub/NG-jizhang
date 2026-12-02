import 'android_capture_test.dart' as capture;
import 'data_security_android_test.dart' as security;
import 'extensions_android_test.dart' as extensions;
import 'motion_android_test.dart' as motion;
import 'product_audit_android_test.dart' as product;
import 'review_suite.dart' as review;

void main() {
  capture.main();
  security.main();
  extensions.main();
  review.main();
  product.main();
  motion.main();
}
