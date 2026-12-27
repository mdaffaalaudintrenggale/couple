import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import 'location_background_task.dart';
import 'location_writer.dart';

/// Hasil percobaan mengaktifkan berbagi lokasi.
enum EnableOutcome {
  started,
  locationServiceDisabled,
  notificationDenied,
  permissionDenied,
  permissionDeniedForever,
  backgroundPermissionNeeded,
  error,
}

class _SharingContext {
  const _SharingContext({
    required this.uid,
    required this.coupleId,
    required this.name,
    required this.partnerName,
  });

  final String uid;
  final String coupleId;
  final String name;
  final String partnerName;
}

/// Pengendali status berbagi lokasi di HP ini.
///
/// - Android: berbagi berjalan lewat foreground service (notifikasi permanen)
///   dari `flutter_foreground_task`. Service hanya dijalankan setelah pengguna
///   menyalakan sakelar; `stopService()` menandai service berhenti dengan benar
///   sehingga `autoRunOnBoot` tidak menyalakannya kembali setelah reboot.
/// - iOS: berbagi berjalan lewat `Geolocator.getPositionStream` dengan
///   `allowBackgroundLocationUpdates` + indikator lokasi sistem (panah biru).
///   Stream dimulai ulang saat aplikasi dibuka kembali hanya bila sebelumnya aktif.
///
/// Status "aktif" selalu berarti sedang berbagi sungguhan; tidak ada
/// penyalakan ulang paksa setelah pengguna menjeda.
class LocationSharingController extends ChangeNotifier {
  LocationSharingController._();

  static final LocationSharingController instance =
      LocationSharingController._();

  static const int foregroundServiceId = 4711;

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  _SharingContext? _ctx;
  bool _attached = false;
  bool _sharing = false;
  bool _busy = false;
  String? _message;
  bool _needsBackgroundPermission = false;

  /// `true` bila pengguna (di sesi aplikasi ini) memang menginginkan berbagi
  /// aktif. Dipakai `healOnResume()` untuk memulihkan layanan yang dimatikan
  /// sistem saat aplikasi dibuka kembali — tanpa pernah menyalakan ulang
  /// berbagi yang sudah dijeda pengguna.
  bool _userWantsSharing = false;
  bool _healing = false;

  StreamSubscription<Position>? _positionSub;
  Timer? _heartbeat;
  Position? _lastFix;

  bool get sharing => _sharing;
  bool get busy => _busy;
  String? get message => _message;
  bool get needsBackgroundPermission => _needsBackgroundPermission;

  void _notify() {
    if (_attached) notifyListeners();
  }

  /// Dipanggil `MainScreen` saat mount / konteks pasangan berubah.
  ///
  /// [autoResume] berasal dari `users/{uid}.sharing`: hanya `true` bila pengguna
  /// memang sedang membagikan sebelum aplikasi ditutup.
  Future<void> attach({
    required String uid,
    required String coupleId,
    required String name,
    required String partnerName,
    bool autoResume = false,
  }) async {
    final bool sameContext = _ctx?.uid == uid && _ctx?.coupleId == coupleId;
    _ctx = _SharingContext(
      uid: uid,
      coupleId: coupleId,
      name: name,
      partnerName: partnerName,
    );
    _attached = true;
    if (!sameContext) {
      _message = null;
      _needsBackgroundPermission = false;
      _userWantsSharing = false;
    }
    await _syncState();
    // Layanan yang sudah berjalan berarti pengguna masih berbagi.
    if (_sharing) _userWantsSharing = true;

    if (autoResume && !_sharing && !_busy) {
      if (await _canResumeSilently()) {
        await enable();
        return;
      }
      // Sebelumnya aktif tetapi izin/layanan sudah dicabut: tandai berhenti
      // supaya status yang dilihat pasangan akurat.
      _userWantsSharing = false;
      unawaited(_writeSharingState(false));
    }
    _notify();
  }

  /// Dipanggil saat `MainScreen` dilepas. Berbagi yang sedang berjalan TIDAK
  /// dihentikan (mis. pengguna pindah ke layar Riwayat/Pengaturan).
  void detach() {
    _attached = false;
  }

  Future<void> _syncState() async {
    if (Platform.isAndroid) {
      try {
        final bool running = await FlutterForegroundTask.isRunningService;
        _sharing = running;
        final _SharingContext? ctx = _ctx;
        if (running && ctx != null) {
          final String? savedCouple =
              await FlutterForegroundTask.getData<String>(key: taskKeyCoupleId);
          final String? savedPartner =
              await FlutterForegroundTask.getData<String>(
                key: taskKeyPartnerName,
              );
          if (savedCouple != ctx.coupleId || savedPartner != ctx.partnerName) {
            // Service berjalan dengan konfigurasi lama -> mulai ulang dengan data terbaru.
            await _startAndroid(ctx);
          }
        }
      } catch (_) {}
    } else {
      _sharing = _positionSub != null;
    }
    _notify();
  }

  Future<bool> _canResumeSilently() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      final LocationPermission permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always) return false;
      if (Platform.isAndroid) {
        final NotificationPermission notif =
            await FlutterForegroundTask.checkNotificationPermission();
        if (notif != NotificationPermission.granted) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Menyalakan berbagi. Meminta izin yang belum ada lewat dialog sistem.
  Future<EnableOutcome> enable() async {
    final _SharingContext? ctx = _ctx;
    if (ctx == null) return EnableOutcome.error;
    if (_busy) return EnableOutcome.error;
    _busy = true;
    _message = null;
    _needsBackgroundPermission = false;
    _notify();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _message =
            'Lokasi/GPS HP sedang mati. Nyalakan lokasi untuk mulai berbagi.';
        return EnableOutcome.locationServiceDisabled;
      }

      if (Platform.isAndroid) {
        NotificationPermission notif =
            await FlutterForegroundTask.checkNotificationPermission();
        if (notif != NotificationPermission.granted) {
          notif = await FlutterForegroundTask.requestNotificationPermission();
        }
        if (notif != NotificationPermission.granted) {
          _message = 'Izin notifikasi diperlukan supaya notifikasi "Lokasi sedang dibagikan" selalu tampil selama berbagi. Aktifkan lewat Pengaturan aplikasi.';
          return EnableOutcome.notificationDenied;
        }
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        _message = 'Izin lokasi ditolak permanen. Buka Pengaturan aplikasi > Izin > Lokasi, lalu pilih "Selalu".';
        return EnableOutcome.permissionDeniedForever;
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.unableToDetermine) {
        _message = 'Tanpa izin lokasi, berbagi tidak bisa dimulai.';
        return EnableOutcome.permissionDenied;
      }
      if (permission != LocationPermission.always) {
        _needsBackgroundPermission = true;
        _message = Platform.isAndroid
            ? 'Pilih izin lokasi "Izinkan sepanjang waktu" di Pengaturan agar berbagi tetap jalan saat aplikasi di latar belakang.'
            : 'Pilih izin lokasi "Selalu" di Pengaturan agar berbagi tetap jalan saat aplikasi di latar belakang.';
        return EnableOutcome.backgroundPermissionNeeded;
      }

      final bool ok = Platform.isAndroid
          ? await _startAndroid(ctx)
          : await _startIos(ctx);
      if (!ok) return EnableOutcome.error;

      _sharing = true;
      _userWantsSharing = true;
      _needsBackgroundPermission = false;
      _message = null;
      unawaited(_writeSharingState(true));
      return EnableOutcome.started;
    } catch (e) {
      _message = 'Gagal memulai berbagi lokasi: $e';
      return EnableOutcome.error;
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Menjeda berbagi. Status langsung terlihat oleh pasangan sebagai
  /// "sedang tidak membagikan lokasi" dan tetap terjeda sampai dinyalakan lagi.
  Future<void> disable() async {
    if (_ctx == null || _busy) return;
    _busy = true;
    _notify();
    try {
      await _stopLocal();
      _sharing = false;
      _userWantsSharing = false;
      _message = null;
      _needsBackgroundPermission = false;
      unawaited(_writeSharingState(false));
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Dipanggil `MainScreen` setiap kali aplikasi kembali ke depan.
  ///
  /// Memulihkan berbagi yang mati karena proses/layanan dihentikan sistem
  /// (mis. pembersih cache OEM atau penghemat baterai), tetapi HANYA bila
  /// pengguna belum menjeda berbagi dan semua izin masih lengkap. Tidak ada
  /// dialog izin yang dipaksakan di sini; bila izin sudah dicabut, status
  /// ditandai berhenti agar yang dilihat pasangan akurat.
  Future<void> healOnResume() async {
    final _SharingContext? ctx = _ctx;
    if (ctx == null || _busy || _healing || !_userWantsSharing) return;
    _healing = true;
    try {
      final bool alive;
      if (Platform.isAndroid) {
        alive = await FlutterForegroundTask.isRunningService;
      } else {
        alive = _positionSub != null;
      }
      if (alive) {
        if (!_sharing) {
          _sharing = true;
          _notify();
        }
        return;
      }

      if (!await _canResumeSilently()) {
        _sharing = false;
        _userWantsSharing = false;
        _notify();
        unawaited(_writeSharingState(false));
        return;
      }
      if (_busy) return;

      _busy = true;
      try {
        final bool ok = Platform.isAndroid
            ? await _startAndroid(ctx)
            : await _startIos(ctx);
        if (ok) {
          _sharing = true;
          _message = null;
          _needsBackgroundPermission = false;
          unawaited(_writeSharingState(true));
        } else {
          _sharing = false;
          _userWantsSharing = false;
        }
      } finally {
        _busy = false;
        _notify();
      }
    } catch (_) {
      // Pemulihan berjalan diam-diam; kegagalan tidak boleh membuat app crash.
    } finally {
      _healing = false;
    }
  }

  /// Menghentikan berbagi secara lokal tanpa menulis ke Firestore.
  /// Dipakai saat pasangan mengakhiri hubungan (akses dokumen sudah dicabut).
  Future<void> forceStopLocal() async {
    _ctx = null;
    _sharing = false;
    _userWantsSharing = false;
    _busy = false;
    _message = null;
    _needsBackgroundPermission = false;
    _notify();
    await _stopLocal();
    _notify();
  }

  /// Menghentikan berbagi, menandai "tidak membagikan" di Firestore, lalu
  /// membersihkan konteks. Dipakai sebelum keluar akun / mengakhiri pasangan.
  Future<void> shutdownAndStop() async {
    final _SharingContext? ctx = _ctx;
    if (ctx != null) {
      try {
        await _writeSharingState(false).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    _ctx = null;
    _sharing = false;
    _userWantsSharing = false;
    _busy = false;
    _message = null;
    _needsBackgroundPermission = false;
    await _stopLocal();
    _notify();
  }

  Future<void> _writeSharingState(bool sharing) async {
    final _SharingContext? ctx = _ctx;
    if (ctx == null) return;
    try {
      await LocationWriter.setSharing(
        uid: ctx.uid,
        coupleId: ctx.coupleId,
        name: ctx.name,
        sharing: sharing,
      );
    } catch (_) {}
    try {
      await _db.collection('users').doc(ctx.uid).update(<String, dynamic>{
        'sharing': sharing,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  Future<bool> _startAndroid(_SharingContext ctx) async {
    await FlutterForegroundTask.saveData(key: taskKeyUid, value: ctx.uid);
    await FlutterForegroundTask.saveData(
      key: taskKeyCoupleId,
      value: ctx.coupleId,
    );
    await FlutterForegroundTask.saveData(key: taskKeyName, value: ctx.name);
    await FlutterForegroundTask.saveData(
      key: taskKeyPartnerName,
      value: ctx.partnerName,
    );

    final bool running = await FlutterForegroundTask.isRunningService;
    final ServiceRequestResult result = running
        ? await FlutterForegroundTask.restartService()
        : await FlutterForegroundTask.startService(
            serviceId: foregroundServiceId,
            serviceTypes: const <ForegroundServiceTypes>[
              ForegroundServiceTypes.location,
            ],
            notificationTitle: 'Lokasi sedang dibagikan',
            notificationText: shareNotificationText(ctx.partnerName),
            callback: locationTaskCallback,
          );
    if (result is ServiceRequestFailure) {
      _message = 'Layanan latar belakang gagal dijalankan: ${result.error}';
      return false;
    }
    return true;
  }

  Future<bool> _startIos(_SharingContext ctx) async {
    await _positionSub?.cancel();
    _heartbeat?.cancel();
    _lastFix = null;

    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: AppleSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 5,
            activityType: ActivityType.other,
            pauseLocationUpdatesAutomatically: false,
            showBackgroundLocationIndicator: true,
            allowBackgroundLocationUpdates: true,
          ),
        ).listen((Position pos) {
          _lastFix = pos;
          unawaited(_writeFixSafely(ctx, pos));
        }, onError: (_) {});

    // Saat diam, stream bisa jarang mengirim posisi: tetap segarkan updatedAt
    // selama proses aplikasi hidup agar pasangan tahu HP masih aktif.
    _heartbeat = Timer.periodic(const Duration(seconds: 60), (_) {
      final Position? fix = _lastFix;
      if (fix == null) return;
      unawaited(_writeLatestSafely(ctx, fix));
    });
    return true;
  }

  Future<void> _writeFixSafely(_SharingContext ctx, Position pos) async {
    try {
      await LocationWriter.writeFix(
        uid: ctx.uid,
        coupleId: ctx.coupleId,
        name: ctx.name,
        lat: pos.latitude,
        lng: pos.longitude,
        accuracy: pos.accuracy,
      );
    } catch (_) {}
  }

  Future<void> _writeLatestSafely(_SharingContext ctx, Position pos) async {
    try {
      await LocationWriter.writeLatest(
        uid: ctx.uid,
        coupleId: ctx.coupleId,
        name: ctx.name,
        lat: pos.latitude,
        lng: pos.longitude,
        accuracy: pos.accuracy,
      );
    } catch (_) {}
  }

  Future<void> _stopLocal() async {
    if (Platform.isAndroid) {
      try {
        if (await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.stopService();
        }
      } catch (_) {}
      for (final String key in taskConfigKeys) {
        try {
          await FlutterForegroundTask.removeData(key: key);
        } catch (_) {}
      }
    } else {
      _heartbeat?.cancel();
      _heartbeat = null;
      await _positionSub?.cancel();
      _positionSub = null;
      _lastFix = null;
    }
  }

  Future<void> openAppSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  Future<void> openLocationSettings() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (!Platform.isAndroid) return true;
    try {
      return await FlutterForegroundTask.isIgnoringBatteryOptimizations;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestBatteryExemption() async {
    if (!Platform.isAndroid) return;
    try {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    } catch (_) {}
  }
}
