import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/config/app_build_info.dart';

void main() {
  group('Issue #268 release workflow dart-define propagation', () {
    test('passes APP_VERSION, APP_BUILD_NUMBER and APP_COMMIT_SHA via env without script expression injection', () {
      final workflow = File('../.github/workflows/release.yml').readAsStringSync();

      final stepMatch = RegExp(
        r'- name: Build signed release APK and manifests([\s\S]*?)(?=\n      - name: )',
      ).firstMatch(workflow);
      expect(stepMatch, isNotNull, reason: 'Build signed release APK step not found');
      final stepBody = stepMatch!.group(1)!;

      expect(stepBody, contains('VERSION: \${{ steps.meta.outputs.version }}'));
      expect(stepBody, contains('BUILD_NUMBER: \${{ steps.meta.outputs.build_number }}'));
      expect(stepBody, contains('GITHUB_SHA: \${{ github.sha }}'));

      final runIndex = stepBody.indexOf('\n        run: |');
      expect(runIndex, greaterThan(0));
      final runBody = stepBody.substring(runIndex);
      expect(runBody, isNot(contains(r'${{')));

      expect(runBody, contains('--dart-define=APP_VERSION="\${VERSION}"'));
      expect(runBody, contains('--dart-define=APP_BUILD_NUMBER="\${BUILD_NUMBER}"'));
      expect(runBody, contains('--dart-define=APP_COMMIT_SHA="\${COMMIT_SHA}"'));

      expect(runBody, contains('version = os.environ["VERSION"]'));
      expect(runBody, contains('build_number = int(os.environ["BUILD_NUMBER"])'));
      expect(runBody, contains('commit_sha = os.environ["COMMIT_SHA"]'));
      expect(runBody, contains('"version": version'));
      expect(runBody, contains('"buildNumber": build_number'));
      expect(runBody, contains('"commitSha": commit_sha'));
    });

    test('AppBuildInfo accepts stable, tag and homolog RC values emitted by release.yml', () {
      const sha = 'cc3846e1603f2b363e6a1b663debfb793324cacc';
      final stable = AppBuildInfo.fromRaw(
        rawVersion: '1.0.0',
        rawBuildNumber: '42',
        rawCommitSha: sha,
      );
      expect(stable.version, '1.0.0');
      expect(stable.buildNumber, 42);
      expect(stable.commitSha, sha);
      expect(stable.hasKnownCommitSha, isTrue);

      final homolog = AppBuildInfo.fromRaw(
        rawVersion: '1.0.0-rc.42',
        rawBuildNumber: '42',
        rawCommitSha: sha.toUpperCase(),
      );
      expect(homolog.version, '1.0.0-rc.42');
      expect(homolog.buildNumber, 42);
      expect(homolog.commitSha, sha);
      expect(homolog.hasKnownCommitSha, isTrue);
    });
  });
}
