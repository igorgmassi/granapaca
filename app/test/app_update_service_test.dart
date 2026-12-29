import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/api/http_transport_base.dart';
import 'package:granapaca/config/app_build_info.dart';
import 'package:granapaca/services/app_update_service.dart';

const String _validSha256 =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const String _validSha256Upper =
    '0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF0123456789ABCDEF';
const String _commitA = '1111111222222233333334444444555555566666';
const String _commitB = 'aaaaaaa222222233333334444444555555566666';

typedef _Responder = Future<HttpTransportResponse> Function(
  HttpTransportRequest request,
);

class _FakeHttpTransport extends HttpTransport {
  _FakeHttpTransport(this._responder, {this.supported = true});

  final _Responder _responder;
  final bool supported;
  final List<HttpTransportRequest> requests = [];

  @override
  bool get isSupported => supported;

  @override
  Future<HttpTransportResponse> send(HttpTransportRequest request) {
    requests.add(request);
    return _responder(request);
  }
}

String _manifestJson({
  String version = '1.2.0',
  Object? buildNumber = 12,
  String commitSha = _commitB,
  String publishedAt = '2026-12-29T12:00:00Z',
  String apkUrl = 'https://github.com/igorgmassi/granapaca/releases/download/v1.2.0/granapaca-v1.2.0.apk',
  String? releaseUrl,
  String? sha256 = _validSha256,
  String releaseNotes = 'Melhorias de estabilidade.',
  bool? prerelease,
  bool? draft,
}) {
  final payload = <String, Object?>{
    'version': version,
    'buildNumber': buildNumber,
    'commitSha': commitSha,
    'publishedAt': publishedAt,
    'apkUrl': apkUrl,
    'sha256': sha256,
    'releaseNotes': releaseNotes,
  };
  if (releaseUrl != null) payload['releaseUrl'] = releaseUrl;
  if (prerelease != null) payload['prerelease'] = prerelease;
  if (draft != null) payload['draft'] = draft;
  return jsonEncode(payload);
}

String _githubReleaseJson({
  String tagName = 'v1.2.0',
  String targetCommitish = _commitB,
  bool prerelease = false,
  bool draft = false,
  String htmlUrl =
      'https://github.com/igorgmassi/granapaca/releases/tag/v1.2.0',
  String body = 'Notas da release.',
  List<Map<String, Object?>>? assets,
}) {
  return jsonEncode({
    'tag_name': tagName,
    'target_commitish': targetCommitish,
    'prerelease': prerelease,
    'draft': draft,
    'published_at': '2026-12-29T12:00:00Z',
    'html_url': htmlUrl,
    'body': body,
    'assets':
        assets ??
        [
          {
            'name': 'granapaca-v1.2.0.apk',
            'browser_download_url': 'https://github.com/igorgmassi/granapaca/releases/download/v1.2.0/granapaca-v1.2.0.apk',
            'digest': 'sha256:$_validSha256',
          },
        ],
  });
}

AppUpdateService _buildService(
  _FakeHttpTransport transport, {
  AppBuildInfo currentBuild = const AppBuildInfo(
    version: '1.0.0',
    buildNumber: 1,
    commitSha: _commitA,
  ),
  Uri? manifestUri,
  Uri? releaseApiUri,
  int maxRedirects = 3,
  int maxResponseBytes = AppUpdateService.defaultMaxResponseBytes,
  void Function()? onDispose,
}) {
  return AppUpdateService(
    transport: transport,
    currentBuild: currentBuild,
    manifestUri: manifestUri,
    releaseApiUri: releaseApiUri,
    maxRedirects: maxRedirects,
    maxResponseBytes: maxResponseBytes,
    clock: () => DateTime.utc(2026, 12, 29, 12, 0),
    onDispose: onDispose,
  );
}

void main() {
  group('AppBuildInfo', () {
    test('uses safe fallback defaults when dart-define values are absent', () {
      final info = AppBuildInfo.fromRaw(
        rawVersion: '',
        rawBuildNumber: 'abc',
        rawCommitSha: 'not-a-sha',
      );
      expect(info.version, AppBuildInfo.defaultVersion);
      expect(info.buildNumber, AppBuildInfo.defaultBuildNumber);
      expect(info.commitSha, AppBuildInfo.defaultCommitSha);
      expect(info.hasKnownCommitSha, isFalse);
      expect(info.shortCommitSha, isEmpty);
      expect(info.displayLabel, 'v1.0.0+1');

      final envInfo = AppBuildInfo.fromEnvironment();
      expect(envInfo.version, isNotEmpty);
      expect(envInfo.buildNumber, greaterThan(0));
    });

    test('normalizes valid version, build number, and commit SHA', () {
      final info = AppBuildInfo.fromRaw(
        rawVersion: ' v2.3.4 ',
        rawBuildNumber: '42',
        rawCommitSha: 'ABCDEF1234567890',
      );
      expect(info.version, '2.3.4');
      expect(info.buildNumber, 42);
      expect(info.commitSha, 'abcdef1234567890');
      expect(info.hasKnownCommitSha, isTrue);
      expect(info.shortCommitSha, 'abcdef1');
      expect(info.displayLabel, 'v2.3.4+42 (abcdef1)');

      final withBuildMeta = AppBuildInfo.fromRaw(
        rawVersion: 'v2.3.4+99',
        rawBuildNumber: '42',
        rawCommitSha: 'abcdef1',
      );
      expect(withBuildMeta.version, '2.3.4');
      expect(withBuildMeta.displayLabel, 'v2.3.4+42 (abcdef1)');
    });

    test('matches abbreviated and full commit SHAs by prefix', () {
      expect(AppBuildInfo.isSameCommitSha('1111111', _commitA), isTrue);
      expect(AppBuildInfo.isSameCommitSha('1111111', _commitB), isFalse);
      expect(AppBuildInfo.isSameCommitSha('11111', _commitA), isFalse);
    });
  });

  group('SemanticVersion', () {
    test('parses valid versions and rejects invalid ones', () {
      final parsed = SemanticVersion.tryParse('v1.2.3-beta.2+build.9');
      expect(parsed, isNotNull);
      expect(parsed!.major, 1);
      expect(parsed.minor, 2);
      expect(parsed.patch, 3);
      expect(parsed.isPrerelease, isTrue);
      expect(parsed.normalized, '1.2.3-beta.2');

      expect(SemanticVersion.tryParse(''), isNull);
      expect(SemanticVersion.tryParse('1.2'), isNull);
      expect(SemanticVersion.tryParse('1.2.3.4'), isNull);
      expect(SemanticVersion.tryParse('invalid'), isNull);
    });

    test('orders stable releases above prereleases', () {
      final alpha = SemanticVersion.tryParse('1.2.0-alpha.1')!;
      final beta2 = SemanticVersion.tryParse('1.2.0-beta.2')!;
      final beta10 = SemanticVersion.tryParse('1.2.0-beta.10')!;
      final stable = SemanticVersion.tryParse('1.2.0')!;
      final next = SemanticVersion.tryParse('1.2.1')!;

      expect(alpha.compareTo(beta2), lessThan(0));
      expect(beta2.compareTo(beta10), lessThan(0));
      expect(beta10.compareTo(stable), lessThan(0));
      expect(stable.compareTo(next), lessThan(0));

      final hugeA = SemanticVersion.tryParse('1.0.0-123456789012345678901234')!;
      final hugeB = SemanticVersion.tryParse('1.0.0-123456789012345678901235')!;
      final hugeShort = SemanticVersion.tryParse(
        '1.0.0-999999999999999999999',
      )!;
      expect(hugeA.compareTo(hugeB), lessThan(0));
      expect(hugeShort.compareTo(hugeA), lessThan(0));
    });
  });

  group('URL validation', () {
    test('allows only official HTTPS GitHub and objects CDN URLs', () {
      expect(
        AppUpdateService.tryParseTrustedAssetUrl(
          'https://github.com/igorgmassi/granapaca/releases/download/v1.0.1/granapaca-v1.0.1.apk',
        ),
        isNotNull,
      );
      expect(
        AppUpdateService.tryParseTrustedAssetUrl(
          'https://objects.githubusercontent.com/github-production-release-asset-123/456?response-content-disposition=attachment%3B%20filename%3Dapp.apk&X-Amz-Signature=dummy',
        ),
        isNotNull,
      );

      final rejected = [
        'http://github.com/igorgmassi/granapaca/releases/download/v1.0.1/app.apk',
        'https://github.com/other/granapaca/releases/download/v1.0.1/app.apk',
        'https://github.com/igorgmassi/other/releases/download/v1.0.1/app.apk',
        'https://github.com.evil.example/igorgmassi/granapaca/releases/latest',
        'https://objects.githubusercontent.com.evil.example/asset',
        'https://sub.objects.githubusercontent.com/asset',
        'https://objects.githubusercontent.com//',
        'https://objects.githubusercontent.com/',
        'https://evil.example/granapaca.apk',
        'https://@github.com/igorgmassi/granapaca/releases/latest',
        'https://user:pass@github.com/igorgmassi/granapaca/releases/latest',
        'https://github.com:8443/igorgmassi/granapaca/releases/latest',
        'https://github.com/igorgmassi/granapaca/../other/app.apk',
        'https://github.com/igorgmassi/granapaca/releases/../releases/latest',
        'https://github.com/igorgmassi/granapaca/releases/%2e%2e/other/app.apk',
        'https://github.com/igorgmassi/granapaca/releases/%2f/other/app.apk',
        'https://github.com/igorgmassi/granapaca/releases/%00/app.apk',
        'https://github.com/igorgmassi/granapaca/releases/%0d%0a/app.apk',
        'https://github.com/igorgmassi/granapaca\\@evil.example/app.apk',
        'https://api.github.com/repos/igorgmassi/granapaca/releases/latest',
      ];
      for (final url in rejected) {
        expect(
          AppUpdateService.tryParseTrustedAssetUrl(url),
          isNull,
          reason: 'Expected URL to be blocked: $url',
        );
      }
    });

    test('validates GitHub Releases API endpoint strictly', () {
      expect(
        AppUpdateService.isTrustedReleaseApiUri(
          AppUpdateService.defaultLatestReleaseApiUri,
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isTrustedReleaseApiUri(
          Uri.parse(
            'https://api.github.com/repos/other/granapaca/releases/latest',
          ),
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isTrustedReleaseApiUri(
          Uri.parse(
            'https://api.github.com/repos/igorgmassi/granapaca/releases/latest?per_page=1',
          ),
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isTrustedReleaseApiUri(
          Uri.parse(
            'http://api.github.com/repos/igorgmassi/granapaca/releases/latest',
          ),
        ),
        isFalse,
      );
    });
  });

  group('AppUpdateService.checkForUpdate', () {
    test('reports upToDate when version, build, and commit match', () async {
      final transport = _FakeHttpTransport(
        (_) async => HttpTransportResponse(
          statusCode: 200,
          body: _manifestJson(
            version: '1.0.0',
            buildNumber: 1,
            commitSha: _commitA.substring(0, 7),
          ),
        ),
      );
      final service = _buildService(transport);

      final result = await service.checkForUpdate();
      expect(result.status, AppUpdateStatus.upToDate);
      expect(result.hasUpdate, isFalse);
      expect(result.ignoredPrerelease, isFalse);
      expect(result.release?.version, '1.0.0');
      expect(
        transport.requests.single.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
      );
    });

    test(
      'reports updateAvailable for newer SemVer and normalizes SHA',
      () async {
        final transport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(
              version: 'v1.2.0',
              buildNumber: 12,
              sha256: _validSha256Upper,
            ),
          ),
        );
        final service = _buildService(transport);

        final result = await service.checkForUpdate();
        expect(result.status, AppUpdateStatus.updateAvailable);
        expect(result.hasUpdate, isTrue);
        expect(result.reason, AppUpdateReason.newerVersion);
        expect(result.release!.version, '1.2.0');
        expect(result.release!.buildNumber, 12);
        expect(result.release!.sha256, _validSha256);
        expect(result.release!.source, AppUpdateSource.manifest);
      },
    );

    test(
      'detects newer buildNumber and newer commitSha on same SemVer',
      () async {
        final buildTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(
              version: '1.0.0',
              buildNumber: 2,
              commitSha: _commitA,
            ),
          ),
        );
        final buildResult = await _buildService(buildTransport)
            .checkForUpdate();
        expect(buildResult.hasUpdate, isTrue);
        expect(buildResult.reason, AppUpdateReason.newerBuild);

        final commitTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(
              version: '1.0.0',
              buildNumber: 1,
              commitSha: _commitB,
            ),
          ),
        );
        final commitResult = await _buildService(commitTransport)
            .checkForUpdate();
        expect(commitResult.hasUpdate, isTrue);
        expect(commitResult.reason, AppUpdateReason.newerCommit);
      },
    );

    test(
      'ignores downgrades and unknown local dev SHA on same build',
      () async {
        final olderTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(version: '0.9.9', buildNumber: 99),
          ),
        );
        final olderResult = await _buildService(olderTransport)
            .checkForUpdate();
        expect(olderResult.status, AppUpdateStatus.upToDate);
        expect(olderResult.hasUpdate, isFalse);

        final devBuildTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(
              version: '1.0.0',
              buildNumber: 1,
              commitSha: _commitB,
            ),
          ),
        );
        final devResult = await _buildService(
          devBuildTransport,
          currentBuild: const AppBuildInfo(
            version: '1.0.0',
            buildNumber: 1,
            commitSha: 'dev',
          ),
        ).checkForUpdate();
        expect(devResult.status, AppUpdateStatus.upToDate);
        expect(devResult.hasUpdate, isFalse);
      },
    );

    test(
      'ignores prerelease manifests and SemVer prerelease versions',
      () async {
        final preFlagTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(version: '1.5.0', prerelease: true),
          ),
        );
        final preFlagResult = await _buildService(preFlagTransport)
            .checkForUpdate();
        expect(preFlagResult.status, AppUpdateStatus.upToDate);
        expect(preFlagResult.ignoredPrerelease, isTrue);
        expect(preFlagResult.release, isNull);

        final preSemverTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(version: '1.5.0-rc.1'),
          ),
        );
        final preSemverResult = await _buildService(preSemverTransport)
            .checkForUpdate();
        expect(preSemverResult.status, AppUpdateStatus.upToDate);
        expect(preSemverResult.ignoredPrerelease, isTrue);
        expect(preSemverResult.release, isNull);
      },
    );

    test('falls back to GitHub Releases API on 404 from latest.json', () async {
      final transport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(statusCode: 404, body: '');
        }
        if (req.uri == AppUpdateService.defaultLatestReleaseApiUri) {
          return HttpTransportResponse(
            statusCode: 200,
            body: _githubReleaseJson(tagName: 'v1.3.0'),
          );
        }
        fail('Unexpected URI: ${req.uri}');
      });
      final result = await _buildService(transport).checkForUpdate();
      expect(result.hasUpdate, isTrue);
      expect(result.release!.version, '1.3.0');
      expect(result.release!.source, AppUpdateSource.githubReleasesApi);
      expect(result.release!.sha256, _validSha256);
      expect(
        transport.requests[1].headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
      );
    });

    test('resolves sidecar .sha256 asset on GitHub API fallback', () async {
      final sidecarUrl =
          'https://github.com/igorgmassi/granapaca/releases/download/v1.3.0/granapaca-v1.3.0.apk.sha256';
      final transport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(statusCode: 404, body: '');
        }
        if (req.uri == AppUpdateService.defaultLatestReleaseApiUri) {
          return HttpTransportResponse(
            statusCode: 200,
            body: _githubReleaseJson(
              tagName: 'v1.3.0',
              assets: [
                {
                  'name': 'granapaca-v1.3.0.apk',
                  'browser_download_url': 'https://github.com/igorgmassi/granapaca/releases/download/v1.3.0/granapaca-v1.3.0.apk',
                },
                {
                  'name': 'granapaca-v1.3.0.apk.sha256',
                  'browser_download_url': sidecarUrl,
                },
              ],
            ),
          );
        }
        if (req.uri.toString() == sidecarUrl) {
          return const HttpTransportResponse(
            statusCode: 200,
            body: '$_validSha256  granapaca-v1.3.0.apk\n',
          );
        }
        fail('Unexpected URI: ${req.uri}');
      });
      final result = await _buildService(transport).checkForUpdate();
      expect(result.hasUpdate, isTrue);
      expect(result.release!.sha256, _validSha256);
    });

    test('ignores prerelease on GitHub Releases API fallback', () async {
      final transport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(statusCode: 404, body: '');
        }
        return HttpTransportResponse(
          statusCode: 200,
          body: _githubReleaseJson(tagName: 'v2.0.0', prerelease: true),
        );
      });
      final result = await _buildService(transport).checkForUpdate();
      expect(result.status, AppUpdateStatus.upToDate);
      expect(result.ignoredPrerelease, isTrue);
      expect(result.release, isNull);
    });

    test('handles offline, timeout, TLS, unsupportedWeb, rate limit, and HTTP errors', () async {
      final cases = <(HttpTransportException, AppUpdateErrorKind)>[
        (
          const HttpTransportException(
            kind: HttpTransportErrorKind.network,
            message: 'offline',
          ),
          AppUpdateErrorKind.offline,
        ),
        (
          const HttpTransportException(
            kind: HttpTransportErrorKind.timeout,
            message: 'timeout',
          ),
          AppUpdateErrorKind.timeout,
        ),
        (
          const HttpTransportException(
            kind: HttpTransportErrorKind.tls,
            message: 'tls',
          ),
          AppUpdateErrorKind.tls,
        ),
      ];
      for (final (exception, expectedKind) in cases) {
        final transport = _FakeHttpTransport((_) async => throw exception);
        final result = await _buildService(transport).checkForUpdate();
        expect(result.status, AppUpdateStatus.error);
        expect(result.errorKind, expectedKind);
      }

      final webTransport = _FakeHttpTransport(
        (_) async => throw UnsupportedError('web'),
        supported: false,
      );
      final webResult = await _buildService(webTransport).checkForUpdate();
      expect(webResult.status, AppUpdateStatus.unsupportedPlatform);
      expect(webTransport.requests, isEmpty);

      for (final code in [403, 429]) {
        final rateTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: code,
            body: 'rate limit details',
          ),
        );
        final rateResult = await _buildService(rateTransport).checkForUpdate();
        expect(rateResult.status, AppUpdateStatus.error);
        expect(rateResult.errorKind, AppUpdateErrorKind.rateLimited);
        expect(rateResult.httpStatusCode, code);
        expect(rateResult.message, isNot(contains('rate limit details')));
        expect(rateTransport.requests, hasLength(1));
      }

      final serverErrorTransport = _FakeHttpTransport(
        (_) async => const HttpTransportResponse(
          statusCode: 500,
          body: 'internal trace',
        ),
      );
      final serverResult = await _buildService(serverErrorTransport)
          .checkForUpdate();
      expect(serverResult.errorKind, AppUpdateErrorKind.httpError);
      expect(serverResult.message, isNot(contains('internal trace')));
    });

    test('follows trusted redirect chain and blocks external redirects', () async {
      final cdnUri =
          'https://objects.githubusercontent.com/release-assets/latest.json?sig=dummy';
      final validTransport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(
            statusCode: 302,
            headers: {
              'location':
                  '/igorgmassi/granapaca/releases/download/v1.2.0/latest.json',
            },
            body: '',
          );
        }
        if (req.uri.host == 'github.com') {
          return HttpTransportResponse(
            statusCode: 302,
            headers: {'location': cdnUri},
            body: '',
          );
        }
        return HttpTransportResponse(statusCode: 200, body: _manifestJson());
      });
      final validResult = await _buildService(validTransport).checkForUpdate();
      expect(validResult.hasUpdate, isTrue);
      expect(validTransport.requests, hasLength(3));

      final evilRedirectTransport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(
            statusCode: 302,
            headers: {'location': 'https://evil.example/latest.json'},
            body: '',
          );
        }
        fail('Must never follow redirect to untrusted host: ${req.uri}');
      });
      final evilResult = await _buildService(evilRedirectTransport)
          .checkForUpdate();
      expect(evilResult.status, AppUpdateStatus.error);
      expect(evilResult.errorKind, AppUpdateErrorKind.untrustedUrl);
      expect(evilRedirectTransport.requests, hasLength(1));

      final downgradeTransport = _FakeHttpTransport(
        (_) async => const HttpTransportResponse(
          statusCode: 302,
          headers: {
            'location': 'http://objects.githubusercontent.com/release-assets/latest.json',
          },
          body: '',
        ),
      );
      final downgradeResult = await _buildService(downgradeTransport)
          .checkForUpdate();
      expect(downgradeResult.errorKind, AppUpdateErrorKind.untrustedUrl);

      final traversalRedirectTransport = _FakeHttpTransport(
        (_) async => const HttpTransportResponse(
          statusCode: 302,
          headers: {
            'location': '/igorgmassi/granapaca/releases/../releases/download/v1.2.0/latest.json',
          },
          body: '',
        ),
      );
      final traversalRedirectResult = await _buildService(
        traversalRedirectTransport,
      ).checkForUpdate();
      expect(
        traversalRedirectResult.errorKind,
        AppUpdateErrorKind.untrustedUrl,
      );
      expect(traversalRedirectTransport.requests, hasLength(1));

      final traversalQuerySchemeTransport = _FakeHttpTransport(
        (_) async => const HttpTransportResponse(
          statusCode: 302,
          headers: {
            'location': '/igorgmassi/granapaca/releases/../releases/download/v1.2.0/latest.json?x=https://a',
          },
          body: '',
        ),
      );
      final traversalQuerySchemeResult = await _buildService(
        traversalQuerySchemeTransport,
      ).checkForUpdate();
      expect(
        traversalQuerySchemeResult.errorKind,
        AppUpdateErrorKind.untrustedUrl,
      );
      expect(traversalQuerySchemeTransport.requests, hasLength(1));

      final queryAtSignRedirectTransport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(
            statusCode: 302,
            headers: {
              'location': '/igorgmassi/granapaca/releases/download/v1.2.0/latest.json?x=https://user@example.com',
            },
            body: '',
          );
        }
        return HttpTransportResponse(statusCode: 200, body: _manifestJson());
      });
      final queryAtSignResult = await _buildService(
        queryAtSignRedirectTransport,
      ).checkForUpdate();
      expect(queryAtSignResult.hasUpdate, isTrue);
      expect(queryAtSignRedirectTransport.requests, hasLength(2));

      for (final malformedLocation in [
        'https://[invalid',
        'https://github.com:abc/latest.json',
        '/igorgmassi/granapaca/%ZZ',
        'https://@github.com/igorgmassi/granapaca/releases/latest',
      ]) {
        final malformedTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 302,
            headers: {'location': malformedLocation},
            body: '',
          ),
        );
        final malformedResult = await _buildService(malformedTransport)
            .checkForUpdate();
        expect(
          malformedResult.status,
          AppUpdateStatus.error,
          reason: 'Expected error for malformed Location: $malformedLocation',
        );
        expect(
          malformedResult.errorKind,
          AppUpdateErrorKind.untrustedUrl,
          reason:
              'Expected untrustedUrl for malformed Location: $malformedLocation',
        );
        expect(malformedTransport.requests, hasLength(1));
      }

      final loopTransport = _FakeHttpTransport(
        (_) async => const HttpTransportResponse(
          statusCode: 302,
          headers: {
            'location': 'https://github.com/igorgmassi/granapaca/releases/latest/download/latest.json',
          },
          body: '',
        ),
      );
      final loopResult = await _buildService(
        loopTransport,
        maxRedirects: 2,
      ).checkForUpdate();
      expect(loopResult.status, AppUpdateStatus.error);
      expect(loopResult.errorKind, AppUpdateErrorKind.offline);
      expect(loopTransport.requests, hasLength(3));
    });

    test('blocks untrusted apkUrl, releaseUrl, and configured URIs', () async {
      final badApkTransport = _FakeHttpTransport(
        (_) async => HttpTransportResponse(
          statusCode: 200,
          body: _manifestJson(apkUrl: 'https://evil.example/app.apk'),
        ),
      );
      final badApkResult = await _buildService(badApkTransport)
          .checkForUpdate();
      expect(badApkResult.errorKind, AppUpdateErrorKind.untrustedUrl);

      final badReleaseUrlTransport = _FakeHttpTransport(
        (_) async => HttpTransportResponse(
          statusCode: 200,
          body: _manifestJson(
            releaseUrl:
                'https://github.com/other/granapaca/releases/tag/v1.2.0',
          ),
        ),
      );
      final badReleaseUrlResult = await _buildService(badReleaseUrlTransport)
          .checkForUpdate();
      expect(badReleaseUrlResult.errorKind, AppUpdateErrorKind.untrustedUrl);

      final badManifestTransport = _FakeHttpTransport(
        (_) async => fail('Must not issue request for untrusted manifest URI'),
      );
      final badManifestResult = await _buildService(
        badManifestTransport,
        manifestUri: Uri.parse('https://evil.example/latest.json'),
      ).checkForUpdate();
      expect(badManifestResult.errorKind, AppUpdateErrorKind.untrustedUrl);
      expect(badManifestTransport.requests, isEmpty);
    });

    test('rejects invalid SHA-256 digests and malformed or oversized JSON', () async {
      final badDigests = [
        null,
        '',
        'abc123',
        '0' * 63,
        '0' * 65,
        'g' * 64,
        'sha256:$_validSha256',
      ];
      for (final digest in badDigests) {
        final transport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(sha256: digest),
          ),
        );
        final result = await _buildService(transport).checkForUpdate();
        expect(
          result.errorKind,
          AppUpdateErrorKind.invalidSha256,
          reason: 'Expected invalidSha256 for digest: $digest',
        );
      }

      final invalidJsonTransport = _FakeHttpTransport(
        (_) async => const HttpTransportResponse(statusCode: 200, body: '{bad'),
      );
      expect(
        (await _buildService(invalidJsonTransport).checkForUpdate()).errorKind,
        AppUpdateErrorKind.invalidResponse,
      );

      final arrayJsonTransport = _FakeHttpTransport(
        (_) async => const HttpTransportResponse(statusCode: 200, body: '[]'),
      );
      expect(
        (await _buildService(arrayJsonTransport).checkForUpdate()).errorKind,
        AppUpdateErrorKind.invalidResponse,
      );

      final oversizedTransport = _FakeHttpTransport(
        (_) async => HttpTransportResponse(
          statusCode: 200,
          body: _manifestJson(releaseNotes: 'A' * 512),
        ),
      );
      expect(
        (await _buildService(
          oversizedTransport,
          maxResponseBytes: 128,
        ).checkForUpdate()).errorKind,
        AppUpdateErrorKind.invalidResponse,
      );

      final multibytePayload = _manifestJson(releaseNotes: 'á' * 120);
      expect(multibytePayload.length, lessThan(500));
      expect(utf8.encode(multibytePayload).length, greaterThan(500));
      final multibyteOversizedTransport = _FakeHttpTransport(
        (_) async =>
            HttpTransportResponse(statusCode: 200, body: multibytePayload),
      );
      expect(
        (await _buildService(
          multibyteOversizedTransport,
          maxResponseBytes: 500,
        ).checkForUpdate()).errorKind,
        AppUpdateErrorKind.invalidResponse,
      );

      final large404FallbackTransport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return HttpTransportResponse(statusCode: 404, body: 'x' * 1024);
        }
        return HttpTransportResponse(
          statusCode: 200,
          body: _githubReleaseJson(tagName: 'v1.4.0'),
        );
      });
      final large404Result = await _buildService(
        large404FallbackTransport,
        maxResponseBytes: 800,
      ).checkForUpdate();
      expect(large404Result.hasUpdate, isTrue);
      expect(large404Result.release!.version, '1.4.0');

      final untrustedApiFallbackTransport = _FakeHttpTransport(
        (req) async => const HttpTransportResponse(statusCode: 404, body: ''),
      );
      final untrustedApiResult = await _buildService(
        untrustedApiFallbackTransport,
        releaseApiUri: Uri.parse('https://evil.example/releases/latest'),
      ).checkForUpdate();
      expect(untrustedApiResult.errorKind, AppUpdateErrorKind.untrustedUrl);
      expect(untrustedApiFallbackTransport.requests, hasLength(1));

      final draftTransport = _FakeHttpTransport(
        (_) async => HttpTransportResponse(
          statusCode: 200,
          body: _manifestJson(version: '1.9.0', draft: true),
        ),
      );
      final draftResult = await _buildService(draftTransport).checkForUpdate();
      expect(draftResult.status, AppUpdateStatus.upToDate);
      expect(draftResult.ignoredPrerelease, isTrue);
      expect(draftResult.release, isNull);

      for (final badBuild in [0, -1, 1.5, 'abc']) {
        final badBuildTransport = _FakeHttpTransport(
          (_) async => HttpTransportResponse(
            statusCode: 200,
            body: _manifestJson(buildNumber: badBuild),
          ),
        );
        expect(
          (await _buildService(badBuildTransport).checkForUpdate()).errorKind,
          AppUpdateErrorKind.invalidResponse,
          reason: 'Expected invalidResponse for buildNumber: $badBuild',
        );
      }

      final noApkApiTransport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(statusCode: 404, body: '');
        }
        return HttpTransportResponse(
          statusCode: 200,
          body: _githubReleaseJson(assets: const []),
        );
      });
      expect(
        (await _buildService(noApkApiTransport).checkForUpdate()).errorKind,
        AppUpdateErrorKind.notFound,
      );

      final sidecarUrl =
          'https://github.com/igorgmassi/granapaca/releases/download/v1.3.0/granapaca-v1.3.0.apk.sha256';
      for (final sidecarResp in [
        const HttpTransportResponse(statusCode: 200, body: '   '),
        const HttpTransportResponse(statusCode: 200, body: 'not-a-hash'),
        const HttpTransportResponse(statusCode: 404, body: ''),
      ]) {
        final badSidecarTransport = _FakeHttpTransport((req) async {
          if (req.uri == AppUpdateService.defaultLatestManifestUri) {
            return const HttpTransportResponse(statusCode: 404, body: '');
          }
          if (req.uri == AppUpdateService.defaultLatestReleaseApiUri) {
            return HttpTransportResponse(
              statusCode: 200,
              body: _githubReleaseJson(
                tagName: 'v1.3.0',
                assets: [
                  {
                    'name': 'granapaca-v1.3.0.apk',
                    'browser_download_url': 'https://github.com/igorgmassi/granapaca/releases/download/v1.3.0/granapaca-v1.3.0.apk',
                  },
                  {
                    'name': 'granapaca-v1.3.0.apk.sha256',
                    'browser_download_url': sidecarUrl,
                  },
                ],
              ),
            );
          }
          return sidecarResp;
        });
        final badSidecarResult = await _buildService(badSidecarTransport)
            .checkForUpdate();
        expect(badSidecarResult.status, AppUpdateStatus.error);
        expect(
          badSidecarResult.errorKind,
          sidecarResp.statusCode == 404
              ? AppUpdateErrorKind.notFound
              : AppUpdateErrorKind.invalidSha256,
        );
      }

      final surrogateNotes = '${'a' * 4095}\u{1F600}tail\u0000';
      final notesTransport = _FakeHttpTransport(
        (_) async => HttpTransportResponse(
          statusCode: 200,
          body: _manifestJson(releaseNotes: surrogateNotes),
        ),
      );
      final notesResult = await _buildService(notesTransport).checkForUpdate();
      expect(notesResult.hasUpdate, isTrue);
      expect(notesResult.release!.releaseNotes.length, 4095);
      expect(notesResult.release!.releaseNotes, isNot(contains('\u0000')));

      final missingDigestApiTransport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(statusCode: 404, body: '');
        }
        return HttpTransportResponse(
          statusCode: 200,
          body: _githubReleaseJson(
            assets: [
              {
                'name': 'granapaca-v1.2.0.apk',
                'browser_download_url': 'https://github.com/igorgmassi/granapaca/releases/download/v1.2.0/granapaca-v1.2.0.apk',
              },
            ],
          ),
        );
      });
      expect(
        (await _buildService(
          missingDigestApiTransport,
        ).checkForUpdate()).errorKind,
        AppUpdateErrorKind.invalidSha256,
      );

      final invalidDigestApiTransport = _FakeHttpTransport((req) async {
        if (req.uri == AppUpdateService.defaultLatestManifestUri) {
          return const HttpTransportResponse(statusCode: 404, body: '');
        }
        return HttpTransportResponse(
          statusCode: 200,
          body: _githubReleaseJson(
            assets: [
              {
                'name': 'granapaca-v1.2.0.apk',
                'browser_download_url': 'https://github.com/igorgmassi/granapaca/releases/download/v1.2.0/granapaca-v1.2.0.apk',
                'digest': 'sha256:short',
              },
            ],
          ),
        );
      });
      expect(
        (await _buildService(
          invalidDigestApiTransport,
        ).checkForUpdate()).errorKind,
        AppUpdateErrorKind.invalidSha256,
      );
    });

    test(
      'dispose is idempotent and prevents requests after or during disposal',
      () async {
        var disposeCount = 0;
        final completer = Completer<HttpTransportResponse>();
        final transport = _FakeHttpTransport((_) => completer.future);
        final service = _buildService(
          transport,
          onDispose: () => disposeCount++,
        );

        final inFlight = service.checkForUpdate();
        service.dispose();
        service.dispose();
        expect(service.isDisposed, isTrue);
        expect(disposeCount, 1);

        completer.complete(
          const HttpTransportResponse(statusCode: 404, body: ''),
        );
        final inFlightResult = await inFlight;
        expect(inFlightResult.status, AppUpdateStatus.error);
        expect(inFlightResult.errorKind, AppUpdateErrorKind.disposed);
        expect(transport.requests, hasLength(1));

        final afterResult = await service.checkForUpdate();
        expect(afterResult.errorKind, AppUpdateErrorKind.disposed);
        expect(transport.requests, hasLength(1));
      },
    );
  });
}
