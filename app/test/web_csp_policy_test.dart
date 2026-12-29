import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, String> _parseCspDirectives(String policy) {
  final directives = <String, String>{};
  for (final rawPart in policy.split(';')) {
    final part = rawPart.trim();
    if (part.isEmpty) continue;
    final firstSpace = part.indexOf(RegExp(r'\s'));
    if (firstSpace < 0) {
      directives[part.toLowerCase()] = '';
    } else {
      final name = part.substring(0, firstSpace).toLowerCase();
      final value = part.substring(firstSpace + 1).trim();
      directives[name] = value;
    }
  }
  return directives;
}

void main() {
  test('app/web/index.html enforces hardened CSP and no-referrer policy', () {
    final html = File('web/index.html').readAsStringSync();

    final cspMatch = RegExp(
      r'''<meta\s+http-equiv="Content-Security-Policy"\s+content="([^"]+)"''',
      caseSensitive: false,
    ).firstMatch(html);
    expect(cspMatch, isNotNull);

    final directives = _parseCspDirectives(cspMatch!.group(1)!);
    final scriptSrc = directives['script-src'] ?? '';
    expect(scriptSrc, contains("'self'"));
    expect(scriptSrc, contains("'wasm-unsafe-eval'"));
    expect(scriptSrc, isNot(contains("'unsafe-inline'")));
    expect(scriptSrc, isNot(contains("'unsafe-eval'")));

    expect(directives['form-action'], equals("'self'"));
    expect(directives['object-src'], equals("'none'"));
    expect(directives['base-uri'], equals("'self'"));
    expect(directives['connect-src'], contains('https:'));
    expect(directives['connect-src'], contains("'self'"));

    final referrerMatch = RegExp(
      r'''<meta\s+name="referrer"\s+content="no-referrer"\s*/?>''',
      caseSensitive: false,
    ).firstMatch(html);
    expect(referrerMatch, isNotNull);

    final inlineScriptMatch = RegExp(
      r'<script(?![^>]*\bsrc=)[^>]*>',
      caseSensitive: false,
    ).firstMatch(html);
    expect(inlineScriptMatch, isNull);
  });
}
