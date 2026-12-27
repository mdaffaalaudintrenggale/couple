import 'package:cloud_firestore/cloud_firestore.dart';

/// Dokumen pasangan di `couples/{coupleId}`.
class Couple {
  const Couple({
    required this.id,
    required this.members,
    required this.names,
    required this.status,
    this.endedBy,
    this.createdAt,
    this.endedAt,
  });

  final String id;
  final List<String> members;

  /// uid -> nama tampilan, disalin saat pairing agar bisa dibaca tanpa membuka users/{uid}.
  final Map<String, String> names;

  /// `active` atau `ended`.
  final String status;
  final String? endedBy;
  final DateTime? createdAt;
  final DateTime? endedAt;

  bool get isActive => status == 'active';

  /// UID pasangan dari [uid]. Mengembalikan string kosong bila tidak ditemukan.
  String partnerOf(String uid) {
    for (final String member in members) {
      if (member != uid) return member;
    }
    return '';
  }

  String nameOf(String uid) => names[uid] ?? 'Pasangan';

  factory Couple.fromMap(String id, Map<String, dynamic> data) {
    final List<dynamic> rawMembers =
        (data['members'] as List<dynamic>?) ?? const [];
    final Map<String, dynamic> rawNames =
        (data['names'] as Map<String, dynamic>?) ?? const {};
    return Couple(
      id: id,
      members: rawMembers.map((dynamic e) => e.toString()).toList(),
      names: rawNames.map(
        (String k, dynamic v) => MapEntry<String, String>(k, v.toString()),
      ),
      status: (data['status'] as String?) ?? 'ended',
      endedBy: data['endedBy'] as String?,
      createdAt: _toDate(data['createdAt']),
      endedAt: _toDate(data['endedAt']),
    );
  }

  static DateTime? _toDate(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }
}
