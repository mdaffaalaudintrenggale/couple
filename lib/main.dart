import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'screens/setup_error_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --- Konfigurasi task latar belakang Android (foreground service) ---
  // Harus dijalankan sebelum runApp. Notifikasi permanen selalu menyebut
  // channel "Berbagi Lokasi" dan teks yang menjelaskan ke siapa lokasi dibagikan.
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'location_sharing',
      channelName: 'Berbagi Lokasi',
      channelDescription:
          'Notifikasi permanen selama lokasi kamu dibagikan ke pasangan.',
      channelImportance: NotificationChannelImportance.LOW,
      priority: NotificationPriority.LOW,
      enableVibration: false,
      playSound: false,
      showWhen: false,
      showBadge: false,
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: false,
      playSound: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      // Mengambil & menulis posisi setiap 30 detik selama service berjalan.
      eventAction: ForegroundTaskEventAction.repeat(30000),
      // Hanya melanjutkan service yang sebelumnya memang sedang berjalan
      // (mis. setelah HP menyala ulang / aplikasi diperbarui). Service yang
      // dihentikan lewat stopService() tidak dinyalakan kembali.
      autoRunOnBoot: true,
      autoRunOnMyPackageReplaced: true,
      allowWakeLock: true,
      allowWifiLock: true,
      // Bila proses dimatikan sistem, service dijadwalkan ulang otomatis.
      allowAutoRestart: true,
      // Jangan ikut berhenti saat aplikasi di-swipe dari daftar aplikasi
      // terbaru: berbagi lokasi harus tetap berjalan selama sakelar aktif.
      stopWithTask: false,
    ),
  );

  // --- Firebase ---
  // Tanpa argumen opsi: Android membaca google-services.json dan iOS membaca
  // GoogleService-Info.plist yang dihasilkan `flutterfire configure`.
  Object? firebaseError;
  try {
    await Firebase.initializeApp();
  } catch (error) {
    firebaseError = error;
  }

  // Data locale Indonesia untuk format tanggal (intl).
  await initializeDateFormatting('id_ID');

  if (firebaseError != null) {
    runApp(SetupErrorApp(error: firebaseError.toString()));
    return;
  }
  runApp(const CoupleLocatorApp());
}
