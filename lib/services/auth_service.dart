import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Identitas perangkat tanpa layar daftar atau masuk.
///
/// Saat aplikasi pertama kali dibuka, layanan membuat akun Firebase otomatis
/// untuk perangkat ini (email dan password acak yang disimpan lokal, tidak
/// pernah ditampilkan ke pengguna). Setelah itu sesi dipulihkan diam-diam,
/// sehingga pengguna langsung masuk ke menu sambungkan pasangan atau peta.
class AuthService {
  static const String _emailKey = 'cl_device_email';
  static const String _passwordKey = 'cl_device_password';

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Mengembalikan pengguna untuk perangkat ini, membuat akun otomatis bila
  /// belum ada. Melempar galat bila perangkat sedang offline atau layanan
  /// Email/Password belum aktif di proyek Firebase.
  Future<User> ensureSession() async {
    User? user = _auth.currentUser;
    if (user == null) {
      try {
        user = await _auth.authStateChanges().first.timeout(
          const Duration(seconds: 4),
        );
      } catch (_) {
        user = _auth.currentUser;
      }
    }
    if (user != null) {
      await ensureUserDocument(user);
      return user;
    }

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? email = prefs.getString(_emailKey);
    final String? password = prefs.getString(_passwordKey);
    if (email != null && password != null) {
      try {
        final UserCredential credential = await _auth
            .signInWithEmailAndPassword(email: email, password: password);
        user = credential.user;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'user-not-found' &&
            e.code != 'wrong-password' &&
            e.code != 'invalid-credential') {
          rethrow;
        }
      }
    }

    if (user == null) {
      return _createDeviceAccount(prefs);
    }
    await ensureUserDocument(user);
    return user;
  }

  Future<User> _createDeviceAccount(SharedPreferences prefs) async {
    final Random random = Random.secure();
    final String localPart = _randomString(random, 14);
    final String email = 'hp-$localPart@couplelocator.app';
    final String password = _randomString(random, 36);

    UserCredential credential;
    try {
      credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        credential = await _auth.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
      } else {
        rethrow;
      }
    }

    final User user = credential.user!;
    final String name = _defaultName(user.uid);
    await user.updateDisplayName(name);
    await prefs.setString(_emailKey, email);
    await prefs.setString(_passwordKey, password);
    await _writeUserDocument(user, name);
    return user;
  }

  /// Membuat dokumen profil bila belum ada (mis. pembuatan sebelumnya terputus).
  Future<void> ensureUserDocument(User user) async {
    final DocumentReference<Map<String, dynamic>> ref = _db
        .collection('users')
        .doc(user.uid);
    final DocumentSnapshot<Map<String, dynamic>> snap = await ref.get();
    if (snap.exists) return;
    final String? display = user.displayName?.trim();
    final String name = display != null && display.isNotEmpty
        ? display
        : _defaultName(user.uid);
    await _writeUserDocument(user, name);
  }

  Future<void> _writeUserDocument(User user, String name) {
    return _db.collection('users').doc(user.uid).set(<String, dynamic>{
      'name': name,
      'email': user.email ?? '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'coupleId': null,
      'sharing': false,
      'consentAt': null,
      'pairCode': null,
    });
  }

  static String _defaultName(String uid) {
    final String id = uid.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
    final String tag = id.length >= 4 ? id.substring(0, 4) : id.padRight(4, '0');
    return 'Pengguna $tag';
  }

  static String _randomString(Random random, int length) {
    const String alphabet =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < length; i++) {
      buffer.write(alphabet[random.nextInt(alphabet.length)]);
    }
    return buffer.toString();
  }

  /// Pesan error yang ramah pengguna (bahasa Indonesia).
  static String errorMessage(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'operation-not-allowed':
          return 'Layanan akun otomatis belum aktif di proyek Firebase.';
        case 'network-request-failed':
          return 'Tidak ada koneksi internet.';
        case 'too-many-requests':
          return 'Terlalu banyak percobaan. Coba lagi beberapa saat lagi.';
      }
      return 'Gagal menyiapkan sesi perangkat (${error.code}).';
    }
    if (error is FirebaseException) {
      return 'Terjadi kesalahan (${error.code}). Coba lagi.';
    }
    return 'Terjadi kesalahan. Coba lagi.';
  }
}
