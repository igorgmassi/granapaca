import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../config/app_build_info.dart';
import '../security/app_lock.dart';
import '../services/apk_installer.dart';
import '../services/app_update_service.dart';
import '../state/app_state.dart';
import '../theme/grana_theme.dart';

AppUpdateRelease _officialLatestReleasePointer() {
  return AppUpdateRelease(
    version: AppBuildInfo.defaultVersion,
    commitSha: '',
    apkUrl: AppUpdateService.defaultReleasesPageUri,
    releaseUrl: AppUpdateService.defaultReleasesPageUri,
    sha256: '',
    releaseNotes: '',
    source: AppUpdateSource.githubReleasesApi,
  );
}

String _formatBytesLabel(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1).replaceAll('.', ',')} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(1).replaceAll('.', ',')} MB';
}

String _shortenSha256(String sha256) {
  final clean = sha256.trim().toLowerCase();
  if (clean.length <= 20) return clean;
  return '${clean.substring(0, 12)}...${clean.substring(clean.length - 8)}';
}

class AppUpdateCard extends StatefulWidget {
  const AppUpdateCard({
    super.key,
    this.updateService,
    this.apkInstaller,
    this.appLock,
    this.isWebOverride,
  });

  final AppUpdateService? updateService;
  final ApkInstaller? apkInstaller;
  final AppLockController? appLock;
  final bool? isWebOverride;

  @override
  State<AppUpdateCard> createState() => _AppUpdateCardState();
}

class _AppUpdateCardState extends State<AppUpdateCard> {
  late AppUpdateService _updateService;
  late ApkInstaller _apkInstaller;
  late bool _ownsUpdateService;
  late bool _ownsApkInstaller;

  ApkDownloadCancelToken? _cancelToken;
  ExternalActivityToken? _activeInstallToken;
  ExternalActivityToken? _activePermissionToken;
  bool _checking = false;
  bool _downloading = false;
  bool _openingLink = false;
  int _checkGeneration = 0;
  int _downloadGeneration = 0;
  int _linkGeneration = 0;
  AppUpdateCheckResult? _checkResult;
  ApkDownloadProgress? _progress;
  ApkInstallResult? _installResult;

  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  bool get _canInstallDirectly => !_isWeb && _apkInstaller.canInstallDirectly;

  AppLockController? _resolveAppLock() =>
      widget.appLock ?? AppScope.readMaybe(context)?.appLock;

  void _releasePendingExternalTokens() {
    _activeInstallToken?.release(revokeGrace: true);
    _activeInstallToken = null;
    _activePermissionToken?.release(revokeGrace: true);
    _activePermissionToken = null;
  }

  @override
  void initState() {
    super.initState();
    _ownsUpdateService = widget.updateService == null;
    _updateService = widget.updateService ?? AppUpdateService();
    _ownsApkInstaller = widget.apkInstaller == null;
    _apkInstaller = widget.apkInstaller ?? createDefaultApkInstaller();
  }

  @override
  void didUpdateWidget(covariant AppUpdateCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.updateService != widget.updateService) {
      _checkGeneration++;
      _linkGeneration++;
      _checking = false;
      _openingLink = false;
      _checkResult = null;
      _installResult = null;
      if (_ownsUpdateService) {
        _updateService.dispose();
      }
      _ownsUpdateService = widget.updateService == null;
      _updateService = widget.updateService ?? AppUpdateService();
    }
    if (oldWidget.apkInstaller != widget.apkInstaller) {
      _downloadGeneration++;
      _linkGeneration++;
      _downloading = false;
      _openingLink = false;
      _progress = null;
      _installResult = null;
      _cancelToken?.cancel();
      _cancelToken = null;
      _releasePendingExternalTokens();
      if (_ownsApkInstaller) {
        _apkInstaller.dispose();
      }
      _ownsApkInstaller = widget.apkInstaller == null;
      _apkInstaller = widget.apkInstaller ?? createDefaultApkInstaller();
    }
  }

  @override
  void dispose() {
    _checkGeneration++;
    _downloadGeneration++;
    _linkGeneration++;
    _cancelToken?.cancel();
    _cancelToken = null;
    _releasePendingExternalTokens();
    if (_ownsUpdateService) {
      _updateService.dispose();
    }
    if (_ownsApkInstaller) {
      _apkInstaller.dispose();
    }
    super.dispose();
  }

  Future<void> _checkForUpdates() async {
    if (_checking || _downloading) return;
    final generation = ++_checkGeneration;
    _linkGeneration++;
    setState(() {
      _checking = true;
      _openingLink = false;
      _installResult = null;
    });
    final result = await _updateService.checkForUpdate();
    if (!mounted || generation != _checkGeneration) return;
    setState(() {
      _checking = false;
      _checkResult = result;
    });
  }

  Future<void> _startDownloadAndInstall(AppUpdateRelease release) async {
    if (_downloading || _checking) return;
    final token = ApkDownloadCancelToken();
    final generation = ++_downloadGeneration;
    _cancelToken = token;
    final lockToken = _resolveAppLock()?.acquireExternalActivity(
      ExternalActivityScope.apkInstaller,
    );
    _activeInstallToken?.release(revokeGrace: true);
    _activeInstallToken = lockToken;
    setState(() {
      _downloading = true;
      _progress = const ApkDownloadProgress(receivedBytes: 0);
      _installResult = null;
    });

    ApkInstallResult? result;
    try {
      result = await _apkInstaller.downloadAndInstall(
        release,
        cancelToken: token,
        onProgress: (progress) {
          if (!mounted ||
              generation != _downloadGeneration ||
              token.isCancelled) {
            return;
          }
          setState(() {
            _progress = progress;
          });
        },
      );
      if (result.status == ApkInstallStatus.installerLaunched) {
        lockToken?.retainForExternalLaunch();
      }
    } finally {
      lockToken?.release(revokeGrace: true);
      if (identical(_activeInstallToken, lockToken)) {
        _activeInstallToken = null;
      }
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
    }
    if (!mounted || generation != _downloadGeneration) return;
    setState(() {
      _downloading = false;
      _installResult = result;
    });
  }

  Future<void> _openOfficialApk(
    AppUpdateRelease release, {
    bool preferReleasePage = false,
  }) async {
    if (_openingLink || _checking || _downloading) return;
    final generation = ++_linkGeneration;
    setState(() {
      _openingLink = true;
      _installResult = null;
    });
    final result = await _apkInstaller.openOfficialDownload(
      release,
      preferReleasePage: preferReleasePage,
    );
    if (!mounted || generation != _linkGeneration) return;
    setState(() {
      _openingLink = false;
      _installResult = result;
    });
  }

  void _cancelDownload() {
    _cancelToken?.cancel();
  }

  Future<void> _openPermissionSettings() async {
    final generation = _downloadGeneration;
    final lockToken = _resolveAppLock()?.acquireExternalActivity(
      ExternalActivityScope.installPermissionSettings,
    );
    _activePermissionToken?.release(revokeGrace: true);
    _activePermissionToken = lockToken;
    var opened = false;
    try {
      opened = await _apkInstaller.openInstallPermissionSettings();
      if (opened) {
        lockToken?.retainForExternalLaunch();
      }
    } finally {
      lockToken?.release(revokeGrace: true);
      if (identical(_activePermissionToken, lockToken)) {
        _activePermissionToken = null;
      }
    }
    if (!mounted || generation != _downloadGeneration) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível abrir as permissões do Android automaticamente.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final buildLabel = _updateService.currentBuild.displayLabel;
    final check = _checkResult;
    final release = (!_checking && check?.hasUpdate == true)
        ? check!.release
        : null;
    final showUnsupportedOfficialLink =
        !_checking &&
        !_downloading &&
        check?.status == AppUpdateStatus.unsupportedPlatform;

    return Padding(
      key: const Key('settings_updates_card'),
      padding: const EdgeInsets.all(GranaSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: GranaSpacing.sm,
            runSpacing: GranaSpacing.xs,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: tokens.highContrast
                          ? scheme.surfaceContainerHigh
                          : scheme.primaryContainer,
                      shape: BoxShape.circle,
                      border: tokens.highContrast
                          ? Border.all(color: scheme.outline, width: 1.2)
                          : null,
                    ),
                    child: Icon(
                      Icons.system_update_outlined,
                      size: 19,
                      color: tokens.highContrast
                          ? scheme.onSurface
                          : scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: GranaSpacing.sm),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Atualizações e APK',
                          style: TextStyle(
                            fontFamily: granaBrandFontFamily,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          'Versão atual: $buildLabel',
                          key: const Key('updates_current_build_label'),
                          style: TextStyle(
                            fontFamily: granaUiFontFamily,
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (check != null && !_checking)
                _buildStatusBadge(context, check, scheme, tokens),
            ],
          ),
          if (_checking) ...[
            const SizedBox(height: GranaSpacing.md),
            Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: GranaSpacing.sm),
                Expanded(
                  child: Text(
                    'Consultando última release oficial no GitHub...',
                    style: TextStyle(
                      fontFamily: granaUiFontFamily,
                      fontSize: 13.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ] else if (check != null) ...[
            const SizedBox(height: GranaSpacing.md),
            _buildCheckBanner(context, check, scheme, tokens),
          ],
          if (release != null) ...[
            const SizedBox(height: GranaSpacing.sm),
            _buildReleaseDetails(release, scheme, tokens),
          ],
          if (_downloading) ...[
            const SizedBox(height: GranaSpacing.md),
            _buildDownloadProgress(scheme, tokens),
          ],
          if (_installResult != null && !_downloading) ...[
            const SizedBox(height: GranaSpacing.sm),
            _buildInstallResultBanner(_installResult!, scheme, tokens),
          ],
          const SizedBox(height: GranaSpacing.md),
          Wrap(
            spacing: GranaSpacing.sm,
            runSpacing: GranaSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!_downloading)
                OutlinedButton.icon(
                  key: const Key('updates_check_button'),
                  onPressed: _checking ? null : _checkForUpdates,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                    side: BorderSide(
                      color: tokens.highContrast
                          ? scheme.outline
                          : scheme.outlineVariant,
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    check == null
                        ? 'Verificar atualizações'
                        : 'Verificar novamente',
                  ),
                ),
              if (release != null && !_downloading && _canInstallDirectly)
                FilledButton.icon(
                  key: const Key('updates_download_install_button'),
                  onPressed: () => unawaited(_startDownloadAndInstall(release)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Baixar e atualizar'),
                ),
              if (release != null && !_downloading && !_canInstallDirectly)
                FilledButton.icon(
                  key: const Key('updates_open_apk_button'),
                  onPressed: _openingLink
                      ? null
                      : () => unawaited(_openOfficialApk(release)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  icon: const Icon(Icons.android_rounded, size: 18),
                  label: const Text('Baixar APK Android'),
                ),
              if (_downloading)
                OutlinedButton.icon(
                  key: const Key('updates_cancel_download_button'),
                  onPressed: _cancelDownload,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                    foregroundColor: scheme.error,
                    side: BorderSide(color: scheme.error),
                  ),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Cancelar'),
                ),
              if (_installResult?.status ==
                      ApkInstallStatus.permissionRequired &&
                  !_downloading &&
                  _canInstallDirectly)
                OutlinedButton.icon(
                  key: const Key('updates_open_permissions_button'),
                  onPressed: () => unawaited(_openPermissionSettings()),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text('Abrir permissões'),
                ),
              if (showUnsupportedOfficialLink)
                OutlinedButton.icon(
                  key: const Key('updates_open_official_link_button'),
                  onPressed: _openingLink
                      ? null
                      : () => unawaited(
                          _openOfficialApk(
                            _officialLatestReleasePointer(),
                            preferReleasePage: true,
                          ),
                        ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      GranaSpacing.alvoDeToque,
                      GranaSpacing.alvoDeToque,
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Baixar APK Android'),
                ),
            ],
          ),
          if (_isWeb && release == null && !showUnsupportedOfficialLink) ...[
            const SizedBox(height: GranaSpacing.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: WebApkDownloadShortcut(
                key: const Key('settings_web_apk_shortcut'),
                apkInstaller: _apkInstaller,
                isWebOverride: true,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(
    BuildContext context,
    AppUpdateCheckResult result,
    ColorScheme scheme,
    GranaTokens tokens,
  ) {
    final String label;
    final Color bg;
    final Color fg;

    switch (result.status) {
      case AppUpdateStatus.upToDate:
        label = 'Atualizado';
        bg = tokens.highContrast
            ? scheme.surfaceContainerHigh
            : tokens.mata.withValues(alpha: 0.14);
        fg = scheme.onSurface;
      case AppUpdateStatus.updateAvailable:
        label = 'Nova versão disponível';
        bg = scheme.primaryContainer;
        fg = scheme.onPrimaryContainer;
      case AppUpdateStatus.unsupportedPlatform:
        label = 'Link oficial';
        bg = scheme.surfaceContainerHigh;
        fg = scheme.onSurface;
      case AppUpdateStatus.error:
        label = 'Erro na consulta';
        bg = scheme.errorContainer;
        fg = scheme.onErrorContainer;
    }

    return Container(
      key: const Key('updates_status_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GranaRadius.pill),
        border: tokens.highContrast
            ? Border.all(color: scheme.outline, width: 1.1)
            : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: granaUiFontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildCheckBanner(
    BuildContext context,
    AppUpdateCheckResult result,
    ColorScheme scheme,
    GranaTokens tokens,
  ) {
    final IconData icon;
    final Color accent;
    final Color bg;
    final Color fg;

    switch (result.status) {
      case AppUpdateStatus.upToDate:
        icon = Icons.check_circle_outline_rounded;
        accent = tokens.highContrast ? scheme.onSurface : tokens.mata;
        bg = tokens.highContrast
            ? scheme.surfaceContainerHigh
            : tokens.mata.withValues(alpha: 0.08);
        fg = scheme.onSurface;
      case AppUpdateStatus.updateAvailable:
        icon = Icons.new_releases_outlined;
        accent = scheme.primary;
        bg = scheme.primaryContainer;
        fg = scheme.onPrimaryContainer;
      case AppUpdateStatus.unsupportedPlatform:
        icon = Icons.info_outline_rounded;
        accent = scheme.onSurfaceVariant;
        bg = scheme.surfaceContainerHigh;
        fg = scheme.onSurface;
      case AppUpdateStatus.error:
        icon = Icons.error_outline_rounded;
        accent = scheme.onErrorContainer;
        bg = scheme.errorContainer;
        fg = scheme.onErrorContainer;
    }

    return Container(
      padding: const EdgeInsets.all(GranaSpacing.sm),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GranaRadius.chip),
        border: tokens.highContrast
            ? Border.all(color: scheme.outline, width: 1.1)
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accent),
          const SizedBox(width: GranaSpacing.xs),
          Expanded(
            child: Text(
              result.message,
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 13.5,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReleaseDetails(
    AppUpdateRelease release,
    ColorScheme scheme,
    GranaTokens tokens,
  ) {
    final versionLine = release.buildNumber != null
        ? 'v${release.version}+${release.buildNumber}'
        : 'v${release.version}';
    final cleanCommit = release.commitSha.trim();
    final shortCommit = AppBuildInfo.isValidCommitSha(cleanCommit)
        ? ' (${cleanCommit.substring(0, 7)})'
        : '';

    return Container(
      key: const Key('updates_release_notes_box'),
      padding: const EdgeInsets.all(GranaSpacing.sm),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(GranaRadius.chip),
        border: tokens.highContrast
            ? Border.all(color: scheme.outline, width: 1.1)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Release $versionLine$shortCommit',
            style: TextStyle(
              fontFamily: granaBrandFontFamily,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          if (release.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: GranaSpacing.xs),
            Text(
              release.releaseNotes,
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 13,
                height: 1.4,
                color: scheme.onSurface,
              ),
            ),
          ],
          if (release.sha256.isNotEmpty) ...[
            const SizedBox(height: GranaSpacing.xs),
            Text(
              'SHA-256: ${_shortenSha256(release.sha256)}',
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 11.5,
                color: scheme.onSurface,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDownloadProgress(ColorScheme scheme, GranaTokens tokens) {
    final progress = _progress;
    final fraction = progress?.fraction;
    final received = progress?.receivedBytes ?? 0;
    final total = progress?.totalBytes;
    final detail = total != null && total > 0
        ? '${_formatBytesLabel(received)} de ${_formatBytesLabel(total)}'
        : '${_formatBytesLabel(received)} baixados';
    final percentText = fraction != null
        ? ' (${(fraction * 100).round()}%)'
        : '';

    return Column(
      key: const Key('updates_download_progress'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(GranaRadius.pill),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 8,
            backgroundColor: scheme.surfaceContainerHighest,
            color: scheme.primary,
          ),
        ),
        const SizedBox(height: GranaSpacing.xs),
        Text(
          'Baixando APK$percentText · $detail. A integridade SHA-256 será verificada antes de instalar.',
          style: TextStyle(
            fontFamily: granaUiFontFamily,
            fontSize: 12.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildInstallResultBanner(
    ApkInstallResult result,
    ColorScheme scheme,
    GranaTokens tokens,
  ) {
    final IconData icon;
    final Color bg;
    final Color fg;

    final Color iconColor;
    switch (result.status) {
      case ApkInstallStatus.installerLaunched:
      case ApkInstallStatus.openedExternalLink:
        icon = Icons.verified_outlined;
        bg = tokens.highContrast
            ? scheme.surfaceContainerHigh
            : tokens.mata.withValues(alpha: 0.1);
        fg = scheme.onSurface;
        iconColor = tokens.highContrast ? scheme.onSurface : tokens.mata;
      case ApkInstallStatus.permissionRequired:
        icon = Icons.warning_amber_rounded;
        bg = tokens.highContrast ? scheme.surfaceContainerHigh : tokens.milho;
        fg = tokens.highContrast ? scheme.onSurface : tokens.sobreMilho;
        iconColor = fg;
      case ApkInstallStatus.sha256Mismatch:
      case ApkInstallStatus.untrustedUrl:
      case ApkInstallStatus.error:
        icon = Icons.gpp_bad_outlined;
        bg = scheme.errorContainer;
        fg = scheme.onErrorContainer;
        iconColor = fg;
      case ApkInstallStatus.cancelled:
      case ApkInstallStatus.unsupportedPlatform:
        icon = Icons.info_outline_rounded;
        bg = scheme.surfaceContainerHigh;
        fg = scheme.onSurface;
        iconColor = fg;
    }

    return Container(
      key: const Key('updates_install_result_banner'),
      padding: const EdgeInsets.all(GranaSpacing.sm),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GranaRadius.chip),
        border: tokens.highContrast
            ? Border.all(color: scheme.outline, width: 1.1)
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: GranaSpacing.xs),
          Expanded(
            child: Text(
              result.message,
              style: TextStyle(
                fontFamily: granaUiFontFamily,
                fontSize: 13,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WebApkDownloadShortcut extends StatefulWidget {
  const WebApkDownloadShortcut({
    super.key,
    this.apkInstaller,
    this.isWebOverride,
    this.release,
  });

  final ApkInstaller? apkInstaller;
  final bool? isWebOverride;
  final AppUpdateRelease? release;

  @override
  State<WebApkDownloadShortcut> createState() => _WebApkDownloadShortcutState();
}

class _WebApkDownloadShortcutState extends State<WebApkDownloadShortcut> {
  late ApkInstaller _installer;
  late bool _ownsInstaller;
  bool _opening = false;
  int _openGeneration = 0;

  bool get _isWeb => widget.isWebOverride ?? kIsWeb;

  @override
  void initState() {
    super.initState();
    _ownsInstaller = widget.apkInstaller == null;
    _installer = widget.apkInstaller ?? createDefaultApkInstaller();
  }

  @override
  void didUpdateWidget(covariant WebApkDownloadShortcut oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apkInstaller != widget.apkInstaller) {
      _openGeneration++;
      _opening = false;
      if (_ownsInstaller) {
        _installer.dispose();
      }
      _ownsInstaller = widget.apkInstaller == null;
      _installer = widget.apkInstaller ?? createDefaultApkInstaller();
    }
  }

  @override
  void dispose() {
    _openGeneration++;
    if (_ownsInstaller) {
      _installer.dispose();
    }
    super.dispose();
  }

  Future<void> _openApkPage() async {
    if (_opening) return;
    final generation = ++_openGeneration;
    setState(() => _opening = true);
    final target = widget.release ?? _officialLatestReleasePointer();
    final result = await _installer.openOfficialDownload(
      target,
      preferReleasePage: widget.release == null,
    );
    if (!mounted || generation != _openGeneration) return;
    setState(() => _opening = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(result.message)));
  }

  @override
  Widget build(BuildContext context) {
    if (!_isWeb) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return TextButton.icon(
      onPressed: _opening ? null : () => unawaited(_openApkPage()),
      style: TextButton.styleFrom(
        minimumSize: const Size(
          GranaSpacing.alvoDeToque,
          GranaSpacing.alvoDeToque,
        ),
        tapTargetSize: MaterialTapTargetSize.padded,
        foregroundColor: scheme.onSurfaceVariant,
      ),
      icon: const Icon(Icons.android_rounded, size: 17),
      label: const Text(
        'Baixar app Android (.apk)',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: granaBrandFontFamily,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
