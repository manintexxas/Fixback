abstract final class AuthValidators {
  static bool isValidEmailSyntax(String value) {
    final email = value.trim();

    if (email.isEmpty || email.length > 254) return false;

    final atIndex = email.indexOf('@');
    if (atIndex <= 0 || atIndex != email.lastIndexOf('@')) return false;

    final localPart = email.substring(0, atIndex);
    final domain = email.substring(atIndex + 1);

    if (localPart.length > 64 || domain.isEmpty || domain.length > 253) {
      return false;
    }

    if (localPart.startsWith('.') ||
        localPart.endsWith('.') ||
        localPart.contains('..') ||
        email.contains(RegExp(r'\s'))) {
      return false;
    }

    final labels = domain.split('.');
    if (labels.length < 2) return false;

    return labels.every((label) {
      if (label.isEmpty ||
          label.length > 63 ||
          label.startsWith('-') ||
          label.endsWith('-')) {
        return false;
      }

      return RegExp(r'^[A-Za-z0-9-]+$').hasMatch(label);
    });
  }

  static bool isUsernameLengthValid(String value) =>
      value.length >= 3 && value.length <= 30;

  static bool isPasswordPolicyValid(String value) {
    if (value.length < 8) return false;

    return RegExp(r'[A-Z]').hasMatch(value) &&
        RegExp(r'[a-z]').hasMatch(value) &&
        RegExp(r'[0-9]').hasMatch(value) &&
        RegExp(r'[^A-Za-z0-9\s]').hasMatch(value);
  }
}
