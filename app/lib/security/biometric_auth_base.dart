/// Outcome of an OS biometric unlock prompt.
enum BiometricAuthResult { authenticated, cancelled, unavailable, failed }

/// Injectable biometric verification contract so native OS authenticators and
/// deterministic tests share the exact same interface without third-party
/// native plugins (RF-04).
abstract class BiometricAuthenticator {
  Future<bool> isAvailable();

  Future<BiometricAuthResult> authenticate({required String localizedReason});
}

/// Optional extension implemented by native authenticators that can abort an
/// active OS prompt when the lock screen or controller is disposed.
abstract class CancellableBiometricAuthenticator
    extends BiometricAuthenticator {
  void cancel();
}

/// Safe cross-platform default when device biometrics are unavailable.
class UnavailableBiometricAuthenticator implements BiometricAuthenticator {
  const UnavailableBiometricAuthenticator();

  @override
  Future<bool> isAvailable() async => false;

  @override
  Future<BiometricAuthResult> authenticate({
    required String localizedReason,
  }) async => BiometricAuthResult.unavailable;
}
