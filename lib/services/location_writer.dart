import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

/// Menulis posisi ke Firestore.
///
/// Hanya memakai operasi one-off (`set`) — tanpa snapshot listener atau
/// transaksi — sehingga aman dipanggil dari isolate task foreground Android.
class LocationWriter {
  LocationWriter._();

  static DateTime? _lastHistoryAt;
  static double? _lastHistoryLat;
  static double? _lastHistoryLng;

  /// Interval minimum antar titik riwayat saat pengguna bergerak.
  static const Duration historyMinInterval = Duration(seconds: 30);

  /// Perpindahan minimum (meter) agar titik baru dicatat.
  static const double historyMinDistanceMeters = 25;

  /// Saat diam, tetap catat satu titik setiap 5 menit.
  static const Duration historyMaxIdle = Duration(minutes: 5);

  static DocumentReference<Map<String, dynamic>> _locationDoc(
    String coupleId,
    String uid,
  ) => FirebaseFirestore.instance
      .collection('couples')
      .doc(coupleId)
      .collection('locations')
      .doc(uid);

  static CollectionReference<Map<String, dynamic>> _historyCol(
    String coupleId,
    String uid,
  ) => FirebaseFirestore.instance
      .collection('couples')
      .doc(coupleId)
      .collection('history')
      .doc(uid)
      .collection('points');

  /// Menandai status berbagi (aktif/jeda) tanpa mengubah posisi terakhir.
  static Future<void> setSharing({
    required String uid,
    required String coupleId,
    required String name,
    required bool sharing,
  }) async {
    await _locationDoc(coupleId, uid).set(<String, dynamic>{
      'uid': uid,
      'name': name,
      'sharing': sharing,
      'sharingChangedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Memperbarui posisi terbaru saja (dipakai untuk heartbeat saat diam).
  static Future<void> writeLatest({
    required String uid,
    required String coupleId,
    required String name,
    required double lat,
    required double lng,
    double? accuracy,
  }) async {
    await _locationDoc(coupleId, uid).set(<String, dynamic>{
      'uid': uid,
      'name': name,
      'sharing': true,
      'lat': lat,
      'lng': lng,
      'accuracy': accuracy,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Menulis posisi terbaru dan (bila perlu) menambah titik riwayat.
  static Future<void> writeFix({
    required String uid,
    required String coupleId,
    required String name,
    required double lat,
    required double lng,
    double? accuracy,
  }) async {
    await writeLatest(
      uid: uid,
      coupleId: coupleId,
      name: name,
      lat: lat,
      lng: lng,
      accuracy: accuracy,
    );

    final DateTime now = DateTime.now();
    bool record =
        _lastHistoryAt == null ||
        _lastHistoryLat == null ||
        _lastHistoryLng == null;
    double moved = double.infinity;
    if (!record) {
      moved = Geolocator.distanceBetween(
        _lastHistoryLat!,
        _lastHistoryLng!,
        lat,
        lng,
      );
      final Duration elapsed = now.difference(_lastHistoryAt!);
      record =
          elapsed >= historyMinInterval &&
          (moved >= historyMinDistanceMeters || elapsed >= historyMaxIdle);
    }
    if (!record) return;

    _lastHistoryAt = now;
    _lastHistoryLat = lat;
    _lastHistoryLng = lng;
    await _historyCol(coupleId, uid).add(<String, dynamic>{
      'uid': uid,
      'lat': lat,
      'lng': lng,
      'accuracy': accuracy,
      'ts': FieldValue.serverTimestamp(),
    });
  }
}
