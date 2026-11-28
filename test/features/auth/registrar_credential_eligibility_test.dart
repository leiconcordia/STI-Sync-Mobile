import 'package:flutter_test/flutter_test.dart';
import 'package:sti_sync/features/auth/repositories/auth_repository.dart';

void main() {
  test('a temporary reset never enters anonymous registrar onboarding', () {
    expect(canUseRegistrarCredentials({'isProfileComplete': false, 'tempPass': 'NewTemporary123!'}), isFalse);
    expect(canUseRegistrarCredentials({'isProfileComplete': false, 'resetInProgress': true}), isFalse);
  });
  test('an incomplete imported profile can use registrar credentials', () {
    expect(canUseRegistrarCredentials({
      'isProfileComplete': false,
      'requiresPasswordChange': true,
      'email': '02000123456@student.sti.edu',
    }), isTrue);
  });

  test('a reset never re-enables registrar credentials on a completed profile', () {
    expect(canUseRegistrarCredentials({
      'isProfileComplete': true,
      'requiresPasswordChange': true,
      'defaultPassword': 'old-registrar-password',
      'email': 'student@example.com',
    }), isFalse);
  });

  test('a legacy profile with an email cannot replay a stored default', () {
    expect(canUseRegistrarCredentials({
      'email': 'student@example.com',
      'defaultPassword': 'old-registrar-password',
    }), isFalse);
  });

  test('a legacy record without an email can resume initial setup', () {
    expect(canUseRegistrarCredentials({'email': ''}), isTrue);
  });
}
