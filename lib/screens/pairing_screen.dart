import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/utils.dart';
import '../models/pair_code.dart';
import '../services/auth_service.dart';
import '../services/couple_service.dart';
import '../widgets/app_widgets.dart';

/// Layar saat pengguna belum terhubung dengan pasangan.
///
/// Dua jalur: membuat kode undangan (dengan persetujuan eksplisit) atau
/// memasukkan kode pasangan (lalu menyetujui berbagi dua arah).
class PairingScreen extends StatefulWidget {
  const PairingScreen({
    super.key,
    required this.user,
    required this.userData,
    required this.userName,
    this.notice,
  });

  final User user;
  final Map<String, dynamic> userData;
  final String userName;
  final String? notice;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final CoupleService _couples = CoupleService();
  final AuthService _auth = AuthService();
  final TextEditingController _codeController = TextEditingController();

  int _tab = 0;

  // --- Kode saya ---
  String? _myCode;
  bool _consentMine = false;
  bool _creatingCode = false;
  String? _myCodeError;

  // --- Masukkan kode ---
  bool _lookingUp = false;
  bool _joining = false;
  String? _joinError;
  PairCodeInfo? _partnerInfo;
  bool _consentJoin = false;

  String get _uid => widget.user.uid;

  @override
  void initState() {
    super.initState();
    final Object? existing = widget.userData['pairCode'];
    if (existing is String && existing.isNotEmpty) {
      _myCode = existing;
    }
  }

  @override
  void didUpdateWidget(covariant PairingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_myCode == null) {
      final Object? existing = widget.userData['pairCode'];
      if (existing is String && existing.isNotEmpty) {
        _myCode = existing;
      }
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _friendlyFirestoreError(Object error, {required String fallback}) {
    if (error is PairingException) return error.message;
    if (error is FirebaseException) {
      if (error.code == 'permission-denied') {
        return 'Akses ditolak aturan Firestore. Pastikan firestore.rules sudah di-deploy, atau minta pasangan membuat kode baru.';
      }
      if (error.code == 'unavailable' ||
          error.code == 'network-request-failed') {
        return 'Tidak ada koneksi internet. Coba lagi.';
      }
    }
    return fallback;
  }

  // ---------------------------------------------------------------------------
  // Kode saya
  // ---------------------------------------------------------------------------

  Future<void> _createCode() async {
    if (!_consentMine || _creatingCode) return;
    setState(() {
      _creatingCode = true;
      _myCodeError = null;
    });
    try {
      final String? oldCode = _myCode ?? widget.userData['pairCode'] as String?;
      final String code = await _couples.createPairCode(
        uid: _uid,
        name: widget.userName,
        previousCode: oldCode,
      );
      if (!mounted) return;
      setState(() => _myCode = code);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _myCodeError = _friendlyFirestoreError(
          e,
          fallback: 'Gagal membuat kode undangan. Coba lagi.',
        );
      });
    } finally {
      if (mounted) setState(() => _creatingCode = false);
    }
  }

  Future<void> _cancelCode() async {
    final String? code = _myCode;
    if (code == null) return;
    setState(() => _creatingCode = true);
    try {
      await _couples.cancelPairCode(uid: _uid, code: code);
      if (!mounted) return;
      setState(() {
        _myCode = null;
        _consentMine = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _myCodeError = _friendlyFirestoreError(
          e,
          fallback: 'Gagal membatalkan kode. Coba lagi.',
        );
      });
    } finally {
      if (mounted) setState(() => _creatingCode = false);
    }
  }

  Future<void> _copyCode() async {
    final String? code = _myCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    _snack('Kode disalin: $code');
  }

  // ---------------------------------------------------------------------------
  // Masukkan kode
  // ---------------------------------------------------------------------------

  Future<void> _lookup() async {
    final String code = normalizePairCode(_codeController.text);
    if (code.length != pairCodeLength) {
      setState(() => _joinError = 'Kode harus $pairCodeLength karakter.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _lookingUp = true;
      _joinError = null;
      _partnerInfo = null;
      _consentJoin = false;
    });
    try {
      final PairCodeInfo? info = await _couples.lookupPairCode(code);
      if (!mounted) return;
      if (info == null) {
        setState(
          () => _joinError = 'Kode tidak ditemukan atau sudah dipakai. Minta pasanganmu membuat kode baru.',
        );
      } else if (info.uid == _uid) {
        setState(
          () => _joinError = 'Itu kode kamu sendiri. Masukkan kode yang dibuat oleh pasanganmu.',
        );
      } else {
        setState(() => _partnerInfo = info);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _joinError = _friendlyFirestoreError(
          e,
          fallback: 'Gagal memeriksa kode. Periksa koneksi lalu coba lagi.',
        );
      });
    } finally {
      if (mounted) setState(() => _lookingUp = false);
    }
  }

  Future<void> _join() async {
    final PairCodeInfo? info = _partnerInfo;
    if (info == null || !_consentJoin || _joining) return;
    setState(() {
      _joining = true;
      _joinError = null;
    });
    try {
      await _couples.joinWithCode(
        myUid: _uid,
        myName: widget.userName,
        rawCode: info.code,
      );
      // Setelah berhasil, users/{uid}.coupleId terisi dan HomeGate otomatis
      // beralih ke layar peta.
    } catch (e) {
      if (!mounted) return;
      final String message =
          e is FirebaseException && e.code == 'permission-denied'
          ? 'Kode sudah dipakai, kedaluwarsa, atau salah satu pihak sudah terhubung dengan orang lain.'
          : _friendlyFirestoreError(e, fallback: 'Gagal terhubung. Coba lagi.');
      setState(() => _joinError = message);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _signOut() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: const Text('Kamu bisa masuk kembali kapan saja.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _auth.signOut();
    } catch (_) {
      _snack('Gagal keluar. Coba lagi.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hubungkan Pasangan'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Keluar',
            onPressed: _signOut,
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: <Widget>[
            if (widget.notice != null) ...<Widget>[
              InfoBox(
                text: widget.notice!,
                icon: Icons.link_off_rounded,
                backgroundColor: scheme.tertiaryContainer.withValues(
                  alpha: 0.55,
                ),
                iconColor: scheme.onTertiaryContainer,
              ),
              const SizedBox(height: 14),
            ],
            Text(
              'Satu pasangan, dua persetujuan.',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Kalian berdua memasang aplikasi ini. Satu orang membuat kode undangan, yang lain memasukkannya. '
              'Setelah terhubung, kalian saling melihat lokasi saat berbagi diaktifkan — dan keduanya bisa menjeda kapan saja.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            SegmentedButton<int>(
              segments: const <ButtonSegment<int>>[
                ButtonSegment<int>(
                  value: 0,
                  label: Text('Kode Saya'),
                  icon: Icon(Icons.qr_code_2_rounded),
                ),
                ButtonSegment<int>(
                  value: 1,
                  label: Text('Masukkan Kode'),
                  icon: Icon(Icons.password_rounded),
                ),
              ],
              selected: <int>{_tab},
              onSelectionChanged: (Set<int> value) =>
                  setState(() => _tab = value.first),
              showSelectedIcon: false,
            ),
            const SizedBox(height: 18),
            if (_tab == 0)
              _buildMyCodeSection(theme)
            else
              _buildJoinSection(theme),
            const SizedBox(height: 22),
            _buildPrinciples(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildMyCodeSection(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    final String? code = _myCode;
    if (code == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.qr_code_2_rounded,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Buat kode undangan',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Tunjukkan kode/QR ke pasanganmu. Kode berlaku 30 menit sejak dibuat, atau sampai dipakai atau dibatalkan.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _ConsentTile(
                value: _consentMine,
                onChanged: _creatingCode
                    ? null
                    : (bool v) => setState(() => _consentMine = v),
                text:
                    'Saya setuju lokasi saya dibagikan kepada pasangan yang memasukkan kode ini. '
                    'Saya mengerti berbagi bisa saya jeda kapan saja, dan tidak akan aktif otomatis setelah dijeda.',
              ),
              if (_myCodeError != null) ...<Widget>[
                const SizedBox(height: 12),
                InfoBox(
                  text: _myCodeError!,
                  icon: Icons.error_outline_rounded,
                  iconColor: scheme.error,
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _consentMine && !_creatingCode ? _createCode : null,
                icon: _creatingCode
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.qr_code_2_rounded),
                label: const Text('Buat kode undangan'),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Kode undangan kamu',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tunjukkan ke pasanganmu atau minta dia memindai QR ini dengan kamera HP-nya.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: QrImageView(
                  data: code,
                  size: 190,
                  backgroundColor: Colors.white,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  semanticsLabel: 'QR kode undangan $code',
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: SelectableText(
                code,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 8,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _creatingCode ? null : _copyCode,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Salin kode'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _creatingCode ? null : _cancelCode,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Batalkan'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Menunggu pasangan memasukkan kode…',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (_myCodeError != null) ...<Widget>[
              const SizedBox(height: 12),
              InfoBox(
                text: _myCodeError!,
                icon: Icons.error_outline_rounded,
                iconColor: scheme.error,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildJoinSection(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    final PairCodeInfo? info = _partnerInfo;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Masukkan kode dari pasanganmu',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Kode terdiri dari 6 huruf/angka. Minta pasanganmu membuka menu "Kode Saya".',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _codeController,
              enabled: !_joining,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.characters,
              keyboardType: TextInputType.text,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: pairCodeLength,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                LengthLimitingTextInputFormatter(pairCodeLength),
              ],
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 8,
              ),
              decoration: const InputDecoration(
                counterText: '',
                hintText: 'ABC234',
                hintStyle: TextStyle(
                  letterSpacing: 8,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onChanged: (String value) {
                if (_partnerInfo != null || _joinError != null) {
                  setState(() {
                    _partnerInfo = null;
                    _joinError = null;
                    _consentJoin = false;
                  });
                }
              },
              onSubmitted: (_) => _lookingUp || _joining ? null : _lookup(),
            ),
            const SizedBox(height: 14),
            if (info == null)
              FilledButton.icon(
                onPressed: _lookingUp || _joining ? null : _lookup,
                icon: _lookingUp
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.search_rounded),
                label: const Text('Periksa kode'),
              )
            else ...<Widget>[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: <Widget>[
                    CircleAvatar(
                      backgroundColor: scheme.primary,
                      child: Text(
                        info.name.isEmpty
                            ? '?'
                            : info.name.characters.first.toUpperCase(),
                        style: TextStyle(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Kode milik',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            info.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _joining
                          ? null
                          : () => setState(() => _partnerInfo = null),
                      child: const Text('Ganti'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _ConsentTile(
                value: _consentJoin,
                onChanged: _joining
                    ? null
                    : (bool v) => setState(() => _consentJoin = v),
                text:
                    'Saya setuju lokasi saya dibagikan kepada ${info.name}, dan saya menerima lokasi ${info.name}. '
                    'Saya mengerti berbagi ini bisa dijeda kapan saja oleh siapa pun, dan tidak aktif otomatis setelah dijeda atau setelah HP dinyalakan ulang.',
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _consentJoin && !_joining ? _join : null,
                icon: _joining
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.link_rounded),
                label: Text('Hubungkan dengan ${info.name}'),
              ),
            ],
            if (_joinError != null) ...<Widget>[
              const SizedBox(height: 14),
              InfoBox(
                text: _joinError!,
                icon: Icons.error_outline_rounded,
                iconColor: scheme.error,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPrinciples(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    const List<(IconData, String, String)> items = <(IconData, String, String)>[
      (
        Icons.visibility_outlined,
        'Transparan',
        'Tidak ada pelacakan tersembunyi. Saat berbagi aktif, selalu ada notifikasi permanen (Android) atau indikator lokasi (iOS).',
      ),
      (
        Icons.swap_horiz_rounded,
        'Dua arah & setara',
        'Kalian berdua bisa melihat, menjeda, atau mengakhiri berbagi kapan saja.',
      ),
      (
        Icons.pause_circle_outline_rounded,
        'Jeda berarti jeda',
        'Kalau kamu menjeda, berbagi tetap berhenti sampai kamu menyalakannya lagi — tidak ada penyalakan ulang paksa.',
      ),
      (
        Icons.restart_alt_rounded,
        'Lanjut setelah HP menyala ulang',
        'Berbagi dilanjutkan otomatis setelah reboot hanya bila sebelumnya memang sedang aktif.',
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            'Prinsip aplikasi ini',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: <Widget>[
                for (int i = 0; i < items.length; i++) ...<Widget>[
                  if (i > 0) const Divider(height: 1, indent: 60),
                  ListTile(
                    leading: Icon(items[i].$1, color: scheme.primary),
                    title: Text(
                      items[i].$2,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      items[i].$3,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ConsentTile extends StatelessWidget {
  const _ConsentTile({
    required this.value,
    required this.onChanged,
    required this.text,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Checkbox(
              value: value,
              onChanged: onChanged == null
                  ? null
                  : (bool? v) => onChanged!(v ?? false),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
