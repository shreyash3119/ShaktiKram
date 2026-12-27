import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'parity.dart';

void main() {
  test('loads the reference fixture and its sibling manifest', () {
    final root = Platform.environment['SKX_PARITY_ROOT'];
    final repoRoot =
        Directory('shared/ml_parity').existsSync()
            ? 'shared/ml_parity'
            : '../shared/ml_parity';
    final file = File('${root ?? repoRoot}/m1/relative_strength.json');
    final fixture = loadFixture(file);
    expect(fixture.function, 'compute_relative_strength');
    final row = fixture.cases.singleWhere((r) => r['name'] == 'rel_missing_bm');
    expect(row['expect'], containsPair('f04_rel_strength', null));
    expect(
      verifyManifestEntry(
        fixture.manifest,
        'relative_strength.json',
        file.readAsBytesSync(),
      ),
      isTrue,
    );

    final manifest = jsonEncode(fixture.manifest);
    for (final bad in [
      {'input': {}, 'expect': {}},
      {'name': 'invalid', 'input': [], 'expect': {}},
      {'name': 'invalid', 'input': {}},
    ]) {
      expect(
        () => parseFixture(
          'relative_strength.json',
          jsonEncode({
            'function': fixture.function,
            'cases': [bad],
          }),
          manifest,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'path',
            contains('cases[0]'),
          ),
        ),
      );
    }
  });

  test('arithmetic boundaries and stricter fixture limits', () {
    expect(compareParity(0, 1e-6), isEmpty);
    expect(compareParity(0, 1.001e-6), isNotEmpty);
    expect(compareParity(1000000, 1000001), isEmpty);
    expect(compareParity(1000000, 1000001.01), isNotEmpty);
    expect(
      compareParity({'target_weekly': 0}, {'target_weekly': 2e-9}),
      isNotEmpty,
    );
    expect(
      compareParity({'slope_pct_per_month': 0}, {'slope_pct_per_month': 1e-4}),
      isEmpty,
    );
    expect(
      compareParity(
        0,
        1e-8,
        tolerance: Tolerance.parse({'kind': 'abs', 'abs_tol': 1e-9}),
      ),
      isNotEmpty,
    );
  });

  test('nested types, ordered codes and missing keys', () {
    final errors = compareParity(
      {
        'rows': [
          {
            'count': 1,
            'active': true,
            'reason_codes': ['x', 'y'],
            'value': null,
          },
        ],
      },
      {
        'rows': [
          {
            'count': 1.0,
            'active': 1,
            'reason_codes': ['y', 'x'],
          },
        ],
      },
    );
    expect(errors, hasLength(5));
    expect(errors.last, r'$.rows[0].value: missing');
    expect(errors.first, startsWith(r'$.rows[0].count'));
    for (final n in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(() => compareParity(null, [n]), throwsFormatException);
      expect(() => compareParity([n], null), throwsFormatException);
    }
  });

  test('verifies raw bytes in manifest and sidecar formats', () {
    final bytes = Uint8List.fromList([0, 255, 13, 10]);
    final digest = sha256Bytes(bytes);
    final manifest = {
      'files': {'sample': digest},
    };
    expect(verifyManifestEntry(manifest, 'sample', bytes), isTrue);
    expect(verifySidecar('$digest  sample\n', 'sample', bytes), isTrue);
    bytes[1] = 0;
    expect(verifyManifestEntry(manifest, 'sample', bytes), isFalse);
    expect(verifySidecar('$digest  sample\n', 'sample', bytes), isFalse);
  });
}

