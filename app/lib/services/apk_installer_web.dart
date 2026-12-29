import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'apk_installer_base.dart';
import 'app_update_service.dart';

@JS('window')
external JSObject get _window;

typedef ExternalUrlOpener = bool Function(Uri uri);

class WebApkInstaller implements ApkInstaller {
  WebApkInstaller({ExternalUrlOpener? openUrl})
    : _openUrl = openUrl ?? _defaultOpenUrl;

  final ExternalUrlOpener _openUrl;
  bool _disposed = false;

  @override
  bool get canInstallDirectly => false;

  @override
  bool get canOpenOfficialLink => true;

  @override
  Future<ApkInstallResult> downloadAndInstall(
    AppUpdateRelease release, {
    ApkDownloadProgressCallback? onProgress,
    ApkDownloadCancelToken? cancelToken,
  }) => openOfficialDownload(release, preferReleasePage: false);

  @override
  Future<ApkInstallResult> openOfficialDownload(
    AppUpdateRelease release, {
    bool preferReleasePage = false,
  }) async {
    if (_disposed) {
      return const ApkInstallResult(
        status: ApkInstallStatus.cancelled,
        message: 'Ação cancelada.',
      );
    }

    final uri = selectTrustedOfficialUri(
      release,
      preferReleasePage: preferReleasePage,
    );
    if (uri == null) {
      return const ApkInstallResult(
        status: ApkInstallStatus.untrustedUrl,
        message: 'Endereço de download fora dos hosts oficiais permitidos.',
      );
    }

    try {
      final opened = _openUrl(uri);
      if (!opened) {
        return ApkInstallResult(
          status: ApkInstallStatus.error,
          openedUrl: uri,
          message:
              'O navegador bloqueou a abertura da página oficial de download.',
        );
      }
      return ApkInstallResult(
        status: ApkInstallStatus.openedExternalLink,
        openedUrl: uri,
        message: 'Página oficial do APK aberta em nova aba.',
      );
    } catch (_) {
      return ApkInstallResult(
        status: ApkInstallStatus.error,
        openedUrl: uri,
        message: 'Não foi possível abrir o link oficial de download.',
      );
    }
  }

  @override
  Future<bool> openInstallPermissionSettings() async => false;

  @override
  void dispose() {
    _disposed = true;
  }

  static bool _defaultOpenUrl(Uri uri) {
    _window.callMethod<JSAny?>(
      'open'.toJS,
      uri.toString().toJS,
      '_blank'.toJS,
      'noopener,noreferrer'.toJS,
    );
    return true;
  }
}

ApkInstaller createDefaultApkInstaller() => WebApkInstaller();
