import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../services/auth_service.dart';
import '../widgets/app_widgets.dart';
import 'home_gate.dart';

/// Gerbang awal tanpa layar daftar atau masuk.
///
/// Sesi perangkat disiapkan diam-diam lewat [AuthService.ensureSession]:
/// - berhasil -> [HomeGate] (menu sambungkan pasangan, atau peta bila sudah
///   terhubung)
/// - gagal (mis. tidak ada internet) -> pesan singkat dengan tombol coba lagi
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final AuthService _auth = AuthService();
  late Future<User> _session;

  @override
  void initState() {
    super.initState();
    _session = _auth.ensureSession();
  }

  void _retry() {
    setState(() {
      _session = _auth.ensureSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<User>(
      future: _session,
      builder: (BuildContext context, AsyncSnapshot<User> snapshot) {
        if (snapshot.hasError) {
          final Object error = snapshot.error!;
          final bool offline =
              error is FirebaseException &&
              (error.code == 'unavailable' ||
                  error.code == 'network-request-failed');
          return ErrorScaffold(
            message: offline
                ? 'Tidak ada koneksi internet. Sambungkan HP ke internet, lalu coba lagi.'
                : '${AuthService.errorMessage(error)} Periksa koneksi internet, lalu coba lagi.',
            onRetry: _retry,
          );
        }
        final User? user = snapshot.data;
        if (user == null) return const SplashScreen();
        return HomeGate(key: ValueKey<String>('home-${user.uid}'), user: user);
      },
    );
  }
}
