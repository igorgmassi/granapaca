import 'apk_installer_base.dart';
import 'apk_installer_stub.dart'
    if (dart.library.js_interop) 'apk_installer_web.dart'
    if (dart.library.io) 'apk_installer_io.dart'
    as impl;

export 'apk_installer_base.dart';

ApkInstaller createDefaultApkInstaller() => impl.createDefaultApkInstaller();
