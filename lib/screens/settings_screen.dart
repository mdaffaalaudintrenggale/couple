import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../core/utils.dart';
import '../models/couple.dart';
import '../services/auth_service.dart';
import '../services/couple_service.dart';
import '../services/location_sharing_controller.dart';
import '../widgets/app_widgets.dart';

/// Pengaturan: akun, pasangan, status izin perangkat, prinsip berbagi,
/// serta aksi keluar akun dan mengakhiri pasangan.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.user,
    required this.couple,
    required this.userName,
  });

  final User user;
  final Couple couple;
  final String userName;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  static const Color _okColor = Color(0xFF2E9E5B);
  static const Color _warnColor = Color(0xFFB26A00);

  final AuthService _auth = AuthService();
  final CoupleService _couples = CoupleService();
  final LocationSharingController _sharing = LocationSharingController.instance;

  LocationPermission? _permission;
  bool _locationServiceOn = false;
  NotificationPermission? _notification;
  bool? _ignoringBattery;
  bool _loadingStatus = true;

  /// `null`, `'signOut'`, atau `'unpair'` selama aksi berjalan.
  String? _busyAction;

  bool get _android => Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Saat kembali dari Pengaturan sistem, status izin berubah: muat ulang.
    if (state == AppLifecycleState.resumed) {
      _refreshStatus();
    }
  }

  Future<void> _refreshStatus() async {
    LocationPermission? permission;
    bool serviceOn = false;
    NotificationPermission? notification;
    bool? ignoringBattery;

    try {
      permission = await Geolocator.checkPermission();
      serviceOn = await Geolocator.isLocationServiceEnabled();
    } catch (_) {}

    if (_android) {
      try {
        notification =
            await FlutterForegroundTask.checkNotificationPermission();
      } catch (_) {}
      try {
        ignoringBattery = await _sharing.isIgnoringBatteryOptimizations();
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _permission = permission;
      _locationServiceOn = serviceOn;
      _notification = notification;
      _ignoringBattery = ignoringBattery;
      _loadingStatus = false;
    });
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _permissionLabel(LocationPermission? permission) {
    switch (permission) {
      case LocationPermission.always:
        return 'Selalu — boleh di latar belakang';
      case LocationPermission.whileInUse:
        return 'Hanya saat aplikasi dibuka';
      case LocationPermission.denied:
        return 'Belum diizinkan';
      case LocationPermission.deniedForever:
        return 'Ditolak permanen';
      case LocationPermission.unableToDetermine:
      case null:
        return 'Tidak diketahui';
    }
  }

  String _notificationLabel(NotificationPermission? permission) {
    switch (permission) {
      case NotificationPermission.granted:
        return 'Diizinkan';
      case NotificationPermission.denied:
        return 'Belum diizinkan';
      case NotificationPermission.permanently_denied:
        return 'Ditolak permanen';
      case null:
        return 'Tidak diketahui';
    }
  }

  Future<void> _requestBatteryExemption() async {
    await _sharing.requestBatteryExemption();
    if (mounted) await _refreshStatus();
  }

  // ---------------------------------------------------------------------------
  // Aksi berisiko
  // ---------------------------------------------------------------------------

  Future<void> _confirmSignOut() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        icon: const Icon(Icons.logout_rounded),
        title: const Text('Keluar dari akun?'),
        content: const Text(
          'Berbagi lokasi di HP ini akan dihentikan. Kamu bisa masuk kembali kapan saja; '
          'pasanganmu tetap terhubung sampai salah satu dari kalian mengakhiri pasangan.',
        ),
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
    if (ok != true || !mounted) return;

    final NavigatorState navigator = Navigator.of(context);
    setState(() => _busyAction = 'signOut');
    try {
      await _sharing.shutdownAndStop();
      await _auth.signOut();
      if (!mounted) return;
      // Kembali ke route pertama; AuthGate sudah berganti ke layar masuk.
      navigator.popUntil((Route<dynamic> route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyAction = null);
      _showSnack('Gagal keluar. ${AuthService.errorMessage(e)}');
    }
  }

  Future<void> _confirmUnpair() async {
    final String partnerName = widget.couple.nameOf(
      widget.couple.partnerOf(widget.user.uid),
    );
    final ColorScheme scheme = Theme.of(context).colorScheme;

    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        icon: Icon(Icons.heart_broken_rounded, color: scheme.error),
        title: Text('Akhiri pasangan dengan $partnerName?'),
        content: Text(
          'Kalian berdua akan berhenti berbagi lokasi dan tidak bisa lagi saling melihat lokasi maupun riwayat. '
          '$partnerName akan melihat pemberitahuan bahwa kamu mengakhiri pasangan ini. '
          'Tindakan ini tidak bisa dibatalkan.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Akhiri Pasangan'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final NavigatorState navigator = Navigator.of(context);
    setState(() => _busyAction = 'unpair');
    try {
      // Hentikan berbagi di HP ini lebih dulu agar tidak ada pembaruan
      // lokasi setelah akses pasangan dicabut.
      await _sharing.shutdownAndStop();
      await _couples.leaveCouple(
        uid: widget.user.uid,
        coupleId: widget.couple.id,
      );
      if (!mounted) return;
      navigator.popUntil((Route<dynamic> route) => route.isFirst);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyAction = null);
      _showSnack(
        'Gagal mengakhiri pasangan. Periksa koneksi internet lalu coba lagi.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final bool busy = _busyAction != null;
    final String partnerUid = widget.couple.partnerOf(widget.user.uid);
    final String partnerName = widget.couple.nameOf(partnerUid);
    final DateTime? since = widget.couple.createdAt;

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: <Widget>[
            _buildAccountCard(theme),
            const SizedBox(height: 14),
            _SectionCard(
              title: 'Pasangan',
              icon: Icons.favorite_rounded,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: scheme.tertiaryContainer,
                      child: Text(
                        _initial(partnerName),
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onTertiaryContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            partnerName,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (since != null)
                            Text(
                              'Terhubung sejak ${formatDate(since)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const InfoBox(
                  text: 'Setiap dari kalian bisa menjeda berbagi kapan saja. Saat dijeda, pasangan hanya melihat status "sedang tidak membagikan lokasi" — bukan alarm.',
                  icon: Icons.pause_circle_outline_rounded,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildDeviceCard(theme),
            const SizedBox(height: 14),
            _buildPrinciplesCard(theme),
            const SizedBox(height: 22),
            OutlinedButton.icon(
              onPressed: busy ? null : _confirmSignOut,
              icon: _busyAction == 'signOut'
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  : const Icon(Icons.logout_rounded),
              label: const Text('Keluar akun'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
              ),
              onPressed: busy ? null : _confirmUnpair,
              icon: _busyAction == 'unpair'
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  : const Icon(Icons.heart_broken_rounded),
              label: const Text('Akhiri pasangan'),
            ),
            const SizedBox(height: 12),
            Text(
              'Setelah pasangan diakhiri, kalian perlu membuat atau memasukkan kode undangan baru untuk terhubung lagi.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _initial(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return '?';
    return trimmed.characters.first.toUpperCase();
  }

  Widget _buildAccountCard(ThemeData theme) {
    final ColorScheme scheme = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 26,
              backgroundColor: scheme.primaryContainer,
              child: Text(
                _initial(widget.userName),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.onPrimaryContainer,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    widget.userName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.user.email ?? '-',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeviceCard(ThemeData theme) {
    final bool android = _android;
    final bool permissionOk = _permission == LocationPermission.always;
    final bool notificationOk = _notification == NotificationPermission.granted;

    return _SectionCard(
      title: 'Izin & status perangkat',
      icon: Icons.phonelink_lock_rounded,
      trailing: _loadingStatus
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : IconButton(
              tooltip: 'Muat ulang status',
              visualDensity: VisualDensity.compact,
              onPressed: _refreshStatus,
              icon: const Icon(Icons.refresh_rounded, size: 20),
            ),
      children: <Widget>[
        _StatusRow(
          icon: Icons.location_on_outlined,
          label: 'Izin lokasi',
          value: _permissionLabel(_permission),
          valueColor: permissionOk ? _okColor : _warnColor,
        ),
        _StatusRow(
          icon: Icons.my_location_rounded,
          label: 'Layanan lokasi (GPS)',
          value: _locationServiceOn ? 'Aktif' : 'Mati',
          valueColor: _locationServiceOn ? _okColor : _warnColor,
        ),
        if (android) ...<Widget>[
          _StatusRow(
            icon: Icons.notifications_active_outlined,
            label: 'Notifikasi permanen',
            value: _notificationLabel(_notification),
            valueColor: notificationOk ? _okColor : _warnColor,
          ),
          _StatusRow(
            icon: Icons.battery_saver_rounded,
            label: 'Optimasi baterai',
            value: _ignoringBattery == true
                ? 'Tanpa optimasi (disarankan)'
                : _ignoringBattery == false
                ? 'Masih dioptimasi sistem'
                : 'Tidak diketahui',
            valueColor: _ignoringBattery == true ? _okColor : _warnColor,
          ),
        ],
        if (_permission != null && !permissionOk)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: InfoBox(
              icon: Icons.info_outline_rounded,
              text: android
                  ? 'Agar berbagi tetap berjalan saat layar terkunci atau aplikasi di latar belakang, atur izin lokasi menjadi "Izinkan sepanjang waktu" lewat Pengaturan aplikasi.'
                  : 'Agar berbagi tetap berjalan saat aplikasi di latar belakang, atur izin lokasi menjadi "Selalu" lewat Pengaturan aplikasi (Lokasi > Selalu).',
            ),
          ),
        if (android && !_locationServiceOn)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: InfoBox(
              icon: Icons.location_disabled_rounded,
              text: 'Layanan lokasi sedang mati. Nyalakan GPS/lokasi agar berbagi bisa berjalan.',
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: <Widget>[
            OutlinedButton.icon(
              onPressed: _sharing.openAppSettings,
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('Pengaturan Aplikasi'),
            ),
            OutlinedButton.icon(
              onPressed: _sharing.openLocationSettings,
              icon: const Icon(Icons.location_searching_rounded, size: 18),
              label: const Text('Pengaturan Lokasi'),
            ),
            if (android && _ignoringBattery == false)
              OutlinedButton.icon(
                onPressed: _requestBatteryExemption,
                icon: const Icon(Icons.battery_charging_full_rounded, size: 18),
                label: const Text('Izinkan latar belakang'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildPrinciplesCard(ThemeData theme) {
    final bool android = _android;
    return _SectionCard(
      title: 'Prinsip berbagi lokasi',
      icon: Icons.verified_user_outlined,
      children: <Widget>[
        _PrincipleRow(
          icon: Icons.visibility_outlined,
          title: 'Transparan, tanpa penyembunyian',
          text: android
              ? 'Selama berbagi aktif, selalu ada notifikasi permanen "Lokasi sedang dibagikan" yang menyebut ke siapa lokasi dibagikan.'
              : 'Selama berbagi aktif, iOS menampilkan indikator lokasi di status bar. Tidak ada mode tersembunyi.',
        ),
        _PrincipleRow(
          icon: Icons.pause_circle_outline_rounded,
          title: 'Jeda dari siapa pun',
          text: 'Kalau kamu menjeda, berbagi tetap berhenti sampai kamu menyalakannya lagi — tidak ada penyalakan ulang paksa, termasuk setelah HP dinyalakan ulang.',
        ),
        _PrincipleRow(
          icon: Icons.restart_alt_rounded,
          title: 'Lanjut setelah HP menyala ulang',
          text: 'Berbagi dilanjutkan otomatis setelah reboot hanya bila sebelumnya memang sedang aktif.',
        ),
        if (android)
          const _PrincipleRow(
            icon: Icons.battery_alert_rounded,
            title: 'Batasan Android',
            text: 'Beberapa produsen HP menghentikan layanan latar belakang secara agresif. Izinkan berjalan tanpa optimasi baterai agar berbagi lebih andal.',
          )
        else
          const _PrincipleRow(
            icon: Icons.phone_iphone_rounded,
            title: 'Batasan iOS',
            text: 'Jika aplikasi ditutup paksa dari pemilih aplikasi (swipe ke atas), iOS menghentikan pembaruan lokasi sampai aplikasi dibuka lagi.',
          ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.children,
    this.trailing,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: valueColor ?? scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PrincipleRow extends StatelessWidget {
  const _PrincipleRow({
    required this.icon,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: scheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
