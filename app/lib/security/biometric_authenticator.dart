import 'biometric_auth_base.dart';
import 'biometric_authenticator_stub.dart'
    if (dart.library.io) 'biometric_authenticator_io.dart'
    as impl;

export 'biometric_auth_base.dart';

BiometricAuthenticator createDefaultBiometricAuthenticator() =>
    impl.createDefaultBiometricAuthenticator();
