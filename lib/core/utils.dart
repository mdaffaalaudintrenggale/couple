import 'dart:math';

import 'package:intl/intl.dart';

/// Alfabet kode pairing: tanpa 0/O, 1/I/L supaya mudah dibaca & diketik.
const String _pairCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
const int pairCodeLength = 6;

/// Membuat kode undangan acak 6 karakter (contoh: `K7M2QX`).
String generatePairCode({Random? random}) {
  final Random rng = random ?? Random.secure();
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < pairCodeLength; i++) {
    buffer.write(_pairCodeAlphabet[rng.nextInt(_pairCodeAlphabet.length)]);
  }
  return buffer.toString();
}

/// Menyeragamkan input kode dari pengguna (huruf besar, tanpa spasi/tanda baca).
String normalizePairCode(String input) =>
    input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Waktu relatif dalam bahasa Indonesia, mis. "baru saja", "12 dtk lalu".
String formatRelative(DateTime? time, {DateTime? now}) {
  if (time == null) return 'belum ada data';
  final Duration diff = (now ?? DateTime.now()).difference(time.toLocal());
  if (diff.inSeconds < 10) return 'baru saja';
  if (diff.inSeconds < 60) return '${diff.inSeconds} dtk lalu';
  if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
  if (diff.inHours < 24) return '${diff.inHours} jam lalu';
  return '${diff.inDays} hari lalu';
}

String formatDateTime(DateTime time) =>
    DateFormat('d MMM yyyy, HH:mm', 'id_ID').format(time.toLocal());

String formatDate(DateTime time) =>
    DateFormat('d MMM yyyy', 'id_ID').format(time.toLocal());

String formatDistance(double meters) {
  if (meters < 1000) return '${meters.round()} m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}
