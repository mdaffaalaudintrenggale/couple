import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../core/utils.dart';
import '../models/couple.dart';
import '../models/member_location.dart';
import '../services/location_sharing_controller.dart';
import '../widgets/app_widgets.dart';
import 'history_screen.dart';
import 'settings_screen.dart';

/// Layar utama: peta lokasi dua arah + panel status & sakelar berbagi.
class MainScreen extends StatefulWidget {
  const MainScreen({
    super.key,
    required this.user,
    required this.couple,
    required this.userName,
    required this.autoResume,
  });

  final User user;
  final Couple couple;
  final String userName;

  /// Nilai `users/{uid}.sharing` saat layar dibuka: `true` berarti pengguna
  /// memang sedang berbagi sebelum aplikasi ditutup / HP di-restart.
  final bool autoResume;

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  final LocationSharingController _sharing = LocationSharingController.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  late final String _partnerUid = widget.couple.partnerOf(widget.user.uid);
  late final String _partnerName = widget.couple.nameOf(_partnerUid);
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _locationsStream;

  /// `true` setelah pengguna diminta memberi izin "Selalu" lewat Pengaturan.
  bool _pendingEnable = false;

  /// `false` bila aplikasi belum dikecualikan dari optimasi baterai Android.
  /// Default `true` agar peringatan tidak berkedip sebelum status terbaca.
  bool _ignoringBattery = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshBatteryStatus());
    _locationsStream = _db
        .collection('couples')
        .doc(widget.couple.id)
        .collection('locations')
        .snapshots();
    unawaited(
      _sharing.attach(
        uid: widget.user.uid,
        coupleId: widget.couple.id,
        name: widget.userName,
        partnerName: _partnerName,
        autoResume: widget.autoResume,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Berbagi yang sedang aktif sengaja TIDAK dihentikan di sini.
    _sharing.detach();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_refreshBatteryStatus());
    // Pulihkan layanan yang sempat dimatikan sistem, hanya bila pengguna
    // belum menjeda berbagi.
    unawaited(_sharing.healOnResume());
    if (_pendingEnable && !_sharing.sharing && !_sharing.busy) {
      unawaited(_attemptEnable(openSettingsOnBackground: false));
    }
  }

  Future<void> _refreshBatteryStatus() async {
    if (!Platform.isAndroid) return;
    final bool ignoring = await _sharing.isIgnoringBatteryOptimizations();
    if (!mounted || ignoring == _ignoringBattery) return;
    setState(() => _ignoringBattery = ignoring);
  }

  Future<void> _allowBatteryExemption() async {
    await _sharing.requestBatteryExemption();
    await _refreshBatteryStatus();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------------
  // Alur sakelar berbagi
  // ---------------------------------------------------------------------------

  Future<void> _onToggle(bool value) async {
    if (value) {
      final bool? agreed = await _showEnableDialog();
      if (agreed != true) return;
      await _attemptEnable(openSettingsOnBackground: true);
    } else {
      await _sharing.disable();
      if (!mounted) return;
      _showSnack(
        'Berbagi lokasi dijeda. $_partnerName melihat status "sedang tidak membagikan lokasi".',
      );
    }
  }

  Future<void> _attemptEnable({required bool openSettingsOnBackground}) async {
    final EnableOutcome outcome = await _sharing.enable();
    if (!mounted) return;

    if (outcome == EnableOutcome.started) {
      _pendingEnable = false;
      _showSnack('Lokasi kamu sedang dibagikan ke $_partnerName.');
      await _maybeAskBatteryExemption();
    } else if (outcome == EnableOutcome.backgroundPermissionNeeded) {
      _pendingEnable = true;
      if (openSettingsOnBackground) {
        await _showBackgroundPermissionHelp();
      }
    } else if (outcome == EnableOutcome.locationServiceDisabled) {
      _pendingEnable = false;
      await _showLocationServiceHelp();
    } else if (outcome == EnableOutcome.permissionDenied ||
        outcome == EnableOutcome.permissionDeniedForever ||
        outcome == EnableOutcome.notificationDenied) {
      _pendingEnable = false;
      await _showPermissionHelp();
    } else {
      _pendingEnable = false;
      _showSnack(_sharing.message ?? 'Gagal memulai berbagi lokasi.');
    }
  }

  Future<void> _maybeAskBatteryExemption() async {
    if (!Platform.isAndroid) return;
    if (await _sharing.isIgnoringBatteryOptimizations()) return;
    if (!mounted) return;
    final bool? allow = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        icon: const Icon(Icons.battery_saver_rounded),
        title: const Text('Agar berbagi tidak dihentikan sistem'),
        content: const Text(
          'Android bisa menghentikan layanan lokasi saat layar mati atau aplikasi lama tidak dibuka. '
          'Izinkan Couple Locator berjalan di latar belakang tanpa optimasi baterai agar berbagi tetap berjalan.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Tidak sekarang'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Izinkan'),
          ),
        ],
      ),
    );
    if (allow == true) await _sharing.requestBatteryExemption();
    await _refreshBatteryStatus();
  }

  Future<bool?> _showEnableDialog() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        icon: Icon(Icons.share_location_rounded, color: scheme.primary),
        title: const Text('Aktifkan berbagi lokasi?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _DialogBullet(
                text:
                    'Lokasi kamu dibagikan ke $_partnerName selama sakelar aktif — juga saat aplikasi ditutup atau HP di-restart.',
              ),
              const SizedBox(height: 10),
              const _DialogBullet(
                text: 'Selama berbagi aktif, selalu ada notifikasi permanen di HP kamu (Android) atau indikator lokasi (iOS). Tidak ada mode tersembunyi.',
              ),
              const SizedBox(height: 10),
              _DialogBullet(
                text:
                    'Kamu bisa menjeda kapan saja. $_partnerName hanya melihat status "sedang tidak membagikan lokasi", bukan alarm.',
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Aktifkan'),
          ),
        ],
      ),
    );
  }

  Future<void> _showBackgroundPermissionHelp() async {
    final bool android = Platform.isAndroid;
    final bool? open = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        icon: const Icon(Icons.location_on_outlined),
        title: const Text('Izin lokasi "Selalu" diperlukan'),
        content: SingleChildScrollView(
          child: Text(
            'Supaya lokasi tetap dibagikan saat layar terkunci atau aplikasi di latar belakang, buka Pengaturan lalu pilih:\n\n'
            'Lokasi → ${android ? '"Izinkan sepanjang waktu"' : '"Selalu"'}\n\n'
            'Setelah kembali ke aplikasi, berbagi dilanjutkan otomatis.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
    if (open == true) await _sharing.openAppSettings();
  }

  Future<void> _showLocationServiceHelp() async {
    final bool? open = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        icon: const Icon(Icons.location_disabled_rounded),
        title: const Text('Lokasi HP sedang mati'),
        content: const Text(
          'Nyalakan GPS/lokasi di HP kamu, lalu coba aktifkan berbagi lagi. '
          'Berbagi tidak bisa berjalan tanpa layanan lokasi.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka Pengaturan Lokasi'),
          ),
        ],
      ),
    );
    if (open == true) await _sharing.openLocationSettings();
  }

  Future<void> _showPermissionHelp() async {
    final String? message = _sharing.message;
    final bool? open = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        icon: const Icon(Icons.app_settings_alt_rounded),
        title: const Text('Izin diperlukan'),
        content: SingleChildScrollView(
          child: Text(
            message ??
                'Buka Pengaturan aplikasi untuk memberi izin yang diperlukan.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Nanti'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
    if (open == true) await _sharing.openAppSettings();
  }

  // ---------------------------------------------------------------------------
  // Navigasi
  // ---------------------------------------------------------------------------

  void _openHistory() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HistoryScreen(
          couple: widget.couple,
          myUid: widget.user.uid,
          partnerName: _partnerName,
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          user: widget.user,
          couple: widget.couple,
          userName: widget.userName,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Berbagi Lokasi',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'dengan $_partnerName',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Riwayat perjalanan',
            onPressed: _openHistory,
            icon: const Icon(Icons.timeline_rounded),
          ),
          IconButton(
            tooltip: 'Pengaturan',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _locationsStream,
        builder:
            (
              BuildContext context,
              AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
            ) {
              final Map<String, MemberLocation> locations =
                  <String, MemberLocation>{};
              for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
                  in snapshot.data?.docs ??
                      const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {
                final Map<String, dynamic> data = doc.data();
                locations[doc.id] = MemberLocation.fromMap(doc.id, data);
              }
              final MemberLocation? me = locations[widget.user.uid];
              final MemberLocation? partner = locations[_partnerUid];

              return Column(
                children: <Widget>[
                  Expanded(
                    child: Stack(
                      children: <Widget>[
                        Positioned.fill(
                          child: _LiveMap(
                            me: me,
                            partner: partner,
                            partnerName: _partnerName,
                          ),
                        ),
                        if (snapshot.hasError)
                          Positioned(
                            left: 12,
                            right: 12,
                            top: 8,
                            child: InfoBox(
                              text: 'Gagal memuat lokasi terbaru. Periksa koneksi internet.',
                              icon: Icons.cloud_off_rounded,
                              backgroundColor: theme.colorScheme.errorContainer
                                  .withValues(alpha: 0.9),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _buildPanel(theme, me, partner),
                ],
              );
            },
      ),
    );
  }

  Widget _buildPanel(
    ThemeData theme,
    MemberLocation? me,
    MemberLocation? partner,
  ) {
    final ColorScheme scheme = theme.colorScheme;
    final bool partnerSharing = partner?.sharing ?? false;
    final DateTime? partnerUpdated = partner?.updatedAt;

    final String statusLine;
    if (partner == null) {
      statusLine = 'Belum ada data lokasi';
    } else if (partnerSharing && partner.hasPosition) {
      statusLine =
          'Sedang membagikan lokasi · ${formatRelative(partnerUpdated)}';
    } else if (partnerSharing) {
      statusLine = 'Berbagi aktif · menunggu titik lokasi pertama';
    } else if (partner.hasPosition) {
      statusLine =
          'Sedang tidak membagikan lokasi · terakhir terlihat ${formatRelative(partnerUpdated)}';
    } else {
      statusLine = 'Sedang tidak membagikan lokasi';
    }

    double? distanceMeters;
    if (me?.hasPosition == true && partner?.hasPosition == true) {
      distanceMeters = Geolocator.distanceBetween(
        me!.lat!,
        me.lng!,
        partner!.lat!,
        partner.lng!,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: AnimatedBuilder(
            animation: _sharing,
            builder: (BuildContext context, Widget? _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      StatusDot(active: partnerSharing),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              _partnerName,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              statusLine,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (distanceMeters != null) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer.withValues(
                              alpha: 0.6,
                            ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '± ${formatDistance(distanceMeters)}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (partner != null && !partnerSharing)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: InfoBox(
                        text:
                            '$_partnerName sedang menjeda berbagi lokasi. Kamu tetap bisa membagikan lokasimu atau menjeda dari sisimu.',
                        icon: Icons.pause_circle_outline_rounded,
                      ),
                    ),
                  const SizedBox(height: 14),
                  Divider(color: scheme.outlineVariant.withValues(alpha: 0.5)),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color:
                              (_sharing.sharing
                                      ? scheme.primary
                                      : scheme.outlineVariant)
                                  .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.share_location_rounded,
                          color: _sharing.sharing
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Bagikan lokasi saya',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _sharing.sharing
                                  ? 'Aktif — $_partnerName melihat lokasi kamu'
                                  : 'Nonaktif — $_partnerName tidak melihat lokasi kamu',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_sharing.busy)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          ),
                        )
                      else
                        Switch.adaptive(
                          value: _sharing.sharing,
                          onChanged: _onToggle,
                        ),
                    ],
                  ),
                  if (_sharing.message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: InfoBox(
                        text: _sharing.message!,
                        icon: Icons.info_outline_rounded,
                        actionLabel: _sharing.needsBackgroundPermission
                            ? 'Cara memberi izin "Selalu"'
                            : 'Buka Pengaturan Aplikasi',
                        onAction: _sharing.needsBackgroundPermission
                            ? _showBackgroundPermissionHelp
                            : () => _sharing.openAppSettings(),
                      ),
                    ),
                  if (Platform.isAndroid &&
                      _sharing.sharing &&
                      !_ignoringBattery)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: InfoBox(
                        text: 'Agar berbagi tidak dihentikan sistem saat layar mati atau cache dibersihkan, izinkan Couple Locator berjalan tanpa optimasi baterai.',
                        icon: Icons.battery_saver_rounded,
                        actionLabel: 'Izinkan',
                        onAction: _allowBatteryExemption,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DialogBullet extends StatelessWidget {
  const _DialogBullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 7, right: 10),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
        ),
      ],
    );
  }
}

/// Peta langsung: marker "Kamu" dan pasangan, plus tombol untuk menampilkan keduanya.
class _LiveMap extends StatefulWidget {
  const _LiveMap({
    required this.me,
    required this.partner,
    required this.partnerName,
  });

  final MemberLocation? me;
  final MemberLocation? partner;
  final String partnerName;

  @override
  State<_LiveMap> createState() => _LiveMapState();
}

class _LiveMapState extends State<_LiveMap> {
  final MapController _controller = MapController();
  late bool _centeredOnPartner;

  @override
  void initState() {
    super.initState();
    _centeredOnPartner = widget.partner?.hasPosition == true;
  }

  @override
  void didUpdateWidget(covariant _LiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Saat titik pasangan pertama kali muncul, arahkan peta ke sana.
    if (!_centeredOnPartner && widget.partner?.hasPosition == true) {
      _centeredOnPartner = true;
      final MemberLocation partner = widget.partner!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _controller.move(LatLng(partner.lat!, partner.lng!), 15);
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<LatLng> _allPoints() {
    final List<LatLng> points = <LatLng>[];
    if (widget.partner?.hasPosition == true) {
      points.add(LatLng(widget.partner!.lat!, widget.partner!.lng!));
    }
    if (widget.me?.hasPosition == true) {
      points.add(LatLng(widget.me!.lat!, widget.me!.lng!));
    }
    return points;
  }

  void _fitAll() {
    final List<LatLng> points = _allPoints();
    if (points.isEmpty) return;
    if (points.length == 1) {
      _controller.move(points.first, 15);
      return;
    }
    _controller.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: const EdgeInsets.all(64),
        maxZoom: 16,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<LatLng> points = _allPoints();

    if (points.isEmpty) {
      return Container(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.map_outlined, size: 56, color: scheme.outline),
            const SizedBox(height: 12),
            Text(
              'Belum ada titik lokasi',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Aktifkan "Bagikan lokasi saya" di panel bawah, atau tunggu ${widget.partnerName} membagikan lokasinya.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      );
    }

    final LatLng initial = _centeredOnPartner
        ? LatLng(widget.partner!.lat!, widget.partner!.lng!)
        : (widget.me?.hasPosition == true
              ? LatLng(widget.me!.lat!, widget.me!.lng!)
              : points.first);

    return Stack(
      children: <Widget>[
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: initial,
            initialZoom: 14,
            minZoom: 3,
            maxZoom: 19,
          ),
          children: <Widget>[
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'id.couplelocator.couple_locator',
            ),
            MarkerLayer(
              markers: <Marker>[
                if (widget.partner?.hasPosition == true)
                  Marker(
                    point: LatLng(widget.partner!.lat!, widget.partner!.lng!),
                    width: 46,
                    height: 46,
                    child: MapPin(
                      icon: Icons.favorite_rounded,
                      color: scheme.tertiary,
                      size: 46,
                    ),
                  ),
                if (widget.me?.hasPosition == true)
                  Marker(
                    point: LatLng(widget.me!.lat!, widget.me!.lng!),
                    width: 42,
                    height: 42,
                    child: MapPin(
                      icon: Icons.person_rounded,
                      color: scheme.primary,
                      size: 42,
                    ),
                  ),
              ],
            ),
            SimpleAttributionLayer.singleLink(
              text: '© OpenStreetMap contributors',
              alignment: Alignment.bottomLeft,
            ),
          ],
        ),
        Positioned(
          right: 12,
          bottom: 14,
          child: FloatingActionButton.small(
            heroTag: 'fit-locations',
            tooltip: 'Tampilkan kedua lokasi',
            onPressed: _fitAll,
            child: const Icon(Icons.center_focus_strong_rounded),
          ),
        ),
      ],
    );
  }
}
