import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';

import 'location_writer.dart';

/// Kunci data konfigurasi yang disimpan untuk task latar belakang.
/// Data ini bertahan setelah reboot karena disimpan di SharedPreferences plugin.
const String taskKeyUid = 'cl_uid';
const String taskKeyCoupleId = 'cl_couple_id';
const String taskKeyName = 'cl_name';
const String taskKeyPartnerName = 'cl_partner_name';

/// Seluruh kunci konfigurasi task, dipakai saat membersihkan data.
const List<String> taskConfigKeys = <String>[
  taskKeyUid,
  taskKeyCoupleId,
  taskKeyName,
  taskKeyPartnerName,
];

/// Judul notifikasi saat berbagi berjalan normal.
const String shareNotificationTitle = 'Lokasi sedang dibagikan';

/// Judul notifikasi saat berbagi aktif tetapi sementara tidak bisa mengirim
/// posisi (GPS mati, izin dicabut, atau sesi berakhir).
const String sharePendingTitle = 'Berbagi lokasi tertunda';

/// Teks notifikasi permanen — selalu menyebut ke siapa lokasi dibagikan.
String shareNotificationText(String partnerName) =>
    'Dibagikan ke $partnerName · ketuk untuk membuka';

/// Entry point isolate task. Harus top-level dan ber-`vm:entry-point`.
@pragma('vm:entry-point')
void locationTaskCallback() {
  FlutterForegroundTask.setTaskHandler(LocationTaskHandler());
}

/// Task yang berjalan di foreground service Android:
/// setiap 30 detik mengambil posisi lalu menulis ke Firestore.
///
/// Karena berjalan di FlutterEngine terpisah, Firebase diinisialisasi ulang
/// di isolate ini. Hanya operasi tulis one-off yang dipakai.
///
/// Layanan menghentikan dirinya sendiri (dengan benar, sehingga tidak
/// dijalankan ulang otomatis) bila konfigurasi hilang, sesi login berakhir,
/// atau akses ke data pasangan dicabut. Saat GPS mati atau izin dicabut
/// sementara, layanan tetap hidup dan mencoba lagi pada tick berikutnya.
class LocationTaskHandler extends TaskHandler {
  bool _firebaseReady = false;
  bool _busy = false;
  int _authMisses = 0;

  String? _uid;
  String? _coupleId;
  String? _name;
  String? _partnerName;

  String? _lastTitle;
  String? _lastText;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await _loadConfig();
    await _ensureFirebase();
    await _tick();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    _tick();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  Future<void> _loadConfig() async {
    _uid = await FlutterForegroundTask.getData<String>(key: taskKeyUid);
    _coupleId = await FlutterForegroundTask.getData<String>(
      key: taskKeyCoupleId,
    );
    _name = await FlutterForegroundTask.getData<String>(key: taskKeyName);
    _partnerName = await FlutterForegroundTask.getData<String>(
      key: taskKeyPartnerName,
    );
  }

  Future<void> _ensureFirebase() async {
    if (_firebaseReady) return;
    try {
      if (Firebase.apps.isEmpty) {
        // Di Android, konfigurasi dibaca dari google-services.json
        // (ditambahkan oleh `flutterfire configure`).
        await Firebase.initializeApp();
      }
      _firebaseReady = true;
    } catch (_) {
      _firebaseReady = false;
    }
  }

  Future<void> _tick() async {
    if (_busy) return;
    _busy = true;
    try {
      if (!_firebaseReady) await _ensureFirebase();
      if (!_firebaseReady) return;

      if (_uid == null || _coupleId == null) {
        await _loadConfig();
      }
      final String? uid = _uid;
      final String? coupleId = _coupleId;
      if (uid == null || coupleId == null) {
        // Konfigurasi sudah tidak ada (mis. pengguna menjeda dari aplikasi):
        // jangan biarkan layanan yatim tetap berjalan.
        await _shutdown();
        return;
      }

      // Firebase Auth memulihkan sesi dari penyimpanan native, termasuk
      // setelah proses dimulai ulang karena reboot.
      final FirebaseAuth auth = FirebaseAuth.instance;
      User? user = auth.currentUser;
      user ??= await auth.authStateChanges().first.timeout(
        const Duration(seconds: 8),
        onTimeout: () => null,
      );
      if (user == null || user.uid != uid) {
        _authMisses++;
        await _updateNotification(
          title: sharePendingTitle,
          text: 'Sesi berakhir — buka aplikasi untuk masuk kembali.',
        );
        // Beri satu kesempatan pada tick berikutnya sebelum berhenti total,
        // supaya gangguan pemulihan sesi sesaat tidak langsung mematikan.
        if (_authMisses >= 2) await _shutdown();
        return;
      }
      _authMisses = 0;

      if (!await Geolocator.isLocationServiceEnabled()) {
        await _updateNotification(
          title: sharePendingTitle,
          text:
              'GPS/lokasi HP mati — berbagi berlanjut saat lokasi dinyalakan.',
        );
        return;
      }

      final LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever ||
          permission == LocationPermission.unableToDetermine) {
        await _updateNotification(
          title: sharePendingTitle,
          text: 'Izin lokasi dicabut — buka aplikasi untuk memperbaiki.',
        );
        return;
      }

      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 20),
          ),
        );
      } catch (_) {
        final Position? last = await Geolocator.getLastKnownPosition();
        if (last != null &&
            DateTime.now().difference(last.timestamp) <
                const Duration(minutes: 5)) {
          position = last;
        }
      }
      if (position == null) {
        await _updateNotification(
          title: shareNotificationTitle,
          text: 'Mencari sinyal GPS — berbagi tetap aktif.',
        );
        return;
      }

      await LocationWriter.writeFix(
        uid: uid,
        coupleId: coupleId,
        name: _name ?? 'Saya',
        lat: position.latitude,
        lng: position.longitude,
        accuracy: position.accuracy,
      );

      await _updateNotification(
        title: shareNotificationTitle,
        text: shareNotificationText(_partnerName ?? 'pasanganmu'),
      );
    } on FirebaseException catch (e) {
      // Akses dicabut (pasangan berakhir, akun berganti, atau token tidak
      // valid): penulisan tidak akan pernah berhasil, jadi hentikan layanan
      // dengan benar alih-alih mencoba tanpa akhir di latar belakang.
      if (_isAccessRevoked(e)) {
        await _shutdown();
      }
    } catch (_) {
      // Jangan pernah crash di latar belakang; coba lagi pada tick berikutnya.
    } finally {
      _busy = false;
    }
  }

  bool _isAccessRevoked(FirebaseException e) {
    final String code = e.code.toLowerCase();
    return code == 'permission-denied' ||
        code == 'unauthenticated' ||
        code == 'unauthorized';
  }

  /// Menghentikan layanan dengan benar (ditandai berhenti, bukan dibunuh
  /// sistem) lalu menghapus konfigurasi task.
  Future<void> _shutdown() async {
    _uid = null;
    _coupleId = null;
    _name = null;
    _partnerName = null;
    for (final String key in taskConfigKeys) {
      try {
        await FlutterForegroundTask.removeData(key: key);
      } catch (_) {}
    }
    try {
      await FlutterForegroundTask.stopService();
    } catch (_) {}
  }

  Future<void> _updateNotification({
    required String title,
    required String text,
  }) async {
    // Hindari panggilan platform berulang saat isi notifikasi tidak berubah.
    if (title == _lastTitle && text == _lastText) return;
    try {
      await FlutterForegroundTask.updateService(
        notificationTitle: title,
        notificationText: text,
      );
      _lastTitle = title;
      _lastText = text;
    } catch (_) {}
  }
}
