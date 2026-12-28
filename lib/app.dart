import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme.dart';
import 'firebase_options.dart';
import 'screens/auth_gate.dart';
import 'widgets/app_widgets.dart';

/// Akar aplikasi Couple Locator.
class CoupleLocatorApp extends StatelessWidget {
  const CoupleLocatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Couple Locator',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      locale: const Locale('id', 'ID'),
      supportedLocales: const <Locale>[Locale('id', 'ID')],
      // GlobalMaterialLocalizations (termasuk delegate widget & cupertino)
      // diekspor oleh material_ui; string bawaan Material jadi berbahasa Indonesia.
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const StartupGate(),
    );
  }
}

/// Menyiapkan Firebase lalu langsung membuka sesi perangkat.
///
/// Tidak ada layar konfigurasi: bila koneksi gagal, pengguna hanya melihat
/// pesan singkat dan tombol coba lagi.
class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  late Future<void> _startup;

  @override
  void initState() {
    super.initState();
    _startup = _initializeFirebase();
  }

  Future<void> _initializeFirebase() async {
    if (Firebase.apps.isNotEmpty) return;
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }

  void _retry() {
    setState(() {
      _startup = _initializeFirebase();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _startup,
      builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
        if (snapshot.hasError) {
          return ErrorScaffold(
            message:
                'Layanan belum bisa dihubungi. Periksa koneksi internet, lalu coba lagi.',
            onRetry: _retry,
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const SplashScreen();
        }
        return const AuthGate();
      },
    );
  }
}
