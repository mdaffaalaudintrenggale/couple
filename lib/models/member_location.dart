import 'package:cloud_firestore/cloud_firestore.dart';

/// Data lokasi terbaru satu anggota pasangan.
///
/// Disimpan di `couples/{coupleId}/locations/{uid}`.
class MemberLocation {
  const MemberLocation({
    required this.uid,
    required this.name,
    required this.sharing,
    this.lat,
    this.lng,
    this.accuracy,
    this.updatedAt,
    this.sharingChangedAt,
  });

  final String uid;
  final String name;

  /// Apakah pemilik HP sedang mengaktifkan berbagi (bukan sekadar lokasi terakhir).
  final bool sharing;

  final double? lat;
  final double? lng;
  final double? accuracy;

  /// Waktu pembaruan lokasi terakhir.
  final DateTime? updatedAt;

  /// Waktu terakhir sakelar berbagi diubah (aktif <-> jeda).
  final DateTime? sharingChangedAt;

  bool get hasPosition => lat != null && lng != null;

  factory MemberLocation.fromMap(String uid, Map<String, dynamic> data) {
    return MemberLocation(
      uid: uid,
      name: (data['name'] as String?) ?? 'Pasangan',
      sharing: data['sharing'] == true,
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      accuracy: (data['accuracy'] as num?)?.toDouble(),
      updatedAt: _toDate(data['updatedAt']),
      sharingChangedAt: _toDate(data['sharingChangedAt']),
    );
  }

  static DateTime? _toDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}
