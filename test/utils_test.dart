import 'dart:math';

import 'package:couple_locator/core/utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  group('generatePairCode', () {
    const String allowed = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

    test('menghasilkan 6 karakter dari alfabet yang diizinkan', () {
      final Random random = Random(42);
      for (int i = 0; i < 200; i++) {
        final String code = generatePairCode(random: random);
        expect(code.length, pairCodeLength);
        for (final int rune in code.runes) {
          final String char = String.fromCharCode(rune);
          expect(
            allowed.contains(char),
            isTrue,
            reason: 'Kode tidak valid: $code',
          );
        }
      }
    });

    test('tidak memuat karakter yang mudah tertukar (0, O, 1, I, L)', () {
      final Random random = Random(7);
      for (int i = 0; i < 200; i++) {
        final String code = generatePairCode(random: random);
        expect(
          code.contains(RegExp(r'[01OIL]')),
          isFalse,
          reason: 'Kode tidak valid: $code',
        );
      }
    });

    test('kode bervariasi antar pemanggilan', () {
      final Random random = Random(1);
      final Set<String> codes = <String>{};
      for (int i = 0; i < 30; i++) {
        codes.add(generatePairCode(random: random));
      }
      expect(codes.length, greaterThan(25));
    });
  });

  group('normalizePairCode', () {
    test('mengubah ke huruf besar dan membuang karakter non-alfanumerik', () {
      expect(normalizePairCode(' ab-c2 34 '), 'ABC234');
      expect(normalizePairCode('k7m2qx'), 'K7M2QX');
      expect(normalizePairCode('A.B/C!D'), 'ABCD');
      expect(normalizePairCode(''), '');
    });

    test('kode yang dinormalisasi tetap 6 karakter', () {
      final String code = generatePairCode(random: Random(3));
      expect(normalizePairCode(' $code '), code);
    });
  });

  group('formatRelative', () {
    final DateTime now = DateTime(2026, 1, 10, 12, 0, 0);

    test('null berarti belum ada data', () {
      expect(formatRelative(null), 'belum ada data');
    });

    test('kurang dari 10 detik -> baru saja', () {
      expect(formatRelative(now, now: now), 'baru saja');
      expect(
        formatRelative(now.subtract(const Duration(seconds: 9)), now: now),
        'baru saja',
      );
    });

    test('detik, menit, jam, hari', () {
      expect(
        formatRelative(now.subtract(const Duration(seconds: 30)), now: now),
        '30 dtk lalu',
      );
      expect(
        formatRelative(now.subtract(const Duration(seconds: 59)), now: now),
        '59 dtk lalu',
      );
      expect(
        formatRelative(now.subtract(const Duration(minutes: 1)), now: now),
        '1 mnt lalu',
      );
      expect(
        formatRelative(now.subtract(const Duration(minutes: 59)), now: now),
        '59 mnt lalu',
      );
      expect(
        formatRelative(now.subtract(const Duration(hours: 2)), now: now),
        '2 jam lalu',
      );
      expect(
        formatRelative(now.subtract(const Duration(hours: 23)), now: now),
        '23 jam lalu',
      );
      expect(
        formatRelative(now.subtract(const Duration(days: 2)), now: now),
        '2 hari lalu',
      );
    });

    test('waktu di masa depan dianggap baru saja', () {
      expect(
        formatRelative(now.add(const Duration(seconds: 5)), now: now),
        'baru saja',
      );
    });
  });

  group('format tanggal Indonesia', () {
    test('formatDateTime memakai nama bulan Indonesia', () {
      expect(formatDateTime(DateTime(2026, 8, 17, 9, 5)), '17 Agu 2026, 09:05');
    });

    test('formatDate tanpa jam', () {
      expect(formatDate(DateTime(2026, 12, 25, 23, 59)), '25 Des 2026');
    });
  });

  group('formatDistance', () {
    test('di bawah 1 km memakai meter', () {
      expect(formatDistance(0), '0 m');
      expect(formatDistance(950.4), '950 m');
      expect(formatDistance(999.6), '1000 m');
    });

    test('1 km ke atas memakai kilometer satu desimal', () {
      expect(formatDistance(1000), '1.0 km');
      expect(formatDistance(12345), '12.3 km');
    });
  });
}
