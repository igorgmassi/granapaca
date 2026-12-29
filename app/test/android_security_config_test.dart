import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Android backup and network security config (#236)', () {
    test('manifest wires backup, extraction and network security configs', () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();

      expect(manifest, contains('android:allowBackup="false"'));
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );
      expect(
        manifest,
        contains('android:fullBackupContent="@xml/backup_rules"'),
      );
      expect(
        manifest,
        contains('android:networkSecurityConfig="@xml/network_security_config"'),
      );
      expect(manifest, contains('android:usesCleartextTraffic="false"'));
      expect(
        RegExp(r'android:exported="true"').allMatches(manifest).length,
        1,
      );
    });

    test('data extraction rules exclude all sensitive domains', () {
      final xml = File(
        'android/app/src/main/res/xml/data_extraction_rules.xml',
      ).readAsStringSync();

      expect(xml, isNot(contains('<include')));
      for (final section in ['cloud-backup', 'device-transfer']) {
        final match = RegExp(
          '<$section>([\\s\\S]*?)</$section>',
        ).firstMatch(xml);
        expect(match, isNotNull, reason: 'Missing <$section> block');
        final body = match!.group(1)!;
        for (final domain in [
          'root',
          'file',
          'database',
          'sharedpref',
          'external',
        ]) {
          expect(
            body,
            contains('<exclude domain="$domain" path="." />'),
            reason: 'Missing exclude for domain="$domain" in <$section>',
          );
        }
      }
    });

    test('legacy backup rules exclude all sensitive domains', () {
      final xml = File(
        'android/app/src/main/res/xml/backup_rules.xml',
      ).readAsStringSync();

      expect(xml, isNot(contains('<include')));
      for (final domain in [
        'root',
        'file',
        'database',
        'sharedpref',
        'external',
      ]) {
        expect(xml, contains('<exclude domain="$domain" path="." />'));
      }
    });

    test('network security config blocks cleartext and trusts only system CAs', () {
      final xml = File(
        'android/app/src/main/res/xml/network_security_config.xml',
      ).readAsStringSync();

      expect(xml, contains('cleartextTrafficPermitted="false"'));
      expect(xml, isNot(contains('cleartextTrafficPermitted="true"')));
      expect(xml, contains('<certificates src="system" />'));
      expect(xml, isNot(contains('src="user"')));
    });

    test('MainActivity keeps FLAG_SECURE enabled', () {
      final mainActivity = File(
        'android/app/src/main/kotlin/io/github/igorgmassi/granapaca/MainActivity.kt',
      ).readAsStringSync();

      expect(
        mainActivity,
        contains('window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)'),
      );
    });
  });
}
