import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/utils.dart';
import '../models/pair_code.dart';

/// Error yang pesannya aman ditampilkan langsung ke pengguna.
class PairingException implements Exception {
  const PairingException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Semua operasi Firestore untuk pairing dan status pasangan.
///
/// Bentuk data:
/// - `users/{uid}`: name, email, coupleId, sharing, consentAt, pairCode, ...
/// - `pairCodes/{code}`: uid, name, createdAt (kode undangan sekali pakai)
/// - `couples/{cid}`: members[2], names{uid:name}, status, createdBy, pairCode, ...
/// - `couples/{cid}/locations/{uid}`: lihat [LocationWriter]
/// - `couples/{cid}/history/{uid}/points/{pid}`: riwayat perjalanan
class CoupleService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Membuat kode undangan baru dan mencatat persetujuan pengguna.
  ///
  /// [previousCode] (bila ada) dihapus lebih dulu agar tidak ada kode lama yang menggantung.
  Future<String> createPairCode({
    required String uid,
    required String name,
    String? previousCode,
  }) async {
    if (previousCode != null && previousCode.isNotEmpty) {
      try {
        await _db.collection('pairCodes').doc(previousCode).delete();
      } catch (_) {
        // Kode lama mungkin sudah dipakai/dihapus; abaikan.
      }
    }
    final String code = generatePairCode();
    final WriteBatch batch = _db.batch();
    batch.set(_db.collection('pairCodes').doc(code), <String, dynamic>{
      'uid': uid,
      'name': name,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(_db.collection('users').doc(uid), <String, dynamic>{
      'consentAt': FieldValue.serverTimestamp(),
      'pairCode': code,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return code;
  }

  /// Membatalkan kode undangan milik sendiri.
  Future<void> cancelPairCode({
    required String uid,
    required String code,
  }) async {
    final WriteBatch batch = _db.batch();
    batch.delete(_db.collection('pairCodes').doc(code));
    batch.update(_db.collection('users').doc(uid), <String, dynamic>{
      'pairCode': null,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  /// Mencari pemilik kode. Mengembalikan `null` bila kode tidak ada.
  Future<PairCodeInfo?> lookupPairCode(String rawCode) async {
    final String code = normalizePairCode(rawCode);
    if (code.length != pairCodeLength) return null;
    final DocumentSnapshot<Map<String, dynamic>> snap = await _db
        .collection('pairCodes')
        .doc(code)
        .get();
    final Map<String, dynamic>? data = snap.data();
    if (data == null) return null;
    final String? uid = data['uid'] as String?;
    if (uid == null) return null;
    return PairCodeInfo(
      code: code,
      uid: uid,
      name: (data['name'] as String?) ?? 'Pasangan',
    );
  }

  /// Menggabungkan dua akun menjadi satu pasangan memakai kode undangan.
  ///
  /// Dijalankan sebagai satu transaksi: buat `couples/{cid}`, kaitkan kedua
  /// `users/{uid}.coupleId`, lalu hapus kode. Aturan Firestore memvalidasi
  /// bahwa kode benar-benar ada dan milik pihak lain.
  Future<void> joinWithCode({
    required String myUid,
    required String myName,
    required String rawCode,
  }) async {
    final String code = normalizePairCode(rawCode);
    if (code.length != pairCodeLength) {
      throw const PairingException('Kode harus 6 karakter.');
    }
    await _db.runTransaction<void>((Transaction tx) async {
      final DocumentReference<Map<String, dynamic>> codeRef = _db
          .collection('pairCodes')
          .doc(code);
      final DocumentSnapshot<Map<String, dynamic>> codeSnap = await tx.get(
        codeRef,
      );
      final Map<String, dynamic>? codeData = codeSnap.data();
      if (codeData == null) {
        throw const PairingException(
          'Kode tidak ditemukan atau sudah dipakai. Minta pasanganmu membuat kode baru.',
        );
      }
      final String? partnerUid = codeData['uid'] as String?;
      if (partnerUid == null) {
        throw const PairingException('Kode tidak valid.');
      }
      if (partnerUid == myUid) {
        throw const PairingException(
          'Itu kode kamu sendiri. Masukkan kode yang dibuat oleh pasanganmu.',
        );
      }
      final String partnerName = (codeData['name'] as String?) ?? 'Pasangan';

      final DocumentReference<Map<String, dynamic>> coupleRef = _db
          .collection('couples')
          .doc();
      final DocumentReference<Map<String, dynamic>> myRef = _db
          .collection('users')
          .doc(myUid);
      final DocumentReference<Map<String, dynamic>> partnerRef = _db
          .collection('users')
          .doc(partnerUid);

      tx.set(coupleRef, <String, dynamic>{
        'members': <String>[myUid, partnerUid],
        'names': <String, String>{myUid: myName, partnerUid: partnerName},
        'status': 'active',
        'createdBy': myUid,
        'pairCode': code,
        'createdAt': FieldValue.serverTimestamp(),
        'endedBy': null,
        'endedAt': null,
      });
      tx.update(myRef, <String, dynamic>{
        'coupleId': coupleRef.id,
        'pairCode': null,
        'consentAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      // Mengaitkan akun pasangan. Diizinkan aturan hanya dalam transaksi
      // pairing yang sah (lihat firestore.rules -> users update).
      tx.update(partnerRef, <String, dynamic>{
        'coupleId': coupleRef.id,
        'pairCode': null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.delete(codeRef);
    });
  }

  /// Mengakhiri pasangan. Pasangan lain akan melihat status `ended`
  /// lalu membersihkan sisi mereka sendiri.
  Future<void> leaveCouple({
    required String uid,
    required String coupleId,
  }) async {
    await _db.runTransaction<void>((Transaction tx) async {
      tx.update(_db.collection('couples').doc(coupleId), <String, dynamic>{
        'status': 'ended',
        'endedBy': uid,
        'endedAt': FieldValue.serverTimestamp(),
      });
      tx.update(_db.collection('users').doc(uid), <String, dynamic>{
        'coupleId': null,
        'sharing': false,
        'pairCode': null,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Membersihkan `coupleId` di sisi sendiri setelah pasangan mengakhiri.
  Future<void> clearMyCouple(String uid) async {
    await _db.collection('users').doc(uid).update(<String, dynamic>{
      'coupleId': null,
      'sharing': false,
      'pairCode': null,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
