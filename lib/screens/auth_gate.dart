import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/app_widgets.dart';
import 'home_gate.dart';
import 'login_screen.dart';

/// Menentukan layar awal berdasarkan status autentikasi Firebase:
/// - belum masuk -> [LoginScreen]
/// - sudah masuk -> [HomeGate]
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  // Disimpan sekali agar stream tidak dibuat ulang setiap rebuild.
  late final Stream<User?> _authState = FirebaseAuth.instance
      .authStateChanges();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _authState,
      builder: (BuildContext context, AsyncSnapshot<User?> snapshot) {
        if (snapshot.hasError) {
          return const ErrorScaffold(
            message: 'Gagal memeriksa status masuk. Pastikan konfigurasi Firebase sudah benar, lalu buka ulang aplikasi.',
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const SplashScreen();
        }
        final User? user = snapshot.data ?? FirebaseAuth.instance.currentUser;
        if (user == null) return const LoginScreen();
        return HomeGate(key: ValueKey<String>('home-${user.uid}'), user: user);
      },
    );
  }
}
