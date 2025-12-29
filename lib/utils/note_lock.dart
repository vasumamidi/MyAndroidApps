import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoteLock {
  static final LocalAuthentication auth = LocalAuthentication();

  // Save PIN for a note
  static Future<void> setPin(String uri, String pin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pin_$uri', pin);
  }

  // Get PIN
  static Future<String?> getPin(String uri) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('pin_$uri');
  }

  // Check fingerprint
  static Future<bool> authenticateBiometric() async {
    try {
      return await auth.authenticate(
        localizedReason: 'Unlock your note',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } on PlatformException {
      return false;
    }
  }
// Save fingerprint preference
  static Future<void> setUseFingerprint(String uri, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fingerprint_$uri', value);
  }

// Get fingerprint preference
  static Future<bool> getUseFingerprint(String uri) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('fingerprint_$uri') ?? false;
  }

// Check if biometric is available
  static Future<bool> isBiometricAvailable() async {
    return await auth.canCheckBiometrics;
  }

  // Remove PIN
  static Future<void> removePin(String uri) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pin_$uri');
  }
}
