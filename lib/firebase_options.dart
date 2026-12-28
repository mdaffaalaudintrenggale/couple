// Konfigurasi Firebase proyek couple-519016.
// Ditulis manual dari `firebase apps:sdkconfig` (Android & iOS).
// Nilai di bawah adalah pengenal publik aplikasi, bukan rahasia server.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class DefaultFirebaseOptions {
  const DefaultFirebaseOptions._();

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDc03qPi98WA9aKbaXoqLvKWoSHBayRRec',
    appId: '1:562356981689:android:00a5c0b95e306992423068',
    messagingSenderId: '562356981689',
    projectId: 'couple-519016',
    storageBucket: 'couple-519016.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyBE_mkO9msjx-ekGD_DJe0pfm1cBC8e6cY',
    appId: '1:562356981689:ios:be55942062d49e43423068',
    messagingSenderId: '562356981689',
    projectId: 'couple-519016',
    storageBucket: 'couple-519016.firebasestorage.app',
    iosBundleId: 'id.couplelocator.coupleLocator',
  );

  static FirebaseOptions get currentPlatform {
    if (defaultTargetPlatform == TargetPlatform.android) return android;
    if (defaultTargetPlatform == TargetPlatform.iOS) return ios;
    throw UnsupportedError(
      'Couple Locator hanya mendukung Android dan iOS.',
    );
  }
}
