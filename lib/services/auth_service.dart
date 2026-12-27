import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Autentikasi email/password + dokumen profil `users/{uid}`.
class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<void> signIn({required String email, required String password}) async {
    await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<void> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final UserCredential credential = await _auth
        .createUserWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
    final User user = credential.user!;
    await user.updateDisplayName(name.trim());
    await _db.collection('users').doc(user.uid).set(<String, dynamic>{
      'name': name.trim(),
      'email': email.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'coupleId': null,
      'sharing': false,
      'consentAt': null,
      'pairCode': null,
    });
  }

  /// Membuat dokumen profil bila belum ada (mis. pendaftaran sebelumnya terputus).
  Future<void> ensureUserDocument(User user) async {
    final DocumentReference<Map<String, dynamic>> ref = _db
        .collection('users')
        .doc(user.uid);
    final DocumentSnapshot<Map<String, dynamic>> snap = await ref.get();
    if (snap.exists) return;
    await ref.set(<String, dynamic>{
      'name': user.displayName?.trim().isNotEmpty == true
          ? user.displayName!.trim()
          : (user.email?.split('@').first ?? 'Pengguna'),
      'email': user.email ?? '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'coupleId': null,
      'sharing': false,
      'consentAt': null,
      'pairCode': null,
    });
  }

  Future<void> signOut() => _auth.signOut();

  /// Pesan error yang ramah pengguna (bahasa Indonesia).
  static String errorMessage(Object error) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'email-already-in-use':
          return 'Email sudah terdaftar. Silakan masuk.';
        case 'invalid-email':
          return 'Format email tidak valid.';
        case 'weak-password':
          return 'Password terlalu lemah (minimal 6 karakter).';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Email atau password salah.';
        case 'user-disabled':
          return 'Akun ini dinonaktifkan.';
        case 'too-many-requests':
          return 'Terlalu banyak percobaan. Coba lagi beberapa saat lagi.';
        case 'network-request-failed':
          return 'Tidak ada koneksi internet.';
        case 'operation-not-allowed':
          return 'Metode Email/Password belum diaktifkan di Firebase Console.';
        case 'missing-password':
          return 'Password wajib diisi.';
      }
      return 'Gagal autentikasi (${error.code}).';
    }
    if (error is FirebaseException) {
      return 'Terjadi kesalahan (${error.code}). Coba lagi.';
    }
    return 'Terjadi kesalahan. Coba lagi.';
  }
}
