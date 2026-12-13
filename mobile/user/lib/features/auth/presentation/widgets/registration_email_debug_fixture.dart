import 'package:flutter/foundation.dart';

abstract final class RegistrationEmailDebugFixture {
  static const String alreadyUsedEmail = 'already-used@fixback.test';

  static const Duration responseDelay = Duration(milliseconds: 420);

  static Future<bool> check(String email) async {
    if (!kDebugMode) {
      throw StateError('Registration email availability is not connected.');
    }

    await Future<void>.delayed(responseDelay);

    return email.trim().toLowerCase() == alreadyUsedEmail;
  }
}
