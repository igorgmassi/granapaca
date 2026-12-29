import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

class LayerViolation {
  const LayerViolation({
    required this.sourcePath,
    required this.sourceLayer,
    required this.targetPath,
    required this.targetLayer,
    required this.directiveUri,
  });

  final String sourcePath;
  final String sourceLayer;
  final String targetPath;
  final String targetLayer;
  final String directiveUri;

  @override
  String toString() =>
      '$sourcePath ($sourceLayer) -> $targetPath ($targetLayer) via "$directiveUri"';
}

const Map<String, Set<String>> forbiddenLayerDependencies = {
  'core': {
    'finance',
    'storage',
    'security',
    'theme',
    'api',
    'state',
    'screens',
    'widgets',
    'demo',
    'services',
  },
  'finance': {
    'api',
    'storage',
    'security',
    'theme',
    'state',
    'screens',
    'widgets',
  },
  'storage': {
    'api',
    'security',
    'theme',
    'state',
    'screens',
    'widgets',
  },
  'security': {
    'api',
    'finance',
    'storage',
    'theme',
    'state',
    'screens',
    'widgets',
  },
  'theme': {
    'api',
    'storage',
    'security',
    'state',
    'screens',
  },
  'api': {
    'theme',
    'state',
    'screens',
    'widgets',
  },
  'state': {
    'screens',
  },
};

String _stripDartComments(String source) {
  final out = StringBuffer();
  var i = 0;
  var inSingle = false;
  var inDouble = false;
  var inTripleSingle = false;
  var inTripleDouble = false;
  var inLineComment = false;
  var inBlockComment = false;

  while (i < source.length) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    final next2 = i + 2 < source.length ? source[i + 2] : '';

    if (inLineComment) {
      if (c == '\n') {
        inLineComment = false;
        out.write('\n');
      }
      i++;
      continue;
    }
    if (inBlockComment) {
      if (c == '*' && next == '/') {
        inBlockComment = false;
        i += 2;
      } else {
        if (c == '\n') out.write('\n');
        i++;
      }
      continue;
    }
    if (inTripleSingle) {
      out.write(c);
      if (c == "'" && next == "'" && next2 == "'") {
        out.write("''");
        inTripleSingle = false;
        i += 3;
        continue;
      }
      i++;
      continue;
    }
    if (inTripleDouble) {
      out.write(c);
      if (c == '"' && next == '"' && next2 == '"') {
        out.write('""');
        inTripleDouble = false;
        i += 3;
        continue;
      }
      i++;
      continue;
    }
    if (inSingle) {
      out.write(c);
      if (c == '\\' && i + 1 < source.length) {
        out.write(next);
        i += 2;
        continue;
      }
      if (c == "'") inSingle = false;
      i++;
      continue;
    }
    if (inDouble) {
      out.write(c);
      if (c == '\\' && i + 1 < source.length) {
        out.write(next);
        i += 2;
        continue;
      }
      if (c == '"') inDouble = false;
      i++;
      continue;
    }

    if (c == '/' && next == '/') {
      inLineComment = true;
      i += 2;
      continue;
    }
    if (c == '/' && next == '*') {
      inBlockComment = true;
      i += 2;
      continue;
    }
    if (c == "'" && next == "'" && next2 == "'") {
      inTripleSingle = true;
      out.write("'''");
      i += 3;
      continue;
    }
    if (c == '"' && next == '"' && next2 == '"') {
      inTripleDouble = true;
      out.write('"""');
      i += 3;
      continue;
    }
    if (c == "'") {
      inSingle = true;
      out.write(c);
      i++;
      continue;
    }
    if (c == '"') {
      inDouble = true;
      out.write(c);
      i++;
      continue;
    }

    out.write(c);
    i++;
  }
  return out.toString();
}

List<String> extractDirectiveUris(String source) {
  final cleaned = _stripDartComments(source);
  final directivePattern = RegExp(
    r'^\s*(?:import|export)\s+[^;]*;',
    multiLine: true,
  );
  final quotedUriPattern = RegExp(r'''['"]([^'"]+)['"]''');
  final uris = <String>[];
  for (final match in directivePattern.allMatches(cleaned)) {
    final statement = match.group(0)!;
    for (final uriMatch in quotedUriPattern.allMatches(statement)) {
      uris.add(uriMatch.group(1)!);
    }
  }
  return uris;
}

String? _layerForLibRelativePath(String libRelativePath) {
  final normalized = libRelativePath.replaceAll('\\', '/');
  final slashIndex = normalized.indexOf('/');
  if (slashIndex <= 0) return null;
  return normalized.substring(0, slashIndex);
}

String? _resolveLibRelativeTarget(String sourceLibRelativePath, String uri) {
  if (uri.startsWith('package:granapaca/')) {
    return uri.substring('package:granapaca/'.length);
  }
  if (uri.contains(':')) {
    return null;
  }
  final sourceDir = Uri.file('/lib/$sourceLibRelativePath').resolve('.');
  final resolved = sourceDir.resolve(uri).path;
  if (!resolved.startsWith('/lib/')) return null;
  return resolved.substring('/lib/'.length);
}

List<LayerViolation> evaluateLayerViolations(Map<String, String> filesByLibPath) {
  final violations = <LayerViolation>[];
  final sortedPaths = filesByLibPath.keys.toList()..sort();

  for (final sourcePath in sortedPaths) {
    final sourceLayer = _layerForLibRelativePath(sourcePath);
    if (sourceLayer == null) continue;
    final forbidden = forbiddenLayerDependencies[sourceLayer];
    if (forbidden == null || forbidden.isEmpty) continue;

    final uris = extractDirectiveUris(filesByLibPath[sourcePath]!);
    for (final uri in uris) {
      final targetPath = _resolveLibRelativeTarget(sourcePath, uri);
      if (targetPath == null) continue;
      final targetLayer = _layerForLibRelativePath(targetPath);
      if (targetLayer == null) continue;
      if (forbidden.contains(targetLayer)) {
        violations.add(
          LayerViolation(
            sourcePath: sourcePath,
            sourceLayer: sourceLayer,
            targetPath: targetPath,
            targetLayer: targetLayer,
            directiveUri: uri,
          ),
        );
      }
    }
  }

  return violations;
}

Map<String, String> _readLibDartFiles() {
  final libDir = Directory('lib');
  expect(libDir.existsSync(), isTrue, reason: 'Run flutter test from app/.');

  final files = <String, String>{};
  for (final entity in libDir.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final normalized = entity.path.replaceAll('\\', '/');
    final marker = normalized.indexOf('lib/');
    if (marker == -1) continue;
    final rel = normalized.substring(marker + 4);
    files[rel] = entity.readAsStringSync();
  }
  return files;
}

void main() {
  group('Flutter layer architecture gate (Issue #229)', () {
    test('enforces acyclic layer dependencies with zero inverted imports', () {
      final files = _readLibDartFiles();
      final violations = evaluateLayerViolations(files);
      expect(
        violations,
        isEmpty,
        reason: violations.isEmpty
            ? null
            : 'Inverted layer imports found:\n${violations.join('\n')}',
      );
    });

    test('detects relative, package, export, and conditional inverted directives while ignoring comments', () {
      final violations = evaluateLayerViolations({
        'finance/sample.dart': '''
// import '../api/api_models.dart';
/* export '../storage/pure_crypto.dart'; */
import '../api/api_models.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
''',
        'storage/sample.dart': '''
export '../api/api_models.dart'
    if (dart.library.io) '../state/app_state.dart';
''',
        'security/sample.dart': '''
import '../state/preferences_store_base.dart';
import '../storage/pure_crypto.dart';
''',
        'theme/sample.dart': '''
import '../state/preferences_store.dart'
    show normalizeTextScaleFactor;
''',
        'core/sample.dart': '''
import '../finance/model.dart';
''',
      });

      expect(violations.length, 8);
      expect(
        violations.map((v) => '${v.sourceLayer}->${v.targetLayer}').toList(),
        equals([
          'core->finance',
          'finance->api',
          'finance->storage',
          'security->state',
          'security->storage',
          'storage->api',
          'storage->state',
          'theme->state',
        ]),
      );
    });
  });
}
