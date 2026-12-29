import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/services/apk_installer.dart';
import 'package:granapaca/services/apk_installer_io.dart';
import 'package:granapaca/services/app_update_service.dart';

String _sha256Hex(List<int> bytes) {
  final hasher = Sha256StreamingHasher();
  hasher.add(bytes);
  return hasher.finishHex();
}

AppUpdateRelease _buildRelease({
  Uri? apkUrl,
  Uri? releaseUrl,
  required String sha256,
}) {
  return AppUpdateRelease(
    version: '1.2.0',
    buildNumber: 12,
    commitSha: 'abcdef1234567890abcdef1234567890abcdef12',
    publishedAtUtc: DateTime.utc(2026, 12, 29, 12, 0),
    apkUrl:
        apkUrl ??
        Uri.parse(
          'https://github.com/igorgmassi/granapaca/releases/download/v1.2.0/granapaca-v1.2.0.apk',
        ),
    releaseUrl:
        releaseUrl ??
        Uri.parse('https://github.com/igorgmassi/granapaca/releases/tag/v1.2.0'),
    sha256: sha256,
    releaseNotes: 'Melhorias de desempenho e segurança.',
    source: AppUpdateSource.manifest,
  );
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = <String, List<String>>{};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name.toLowerCase()] = <String>[value.toString()];
  }

  @override
  String? value(String name) {
    final list = _values[name.toLowerCase()];
    if (list == null || list.isEmpty) return null;
    return list.first;
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse({
    required this.statusCode,
    required this._stream,
    int? contentLength,
    Map<String, String>? headers,
  }) : contentLength = contentLength ?? -1,
       headers = _FakeHttpHeaders() {
    headers?.forEach((k, v) {
      this.headers.set(k, v);
    });
  }

  @override
  final int statusCode;

  @override
  final int contentLength;

  @override
  final HttpHeaders headers;

  final Stream<List<int>> _stream;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return _stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this.uri, this._responder);

  @override
  final Uri uri;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  final Future<HttpClientResponse> Function(Uri uri, HttpHeaders headers)
  _responder;

  @override
  Future<HttpClientResponse> close() => _responder(uri, headers);

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._responder);

  final Future<HttpClientResponse> Function(Uri uri, HttpHeaders headers)
  _responder;

  @override
  Duration? connectionTimeout;

  bool closed = false;
  final List<Uri> requestedUris = <Uri>[];

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requestedUris.add(url);
    return _FakeHttpClientRequest(url, _responder);
  }

  @override
  void close({bool force = false}) {
    closed = true;
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Sha256StreamingHasher', () {
    test('matches standard NIST vectors across empty and single-block input', () {
      expect(
        _sha256Hex(const <int>[]),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        _sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        _sha256Hex(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('produces identical digest when fed byte by byte across block boundaries', () {
      final payload = Uint8List.fromList(List<int>.generate(257, (i) => i % 256));
      final singlePass = _sha256Hex(payload);

      final streamed = Sha256StreamingHasher();
      for (var i = 0; i < payload.length; i++) {
        streamed.add(payload, i, i + 1);
      }
      expect(streamed.finishHex(), singlePass);
      expect(constantTimeEqualsHex(singlePass, singlePass.toUpperCase()), isTrue);
      expect(constantTimeEqualsHex(singlePass, '0' * 64), isFalse);
    });
  });

  group('IoApkInstaller', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('granapaca_apk_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('downloads in chunks, reports progress, verifies SHA-256 and launches installer', () async {
      final part1 = utf8.encode('PK\x03\x04-chunk-one-');
      final part2 = utf8.encode('chunk-two-payload');
      final fullPayload = <int>[...part1, ...part2];
      final expectedSha = _sha256Hex(fullPayload);
      final updatesDir = Directory('${tempRoot.path}/apk_updates');
      final progressEvents = <ApkDownloadProgress>[];

      String? installedPath;
      String? installedSha;
      late _FakeHttpClient fakeClient;

      final installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () {
          fakeClient = _FakeHttpClient((uri, headers) async {
            expect(headers.value('authorization'), isNull);
            return _FakeHttpClientResponse(
              statusCode: 200,
              contentLength: fullPayload.length,
              stream: Stream<List<int>>.fromIterable(<List<int>>[part1, part2]),
            );
          });
          return fakeClient;
        },
        nativeInstaller: (filePath, sha256) async {
          installedPath = filePath;
          installedSha = sha256;
          return <Object?, Object?>{
            'status': 'installer_launched',
            'computedSha256': sha256,
          };
        },
      );

      final result = await installer.downloadAndInstall(
        _buildRelease(sha256: expectedSha),
        onProgress: progressEvents.add,
      );

      expect(result.status, ApkInstallStatus.installerLaunched);
      expect(result.isSuccess, isTrue);
      expect(result.computedSha256, expectedSha);
      expect(result.bytesDownloaded, fullPayload.length);
      expect(installedSha, expectedSha);
      expect(installedPath, isNotNull);
      expect(File(installedPath!).existsSync(), isTrue);
      expect(await File(installedPath!).readAsBytes(), fullPayload);
      expect(progressEvents.length, 2);
      expect(progressEvents.first.receivedBytes, part1.length);
      expect(progressEvents.last.fraction, 1.0);
      expect(fakeClient.closed, isTrue);

      installer.dispose();
    });

    test('deletes downloaded file immediately when SHA-256 mismatches', () async {
      final payload = utf8.encode('corrupted-apk-bytes');
      final wrongSha = 'a' * 64;
      final updatesDir = Directory('${tempRoot.path}/apk_updates');
      var nativeCalled = false;

      final installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: payload.length,
            stream: Stream<List<int>>.value(payload),
          );
        }),
        nativeInstaller: (_, _) async {
          nativeCalled = true;
          return <Object?, Object?>{'status': 'installer_launched'};
        },
      );

      final result = await installer.downloadAndInstall(
        _buildRelease(sha256: wrongSha),
      );

      expect(result.status, ApkInstallStatus.sha256Mismatch);
      expect(result.expectedSha256, wrongSha);
      expect(result.computedSha256, _sha256Hex(payload));
      expect(nativeCalled, isFalse);
      expect(updatesDir.listSync(), isEmpty);

      installer.dispose();
    });

    test('cancels in-flight stream and cleans up temporary file', () async {
      final controller = StreamController<List<int>>();
      final updatesDir = Directory('${tempRoot.path}/apk_updates');
      final cancelToken = ApkDownloadCancelToken();

      final installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: 1024,
            stream: controller.stream,
          );
        }),
        nativeInstaller: (_, _) async =>
            <Object?, Object?>{'status': 'installer_launched'},
      );

      final future = installer.downloadAndInstall(
        _buildRelease(sha256: 'b' * 64),
        cancelToken: cancelToken,
        onProgress: (_) => cancelToken.cancel(),
      );

      controller.add(utf8.encode('partial-chunk'));
      final result = await future;
      await controller.close();

      expect(result.status, ApkInstallStatus.cancelled);
      expect(updatesDir.listSync(), isEmpty);

      installer.dispose();
    });

    test('blocks untrusted initial URL and redirects to untrusted host or traversal', () async {
      final updatesDir = Directory('${tempRoot.path}/apk_updates');
      var networkCalls = 0;

      final installerUntrusted = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          networkCalls++;
          return _FakeHttpClientResponse(
            statusCode: 200,
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );

      final untrustedResult = await installerUntrusted.downloadAndInstall(
        _buildRelease(
          apkUrl: Uri.parse('https://evil.example/granapaca.apk'),
          releaseUrl: Uri.parse('https://evil.example/release'),
          sha256: 'c' * 64,
        ),
      );
      expect(untrustedResult.status, ApkInstallStatus.untrustedUrl);
      expect(networkCalls, 0);
      installerUntrusted.dispose();

      final installerRedirect = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 302,
            headers: const <String, String>{
              'location': 'https://evil.example/payload.apk',
            },
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );
      final redirectResult = await installerRedirect.downloadAndInstall(
        _buildRelease(sha256: 'c' * 64),
      );
      expect(redirectResult.status, ApkInstallStatus.untrustedUrl);
      installerRedirect.dispose();

      final installerTraversal = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 302,
            headers: const <String, String>{
              'location':
                  'https://github.com/igorgmassi/granapaca/%2e%2e/other/a.apk',
            },
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );
      final traversalResult = await installerTraversal.downloadAndInstall(
        _buildRelease(sha256: 'c' * 64),
      );
      expect(traversalResult.status, ApkInstallStatus.untrustedUrl);
      installerTraversal.dispose();
    });

    test('follows trusted redirect to objects.githubusercontent.com', () async {
      final payload = utf8.encode('official-apk-after-redirect');
      final sha = _sha256Hex(payload);
      final updatesDir = Directory('${tempRoot.path}/apk_updates');
      final visited = <String>[];

      final installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          visited.add(uri.host);
          if (uri.host == 'github.com') {
            return _FakeHttpClientResponse(
              statusCode: 302,
              headers: const <String, String>{
                'location':
                    'https://objects.githubusercontent.com/github-production-release-asset/granapaca.apk',
              },
              stream: const Stream<List<int>>.empty(),
            );
          }
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: payload.length,
            stream: Stream<List<int>>.value(payload),
          );
        }),
        nativeInstaller: (_, expected) async => <Object?, Object?>{
          'status': 'installer_launched',
          'computedSha256': expected,
        },
      );

      final result = await installer.downloadAndInstall(
        _buildRelease(sha256: sha),
      );
      expect(result.status, ApkInstallStatus.installerLaunched);
      expect(visited, <String>['github.com', 'objects.githubusercontent.com']);

      installer.dispose();
    });

    test('enforces maxApkBytes limit and removes partial file', () async {
      final updatesDir = Directory('${tempRoot.path}/apk_updates');
      final installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        maxApkBytes: 8,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            stream: Stream<List<int>>.fromIterable(<List<int>>[
              utf8.encode('12345'),
              utf8.encode('67890'),
            ]),
          );
        }),
      );

      final result = await installer.downloadAndInstall(
        _buildRelease(sha256: 'd' * 64),
      );
      expect(result.status, ApkInstallStatus.error);
      expect(updatesDir.listSync(), isEmpty);

      installer.dispose();
    });

    test('handles native permissionRequired and desktop fallback safely', () async {
      final payload = utf8.encode('verified-apk');
      final sha = _sha256Hex(payload);
      final updatesDir = Directory('${tempRoot.path}/apk_updates');
      var settingsOpened = false;

      final androidInstaller = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: payload.length,
            stream: Stream<List<int>>.value(payload),
          );
        }),
        nativeInstaller: (_, expected) async => <Object?, Object?>{
          'status': 'permission_required',
          'computedSha256': expected,
        },
        permissionSettingsOpener: () async {
          settingsOpened = true;
          return true;
        },
      );

      final permResult = await androidInstaller.downloadAndInstall(
        _buildRelease(sha256: sha),
      );
      expect(permResult.status, ApkInstallStatus.permissionRequired);
      expect(await androidInstaller.openInstallPermissionSettings(), isTrue);
      expect(settingsOpened, isTrue);
      androidInstaller.dispose();

      Uri? openedUri;
      final desktopInstaller = IoApkInstaller(
        isAndroidPlatform: () => false,
        isDesktopPlatform: () => true,
        desktopUrlOpener: (uri) async {
          openedUri = uri;
          return true;
        },
      );

      final validRelease = _buildRelease(sha256: sha);
      final desktopResult = await desktopInstaller.downloadAndInstall(
        validRelease,
      );
      expect(desktopResult.status, ApkInstallStatus.openedExternalLink);
      expect(openedUri, validRelease.apkUrl);

      final pageResult = await desktopInstaller.openOfficialDownload(
        validRelease,
        preferReleasePage: true,
      );
      expect(pageResult.status, ApkInstallStatus.openedExternalLink);
      expect(openedUri, validRelease.releaseUrl);

      final badDesktop = await desktopInstaller.openOfficialDownload(
        _buildRelease(
          apkUrl: Uri.parse('http://github.com/igorgmassi/granapaca/releases/a.apk'),
          releaseUrl: Uri.parse('https://untrusted.example/releases'),
          sha256: sha,
        ),
      );
      expect(badDesktop.status, ApkInstallStatus.untrustedUrl);
      desktopInstaller.dispose();
    });

    test('invokes Android MethodChannel contract end-to-end', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel(apkInstallerChannelName);
      final updatesDir = Directory('${tempRoot.path}/channel_updates');
      final payload = utf8.encode('channel-apk');
      final sha = _sha256Hex(payload);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            switch (call.method) {
              case 'getUpdatesCacheDir':
                return updatesDir.path;
              case 'installApk':
                return <Object?, Object?>{
                  'status': 'installer_launched',
                  'computedSha256': sha,
                };
              case 'openInstallPermissionSettings':
                return true;
              case 'openExternalUrl':
                return true;
              default:
                return null;
            }
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final installer = IoApkInstaller(
        channel: channel,
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: payload.length,
            stream: Stream<List<int>>.value(payload),
          );
        }),
      );

      final result = await installer.downloadAndInstall(
        _buildRelease(sha256: sha),
      );
      expect(result.status, ApkInstallStatus.installerLaunched);
      expect(
        calls.map((c) => c.method).toList(),
        <String>['getUpdatesCacheDir', 'installApk'],
      );
      expect(await installer.openInstallPermissionSettings(), isTrue);
      final external = await installer.openOfficialDownload(
        _buildRelease(sha256: sha),
        preferReleasePage: true,
      );
      expect(external.status, ApkInstallStatus.openedExternalLink);
      installer.dispose();
    });

    test('StubApkInstaller returns unsupportedPlatform for valid URL and rejects untrusted URL', () async {
      const stub = StubApkInstaller();
      expect(stub.canInstallDirectly, isFalse);
      expect(stub.canOpenOfficialLink, isFalse);

      final valid = await stub.openOfficialDownload(_buildRelease(sha256: 'e' * 64));
      expect(valid.status, ApkInstallStatus.unsupportedPlatform);

      final bad = await stub.openOfficialDownload(
        _buildRelease(
          apkUrl: Uri.parse('https://evil.example/a.apk'),
          releaseUrl: Uri.parse('https://evil.example/r'),
          sha256: 'e' * 64,
        ),
      );
      expect(bad.status, ApkInstallStatus.untrustedUrl);
    });

    test('allows presigned redirect with %2F in query string and rejects relative ..', () async {
      final payload = utf8.encode('presigned-apk-content');
      final sha = _sha256Hex(payload);
      final updatesDir = Directory('${tempRoot.path}/apk_updates_query');

      final presignedInstaller = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          if (uri.host == 'github.com') {
            return _FakeHttpClientResponse(
              statusCode: 302,
              headers: const <String, String>{
                'location':
                    'https://objects.githubusercontent.com/github-production-release-asset/granapaca.apk?response-content-type=application%2Fvnd.android.package-archive&sig=abc%2Fdef',
              },
              stream: const Stream<List<int>>.empty(),
            );
          }
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: payload.length,
            stream: Stream<List<int>>.value(payload),
          );
        }),
        nativeInstaller: (_, expected) async => <Object?, Object?>{
          'status': 'installer_launched',
          'computedSha256': expected,
        },
      );

      final okResult = await presignedInstaller.downloadAndInstall(
        _buildRelease(sha256: sha),
      );
      expect(okResult.status, ApkInstallStatus.installerLaunched);
      presignedInstaller.dispose();

      final relativeInstaller = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 302,
            headers: const <String, String>{'location': '../../other/a.apk'},
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );
      final badRelative = await relativeInstaller.downloadAndInstall(
        _buildRelease(sha256: sha),
      );
      expect(badRelative.status, ApkInstallStatus.untrustedUrl);
      relativeInstaller.dispose();
    });

    test('handles maxRedirects, HTTP errors, empty body and declaredLength overflow', () async {
      final updatesDir = Directory('${tempRoot.path}/apk_updates_limits');
      final installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        maxRedirects: 1,
        maxApkBytes: 10,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 302,
            headers: const <String, String>{
              'location':
                  'https://objects.githubusercontent.com/github-production-release-asset/loop.apk',
            },
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );
      final loopResult = await installer.downloadAndInstall(
        _buildRelease(sha256: 'a' * 64),
      );
      expect(loopResult.status, ApkInstallStatus.error);
      installer.dispose();

      final http500Installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 500,
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );
      final http500 = await http500Installer.downloadAndInstall(
        _buildRelease(sha256: 'a' * 64),
      );
      expect(http500.status, ApkInstallStatus.error);
      expect(http500.httpStatusCode, 500);
      http500Installer.dispose();

      final emptyInstaller = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: 0,
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );
      final emptyResult = await emptyInstaller.downloadAndInstall(
        _buildRelease(sha256: _sha256Hex(const <int>[])),
      );
      expect(emptyResult.status, ApkInstallStatus.error);
      expect(updatesDir.listSync(), isEmpty);
      emptyInstaller.dispose();

      final oversizeHeaderInstaller = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        maxApkBytes: 5,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: 100,
            stream: const Stream<List<int>>.empty(),
          );
        }),
      );
      final oversize = await oversizeHeaderInstaller.downloadAndInstall(
        _buildRelease(sha256: 'a' * 64),
      );
      expect(oversize.status, ApkInstallStatus.error);
      oversizeHeaderInstaller.dispose();
    });

    test('closes previous HttpClient on overlapping download and handles dispose mid-flight', () async {
      final updatesDir = Directory('${tempRoot.path}/apk_updates_concurrent');
      final createdClients = <_FakeHttpClient>[];
      final firstController = StreamController<List<int>>();
      final firstRequested = Completer<void>();
      final secondPayload = utf8.encode('second-apk-bytes');
      final secondSha = _sha256Hex(secondPayload);

      final installer = IoApkInstaller(
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        updatesDirResolver: () async => updatesDir.path,
        clientFactory: () {
          final index = createdClients.length;
          final client = _FakeHttpClient((uri, _) async {
            if (index == 0) {
              if (!firstRequested.isCompleted) firstRequested.complete();
              return _FakeHttpClientResponse(
                statusCode: 200,
                contentLength: 1024,
                stream: firstController.stream,
              );
            }
            return _FakeHttpClientResponse(
              statusCode: 200,
              contentLength: secondPayload.length,
              stream: Stream<List<int>>.value(secondPayload),
            );
          });
          createdClients.add(client);
          return client;
        },
        nativeInstaller: (_, expected) async => <Object?, Object?>{
          'status': 'installer_launched',
          'computedSha256': expected,
        },
      );

      final firstFuture = installer.downloadAndInstall(
        _buildRelease(sha256: secondSha),
      );
      await firstRequested.future;
      final secondResult = await installer.downloadAndInstall(
        _buildRelease(sha256: secondSha),
      );
      expect(createdClients.first.closed, isTrue);
      expect(secondResult.status, ApkInstallStatus.installerLaunched);
      if (!firstController.isClosed) {
        unawaited(firstController.close());
      }
      final firstResult = await firstFuture;
      expect(firstResult.status, ApkInstallStatus.cancelled);

      installer.dispose();
      final afterDispose = await installer.downloadAndInstall(
        _buildRelease(sha256: secondSha),
      );
      expect(afterDispose.status, ApkInstallStatus.cancelled);
    });

    test('maps MethodChannel errors and sha256_mismatch cleanly', () async {
      const channel = MethodChannel(apkInstallerChannelName);
      final updatesDir = Directory('${tempRoot.path}/apk_updates_ch_err');
      final payload = utf8.encode('apk-bytes');
      final sha = _sha256Hex(payload);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'getUpdatesCacheDir':
                return updatesDir.path;
              case 'installApk':
                return <Object?, Object?>{
                  'status': 'sha256_mismatch',
                  'computedSha256': '0' * 64,
                };
              case 'openExternalUrl':
                return false;
              default:
                throw PlatformException(code: 'failed', message: 'Erro nativo');
            }
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final installer = IoApkInstaller(
        channel: channel,
        isAndroidPlatform: () => true,
        isDesktopPlatform: () => false,
        clientFactory: () => _FakeHttpClient((uri, _) async {
          return _FakeHttpClientResponse(
            statusCode: 200,
            contentLength: payload.length,
            stream: Stream<List<int>>.value(payload),
          );
        }),
      );

      final mismatch = await installer.downloadAndInstall(
        _buildRelease(sha256: sha),
      );
      expect(mismatch.status, ApkInstallStatus.sha256Mismatch);
      expect(updatesDir.listSync(), isEmpty);

      final openFailed = await installer.openOfficialDownload(
        _buildRelease(sha256: sha),
      );
      expect(openFailed.status, ApkInstallStatus.error);
      installer.dispose();
    });
  });
}
