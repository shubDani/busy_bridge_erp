import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/services/auth_security_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthSecurityService Role & Permission Tests', () {
    final auth = AuthSecurityService();

    test('Default Role and Permissions', () {
      expect(auth.verifyPin('1234'), isTrue);
      expect(auth.verifyPin('wrong'), isFalse);
    });

    test('Admin Role Permissions', () async {
      await auth.switchRole(UserRole.admin);
      expect(auth.isAdmin, isTrue);
      expect(auth.canAccessLedger, isTrue);
      expect(auth.canViewPrices, isTrue);
      expect(auth.canDirectlyModifyStock, isTrue);
      expect(auth.canQueueStockChanges, isTrue);
    });

    test('Setting new Admin PIN works directly and reliably with salted hashing', () async {
      final ok = await auth.setAdminPin('9876');
      expect(ok, isTrue);
      expect(auth.isCustomPinSet, isTrue);
      expect(auth.verifyPin('9876'), isTrue);
      // Once custom PIN is set, default 1234 is disabled for security
      expect(auth.verifyPin('1234'), isFalse);
      expect(auth.verifyPin('0000'), isFalse);

      // Rejection of short PIN
      final shortFail = await auth.setAdminPin('12');
      expect(shortFail, isFalse);

      // Reset back to default PIN
      await auth.resetToDefaultPin();
      expect(auth.isCustomPinSet, isFalse);
      expect(auth.verifyPin('1234'), isTrue);
    });

    test('Warehouse Staff Permissions', () async {
      await auth.switchRole(UserRole.warehouseStaff);
      expect(auth.isWarehouseStaff, isTrue);
      expect(auth.isAdmin, isFalse);
      expect(auth.canAccessLedger, isFalse);
      expect(auth.canViewPrices, isFalse);
      expect(auth.canDirectlyModifyStock, isFalse);
      expect(auth.canQueueStockChanges, isTrue);
    });

    test('Staff (View Only) Permissions', () async {
      await auth.switchRole(UserRole.staff);
      expect(auth.isStaff, isTrue);
      expect(auth.isAdmin, isFalse);
      expect(auth.canAccessLedger, isFalse);
      expect(auth.canViewPrices, isFalse);
      expect(auth.canDirectlyModifyStock, isFalse);
      expect(auth.canQueueStockChanges, isFalse);
    });

    test('Unlocking Admin Mode requires valid PIN', () async {
      await auth.switchRole(UserRole.staff);
      expect(auth.isAdmin, isFalse);

      // Wrong PIN
      final failed = await auth.switchRole(UserRole.admin, adminPin: '0000');
      expect(failed, isFalse);
      expect(auth.isAdmin, isFalse);

      // Correct PIN
      final success = await auth.switchRole(UserRole.admin, adminPin: '1234');
      expect(success, isTrue);
      expect(auth.isAdmin, isTrue);
    });
  });
}
