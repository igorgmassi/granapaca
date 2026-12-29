import 'biometric_auth_base.dart';

BiometricAuthenticator createDefaultBiometricAuthenticator() =>
    const UnavailableBiometricAuthenticator();
