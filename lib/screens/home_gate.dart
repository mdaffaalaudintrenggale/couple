import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../models/couple.dart';
import '../services/auth_service.dart';
import '../services/couple_service.dart';
import '../services/location_sharing_controller.dart';
import '../widgets/app_widgets.dart';
import 'main_screen.dart';
import 'pairing_screen.dart';

/// Penentu layar setelah login:
/// - `users/{uid}` belum punya `coupleId` -> [PairingScreen]
/// - pasangan aktif -> [MainScreen]
/// - pasangan sudah diakhiri -> bersihkan sisi sendiri lalu [PairingScreen]
class HomeGate extends StatefulWidget {
  const HomeGate({super.key, required this.user});

  final User user;

  @override
  State<HomeGate> createState() => _HomeGateState();
}

class _HomeGateState extends State<HomeGate> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final AuthService _auth = AuthService();
  final CoupleService _couples = CoupleService();

  late Stream<DocumentSnapshot<Map<String, dynamic>>> _userStream;
  bool _ensuringDoc = false;
  String? _cleanupCoupleId;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _userStream = _db.collection('users').doc(widget.user.uid).snapshots();
  }

  void _retryUser() {
    setState(() {
      _userStream = _db.collection('users').doc(widget.user.uid).snapshots();
    });
  }

  Future<void> _signOut() async {
    unawaited(LocationSharingController.instance.shutdownAndStop());
    try {
      await _auth.signOut();
    } catch (_) {}
  }

  void _ensureUserDocument() {
    if (_ensuringDoc) return;
    _ensuringDoc = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _auth.ensureUserDocument(widget.user);
      } catch (_) {
        // Akan dicoba lagi pada build berikutnya.
      } finally {
        _ensuringDoc = false;
      }
    });
  }

  /// Dipanggil ketika pasangan sudah tidak aktif. Menghentikan layanan lokal
  /// dan melepas `coupleId` milik sendiri; pasangan lain tidak bisa mengubah
  /// dokumen pengguna ini, jadi pembersihan dilakukan di perangkat masing-masing.
  void _scheduleEndedCleanup(String coupleId, Couple? couple) {
    if (_cleanupCoupleId == coupleId) return;
    _cleanupCoupleId = coupleId;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await LocationSharingController.instance.forceStopLocal();
      try {
        await _couples.clearMyCouple(widget.user.uid);
        if (!mounted) return;
        setState(() {
          _notice = couple?.endedBy == widget.user.uid
              ? 'Kamu telah mengakhiri berbagi dengan pasangan.'
              : 'Pasangan telah mengakhiri berbagi lokasi.';
        });
      } catch (_) {
        _cleanupCoupleId = null;
        Future<void>.delayed(const Duration(seconds: 3), () {
          if (mounted) setState(() {});
        });
      }
    });
  }

  String _nameFrom(Map<String, dynamic> userData) {
    final String? stored = (userData['name'] as String?)?.trim();
    if (stored != null && stored.isNotEmpty) return stored;
    final String? display = widget.user.displayName?.trim();
    if (display != null && display.isNotEmpty) return display;
    return widget.user.email?.split('@').first ?? 'Saya';
  }

  @override
  Widget build(BuildContext context) {
    final String uid = widget.user.uid;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _userStream,
      builder:
          (
            BuildContext context,
            AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> userSnap,
          ) {
            if (userSnap.hasError) {
              return ErrorScaffold(
                message: 'Tidak bisa memuat profil pengguna. Periksa koneksi internet dan aturan Firestore.',
                onRetry: _retryUser,
                onSignOut: _signOut,
              );
            }
            if (!userSnap.hasData) return const SplashScreen();
            final Map<String, dynamic>? userData = userSnap.data!.data();
            if (userData == null) {
              _ensureUserDocument();
              return const SplashScreen();
            }

            final String userName = _nameFrom(userData);
            final String? coupleId = userData['coupleId'] as String?;
            if (coupleId == null) {
              return PairingScreen(
                key: ValueKey<String>('pair-$uid'),
                user: widget.user,
                userData: userData,
                userName: userName,
                notice: _notice,
              );
            }

            return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              key: ValueKey<String>('couple-$coupleId'),
              stream: _db.collection('couples').doc(coupleId).snapshots(),
              builder:
                  (
                    BuildContext context,
                    AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>>
                    coupleSnap,
                  ) {
                    if (coupleSnap.hasError) {
                      return ErrorScaffold(
                        message: 'Tidak bisa memuat data pasangan. Periksa koneksi internet.',
                        onSignOut: _signOut,
                      );
                    }
                    if (!coupleSnap.hasData) return const SplashScreen();
                    final Map<String, dynamic>? coupleData = coupleSnap.data!
                        .data();
                    final Couple? couple = coupleData == null
                        ? null
                        : Couple.fromMap(coupleId, coupleData);

                    final bool valid =
                        couple != null &&
                        couple.isActive &&
                        couple.members.length == 2 &&
                        couple.members.contains(uid);
                    if (!valid) {
                      _scheduleEndedCleanup(coupleId, couple);
                      return const SplashScreen();
                    }

                    return MainScreen(
                      key: ValueKey<String>('main-$coupleId'),
                      user: widget.user,
                      couple: couple,
                      userName: userName,
                      autoResume: userData['sharing'] == true,
                    );
                  },
            );
          },
    );
  }
}
