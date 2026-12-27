import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../core/utils.dart';
import '../models/couple.dart';
import '../widgets/app_widgets.dart';

/// Riwayat perjalanan dua arah.
///
/// Dua tab: riwayat pasangan dan riwayat diri sendiri. Setiap tab menampilkan
/// peta rute (garis + penanda awal/akhir) dan daftar titik terbaru lebih dulu.
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    super.key,
    required this.couple,
    required this.myUid,
    required this.partnerName,
  });

  final Couple couple;
  final String myUid;
  final String partnerName;

  @override
  Widget build(BuildContext context) {
    final String partnerUid = couple.partnerOf(myUid);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Riwayat Perjalanan'),
          bottom: TabBar(
            tabs: <Widget>[
              Tab(text: partnerName),
              const Tab(text: 'Saya'),
            ],
          ),
        ),
        body: TabBarView(
          children: <Widget>[
            _HistoryTab(
              key: ValueKey<String>('history-$partnerUid'),
              coupleId: couple.id,
              uid: partnerUid,
              name: partnerName,
              isSelf: false,
            ),
            _HistoryTab(
              key: ValueKey<String>('history-$myUid'),
              coupleId: couple.id,
              uid: myUid,
              name: 'Saya',
              isSelf: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTab extends StatefulWidget {
  const _HistoryTab({
    super.key,
    required this.coupleId,
    required this.uid,
    required this.name,
    required this.isSelf,
  });

  final String coupleId;
  final String uid;
  final String name;
  final bool isSelf;

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  /// Jumlah titik terbaru yang dimuat per orang.
  static const int _maxPoints = 200;

  late Stream<QuerySnapshot<Map<String, dynamic>>> _stream;

  @override
  void initState() {
    super.initState();
    _stream = _createStream();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _createStream() {
    return FirebaseFirestore.instance
        .collection('couples')
        .doc(widget.coupleId)
        .collection('history')
        .doc(widget.uid)
        .collection('points')
        .orderBy('ts', descending: true)
        .limit(_maxPoints)
        .snapshots();
  }

  void _retry() {
    setState(() {
      _stream = _createStream();
    });
  }

  List<_HistoryPoint> _parse(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final List<_HistoryPoint> points = <_HistoryPoint>[];
    for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
        in snapshot.docs) {
      final Map<String, dynamic> data = doc.data();
      final double? lat = (data['lat'] as num?)?.toDouble();
      final double? lng = (data['lng'] as num?)?.toDouble();
      final Object? rawTs = data['ts'];
      if (lat == null || lng == null || rawTs is! Timestamp) continue;
      points.add(
        _HistoryPoint(
          ts: rawTs.toDate(),
          lat: lat,
          lng: lng,
          accuracy: (data['accuracy'] as num?)?.toDouble(),
        ),
      );
    }
    return points;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder:
          (
            BuildContext context,
            AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snapshot,
          ) {
            if (snapshot.hasError && !snapshot.hasData) {
              return MessageView(
                icon: Icons.cloud_off_rounded,
                title: 'Gagal memuat riwayat',
                message: 'Periksa koneksi internet kamu. Riwayat hanya bisa dibaca selama kalian masih terhubung sebagai pasangan.',
                actionLabel: 'Coba Lagi',
                onAction: _retry,
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final List<_HistoryPoint> points = _parse(snapshot.data!);
            if (points.isEmpty) {
              return MessageView(
                icon: Icons.route_outlined,
                title: 'Belum ada riwayat perjalanan',
                message: widget.isSelf
                    ? 'Titik riwayat akan muncul di sini setelah kamu mengaktifkan berbagi lokasi dan mulai bergerak.'
                    : 'Titik riwayat akan muncul di sini setelah ${widget.name} mengaktifkan berbagi lokasi dan mulai bergerak.',
              );
            }

            // Stream diurutkan dari terbaru; peta butuh urutan terlama -> terbaru.
            final List<_HistoryPoint> chronological = points.reversed.toList(
              growable: false,
            );

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: <Widget>[
                if (snapshot.hasError)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InfoBox(
                      text: 'Koneksi terputus. Menampilkan data terakhir yang tersimpan.',
                      icon: Icons.cloud_off_rounded,
                      iconColor: scheme.error,
                    ),
                  ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox(
                    height: 250,
                    child: _HistoryMap(
                      points: chronological,
                      color: scheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                InfoBox(
                  text:
                      'Riwayat mencatat titik setiap ≥30 detik saat berpindah ≥25 meter, atau setiap 5 menit saat diam. '
                      'Menampilkan hingga $_maxPoints titik terbaru. Titik hanya bisa dibaca selama kalian masih terhubung.',
                  icon: Icons.timeline_rounded,
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: <Widget>[
                        for (int i = 0; i < points.length; i++) ...<Widget>[
                          if (i > 0) const Divider(height: 1, indent: 62),
                          _HistoryTile(point: points[i], isLatest: i == 0),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.point, required this.isLatest});

  final _HistoryPoint point;
  final bool isLatest;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String accuracy = point.accuracy == null
        ? ''
        : ' · ±${formatDistance(point.accuracy!)}';
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: isLatest
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest,
        child: Icon(
          isLatest ? Icons.flag_rounded : Icons.place_outlined,
          size: 18,
          color: isLatest ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
      title: Text(
        formatDateTime(point.ts),
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        '${formatRelative(point.ts)} · ${point.lat.toStringAsFixed(5)}, '
        '${point.lng.toStringAsFixed(5)}$accuracy',
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _HistoryPoint {
  const _HistoryPoint({
    required this.ts,
    required this.lat,
    required this.lng,
    this.accuracy,
  });

  final DateTime ts;
  final double lat;
  final double lng;
  final double? accuracy;

  LatLng get latLng => LatLng(lat, lng);
}

/// Peta rute riwayat: garis perjalanan + penanda titik awal & akhir.
class _HistoryMap extends StatefulWidget {
  const _HistoryMap({required this.points, required this.color});

  /// Titik berurutan dari yang terlama ke yang terbaru.
  final List<_HistoryPoint> points;
  final Color color;

  @override
  State<_HistoryMap> createState() => _HistoryMapState();
}

class _HistoryMapState extends State<_HistoryMap> {
  final MapController _controller = MapController();
  bool _ready = false;
  int _fitSignature = -1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int get _signature {
    final List<_HistoryPoint> points = widget.points;
    if (points.isEmpty) return 0;
    return Object.hash(
      points.length,
      points.first.ts.millisecondsSinceEpoch,
      points.first.lat,
      points.first.lng,
      points.last.ts.millisecondsSinceEpoch,
      points.last.lat,
      points.last.lng,
    );
  }

  /// Menyesuaikan kamera agar seluruh rute terlihat (hanya bila data berubah).
  void _fitIfNeeded() {
    final List<_HistoryPoint> points = widget.points;
    if (!_ready || points.isEmpty) return;
    final int signature = _signature;
    if (signature == _fitSignature) return;
    _fitSignature = signature;
    try {
      if (points.length == 1) {
        _controller.move(points.first.latLng, 15);
        return;
      }
      _controller.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(
            points.map((_HistoryPoint p) => p.latLng).toList(growable: false),
          ),
          padding: const EdgeInsets.all(44),
          maxZoom: 16,
        ),
      );
    } catch (_) {
      // Peta belum siap sepenuhnya; percobaan berikutnya akan menyesuaikan lagi.
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<_HistoryPoint> points = widget.points;
    final _HistoryPoint first = points.first;
    final _HistoryPoint last = points.last;

    // Setelah frame selesai, coba sesuaikan kamera (mis. saat data baru tiba).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitIfNeeded();
    });

    return FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: last.latLng,
        initialZoom: 15,
        minZoom: 3,
        maxZoom: 19,
        onMapReady: () {
          _ready = true;
          _fitIfNeeded();
        },
      ),
      children: <Widget>[
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'id.couplelocator.couple_locator',
        ),
        if (points.length > 1)
          PolylineLayer<Object>(
            polylines: <Polyline<Object>>[
              Polyline<Object>(
                points: points
                    .map((_HistoryPoint p) => p.latLng)
                    .toList(growable: false),
                strokeWidth: 4,
                color: widget.color.withValues(alpha: 0.85),
                borderStrokeWidth: 1.5,
                borderColor: Colors.white.withValues(alpha: 0.9),
              ),
            ],
          ),
        MarkerLayer(
          markers: <Marker>[
            if (points.length > 1)
              Marker(
                point: first.latLng,
                width: 34,
                height: 34,
                child: const MapPin(
                  icon: Icons.flag_rounded,
                  color: Color(0xFF2E9E5B),
                  size: 34,
                ),
              ),
            Marker(
              point: last.latLng,
              width: 40,
              height: 40,
              child: MapPin(
                icon: Icons.place_rounded,
                color: widget.color,
                size: 40,
              ),
            ),
          ],
        ),
        SimpleAttributionLayer.singleLink(
          text: '© OpenStreetMap contributors',
          alignment: Alignment.bottomLeft,
        ),
      ],
    );
  }
}
