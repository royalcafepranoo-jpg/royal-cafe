import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/order_highlights.dart';
import '../../core/widgets/state_views.dart';
import '../../models/management_models.dart';
import '../orders/order_detail_screen.dart';
import '../orders/orders_controller.dart';

enum _DeliveryMapMode { markPlaces, setRestaurantPin }

/// Default fallback map center near Pranoo / Magga Morh, Doda when no coordinates are saved yet.
const _kDefaultMapCenter = LatLng(33.091231, 75.588394);

class _PendingMarkedPlace {
  _PendingMarkedPlace({
    required this.id,
    required this.point,
    required String initialName,
    this.checking = true,
  }) : nameCtrl = TextEditingController(text: initialName);

  final String id;
  final LatLng point;
  final TextEditingController nameCtrl;
  bool checking;
  RoadCorridorPreviewModel? preview;
  String? error;

  bool get isRoadConnected => !checking && error == null && (preview?.roadAvailable ?? false);
}

class _PlaceSearchHit {
  const _PlaceSearchHit({required this.label, required this.point});

  final String label;
  final LatLng point;
}

class DeliveryZonesScreen extends ConsumerStatefulWidget {
  const DeliveryZonesScreen({super.key});

  @override
  ConsumerState<DeliveryZonesScreen> createState() => _DeliveryZonesScreenState();
}

class _DeliveryZonesScreenState extends ConsumerState<DeliveryZonesScreen> {
  final MapController _mapCtrl = MapController();
  final _searchCtrl = TextEditingController();
  final _feeCtrl = TextEditingController(text: '40');
  final _minOrderCtrl = TextEditingController(text: '200');
  final _etaCtrl = TextEditingController(text: '35');

  RestaurantConfigModel? _restaurant;
  List<DeliveryZoneModel> _zones = const [];
  _DeliveryMapMode _mode = _DeliveryMapMode.markPlaces;
  bool _satelliteView = true;

  final List<_PendingMarkedPlace> _pendingPlaces = [];
  int _nextPlaceSeq = 1;

  List<_PlaceSearchHit> _searchResults = const [];
  bool _searching = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final p in _pendingPlaces) {
      p.nameCtrl.dispose();
    }
    _searchCtrl.dispose();
    _feeCtrl.dispose();
    _minOrderCtrl.dispose();
    _etaCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dio = ref.read(dioProvider);
      final res = await Future.wait([
        dio.get('/owner/restaurant'),
        dio.get('/owner/delivery-zones'),
      ]);
      if (!mounted) return;
      final rest = RestaurantConfigModel.fromJson(res[0].data as Map<String, dynamic>);
      final zones = (res[1].data as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(DeliveryZoneModel.fromJson)
          .toList();
      setState(() {
        _restaurant = rest;
        _zones = zones;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = extractApiError(e);
        _loading = false;
      });
    }
  }

  Future<void> _toggleDeliveryEnabled(bool val) async {
    try {
      await ref.read(dioProvider).patch('/owner/restaurant', data: {'delivery_enabled': val});
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _saveRestaurantLocation(LatLng point) async {
    setState(() => _saving = true);
    try {
      await ref.read(dioProvider).patch(
        '/owner/restaurant',
        data: {'latitude': point.latitude, 'longitude': point.longitude},
      );
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      _mapCtrl.move(point, 13.5);
      setState(() => _mode = _DeliveryMapMode.markPlaces);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Restaurant pin saved! Tap multiple places on roads to allow delivery.'),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _searchPlace() async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _searchResults = const [];
    });
    try {
      final center = _restaurantCenter();
      final d = 0.45;
      final resp = await Dio().get<List<dynamic>>(
        'https://nominatim.openstreetmap.org/search',
        queryParameters: {
          'q': query,
          'format': 'json',
          'limit': '5',
          'countrycodes': 'in',
          'viewbox': '${center.longitude - d},${center.latitude + d},${center.longitude + d},${center.latitude - d}',
        },
        options: Options(headers: {'User-Agent': 'RoyalCafeOwnerApp/1.0'}),
      );
      if (!mounted) return;
      final hits = <_PlaceSearchHit>[];
      for (final raw in resp.data ?? const []) {
        if (raw is Map<String, dynamic>) {
          final lat = double.tryParse('${raw['lat']}');
          final lon = double.tryParse('${raw['lon']}');
          final display = (raw['display_name'] as String?) ?? query;
          if (lat != null && lon != null) {
            final shortName = display.split(',').take(2).join(',').trim();
            hits.add(_PlaceSearchHit(label: shortName, point: LatLng(lat, lon)));
          }
        }
      }
      if (hits.isEmpty) {
        final geoResp = await Dio().get<Map<String, dynamic>>(
          'https://geocoding-api.open-meteo.com/v1/search',
          queryParameters: {
            'name': query,
            'count': '5',
            'language': 'en',
            'format': 'json',
          },
        );
        final results = geoResp.data?['results'] as List<dynamic>? ?? const [];
        for (final raw in results) {
          if (raw is Map<String, dynamic> && raw['country_code'] == 'IN') {
            final lat = (raw['latitude'] as num?)?.toDouble();
            final lon = (raw['longitude'] as num?)?.toDouble();
            final name = raw['name'] as String? ?? query;
            final district = raw['admin2'] as String?;
            if (lat != null && lon != null) {
              hits.add(
                _PlaceSearchHit(
                  label: district != null ? '$name, $district' : name,
                  point: LatLng(lat, lon),
                ),
              );
            }
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _searchResults = hits;
        _searching = false;
      });
      if (hits.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No matching place found. Tap directly on the map.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _searching = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Place search unavailable right now. Tap on the map instead.')),
      );
    }
  }

  Future<void> _addMarkedPlace(LatLng point, {String? suggestedName}) async {
    final seq = _nextPlaceSeq++;
    final pending = _PendingMarkedPlace(
      id: 'pending-$seq-${DateTime.now().microsecondsSinceEpoch}',
      point: point,
      initialName: suggestedName ?? 'Place $seq',
      checking: true,
    );
    setState(() {
      _pendingPlaces.add(pending);
      _searchResults = const [];
    });

    unawaited(_checkRoadForPending(pending));
    if (suggestedName == null) {
      unawaited(_fillPlaceNameFromReverseGeocode(pending));
    }
  }

  Future<void> _fillPlaceNameFromReverseGeocode(_PendingMarkedPlace pending) async {
    try {
      final resp = await Dio().get<Map<String, dynamic>>(
        'https://nominatim.openstreetmap.org/reverse',
        queryParameters: {
          'lat': pending.point.latitude.toString(),
          'lon': pending.point.longitude.toString(),
          'format': 'json',
        },
        options: Options(headers: {'User-Agent': 'RoyalCafeOwnerApp/1.0'}),
      );
      if (!mounted || !_pendingPlaces.contains(pending)) return;
      final data = resp.data;
      final addr = data?['address'] as Map<String, dynamic>?;
      final name = (addr?['hamlet'] ??
              addr?['village'] ??
              addr?['suburb'] ??
              addr?['road'] ??
              addr?['town'])
          ?.toString()
          .trim();
      if (name != null && name.isNotEmpty && pending.nameCtrl.text.startsWith('Place ')) {
        setState(() => pending.nameCtrl.text = name);
      }
    } catch (_) {
      // Optional enrichment only.
    }
  }

  Future<void> _checkRoadForPending(_PendingMarkedPlace pending) async {
    try {
      final resp = await ref.read(dioProvider).post(
        '/owner/delivery-zones/preview-road',
        data: {
          'target_latitude': pending.point.latitude,
          'target_longitude': pending.point.longitude,
          'corridor_radius_meters': 100,
        },
      );
      if (!mounted || !_pendingPlaces.contains(pending)) return;
      final preview = RoadCorridorPreviewModel.fromJson(resp.data as Map<String, dynamic>);
      setState(() {
        pending.preview = preview;
        pending.checking = false;
        pending.error = preview.roadAvailable
            ? null
            : (preview.reason ?? 'No drivable road connects from the restaurant to this place.');
      });
    } on DioException catch (e) {
      if (!mounted || !_pendingPlaces.contains(pending)) return;
      final code = e.response?.statusCode;
      setState(() {
        pending.checking = false;
        pending.error = (code == 404 || code == 405)
            ? 'Backend needs redeploy on Render before road connectivity checks can run.'
            : extractApiError(e);
      });
    } catch (e) {
      if (!mounted || !_pendingPlaces.contains(pending)) return;
      setState(() {
        pending.checking = false;
        pending.error = extractApiError(e);
      });
    }
  }

  void _removePendingPlace(_PendingMarkedPlace pending) {
    setState(() {
      _pendingPlaces.remove(pending);
      pending.nameCtrl.dispose();
    });
  }

  void _clearPendingPlaces() {
    setState(() {
      for (final p in _pendingPlaces) {
        p.nameCtrl.dispose();
      }
      _pendingPlaces.clear();
    });
  }

  Future<void> _saveConnectedPlaces() async {
    final ready = _pendingPlaces.where((p) => p.isRoadConnected).toList();
    if (ready.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mark at least one place that has an available road connection.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final dio = ref.read(dioProvider);
    final feePaise = ((double.tryParse(_feeCtrl.text.trim()) ?? 0) * 100).round();
    final minOrderPaise = ((double.tryParse(_minOrderCtrl.text.trim()) ?? 0) * 100).round();
    final fallbackEta = int.tryParse(_etaCtrl.text.trim());

    int savedCount = 0;
    String? firstError;

    for (final p in ready) {
      try {
        await dio.post(
          '/owner/delivery-zones/road-corridor',
          data: {
            'name': p.nameCtrl.text.trim().isEmpty ? 'Delivery Road Place' : p.nameCtrl.text.trim(),
            'target_latitude': p.point.latitude,
            'target_longitude': p.point.longitude,
            'corridor_radius_meters': 100,
            'delivery_fee_paise': feePaise,
            'min_order_paise': minOrderPaise,
            'estimated_delivery_minutes':
                p.preview?.estimatedTravelMinutes ?? fallbackEta ?? 35,
          },
        );
        savedCount++;
      } catch (e) {
        firstError ??= extractApiError(e);
      }
    }

    if (!mounted) return;
    setState(() => _saving = false);

    if (savedCount > 0) {
      _clearPendingPlaces();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved $savedCount road ${savedCount == 1 ? 'place' : 'places'} (covers road + 100m around road).',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    } else if (firstError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(firstError), backgroundColor: AppColors.danger),
      );
    }
  }

  Future<void> _toggleZoneActive(DeliveryZoneModel zone, bool active) async {
    try {
      await ref.read(dioProvider).patch(
        '/owner/delivery-zones/${zone.id}',
        data: {'is_active': active},
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _refreshZoneRoad(DeliveryZoneModel zone) async {
    try {
      final resp = await ref.read(dioProvider).post('/owner/delivery-zones/${zone.id}/refresh-road');
      final updated = DeliveryZoneModel.fromJson(resp.data as Map<String, dynamic>);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated.roadAvailable
                ? '${updated.name}: Road available (${_formatDistance(updated.roadDistanceMeters)})'
                : '${updated.name}: No road available — paused automatically',
          ),
          backgroundColor: updated.roadAvailable ? AppColors.success : AppColors.danger,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _deleteZone(DeliveryZoneModel zone) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete ${zone.name}?',
      message: 'Customers on this route will no longer be able to order delivery. '
          'This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed) return;
    try {
      await ref.read(dioProvider).delete('/owner/delivery-zones/${zone.id}');
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _showCoordinatesDialog() async {
    final rest = _restaurant;
    final ctrl = TextEditingController(
      text: (rest?.latitude != null && rest?.longitude != null)
          ? '${rest!.latitude!.toStringAsFixed(6)}, ${rest.longitude!.toStringAsFixed(6)}'
          : '',
    );
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurant Coordinates'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter latitude, longitude or paste a full Google Maps URL containing @lat,lng:',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Coordinates or Maps URL',
                hintText: '33.091231, 75.588394',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.trim().isEmpty) return;

    final parsed = _parseLatLngInput(raw.trim());
    if (parsed == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not read coordinates. Use "lat, lng" e.g. 33.091231, 75.588394'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
      return;
    }
    await _saveRestaurantLocation(parsed);
  }

  static LatLng? _parseLatLngInput(String input) {
    final atMatch = RegExp(r'@(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)').firstMatch(input);
    final pairMatch = atMatch ??
        RegExp(r'(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)').firstMatch(input);
    if (pairMatch == null) return null;
    final lat = double.tryParse(pairMatch.group(1)!);
    final lng = double.tryParse(pairMatch.group(2)!);
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return LatLng(lat, lng);
  }

  LatLng _restaurantCenter() => LatLng(
        _restaurant?.latitude ?? _kDefaultMapCenter.latitude,
        _restaurant?.longitude ?? _kDefaultMapCenter.longitude,
      );

  String _formatDistance(int? meters) {
    if (meters == null || meters <= 0) return 'Road checked';
    if (meters >= 1000) return '${(meters / 1000).toStringAsFixed(1)} km';
    return '$meters m';
  }

  String _tileUrl() {
    if (_restaurant?.mapProvider == 'mapbox' && (_restaurant?.mapPublicKey.isNotEmpty ?? false)) {
      return 'https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/256/{z}/{x}/{y}@2x?access_token=${_restaurant!.mapPublicKey}';
    }
    return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  }

  @override
  Widget build(BuildContext context) {
    final center = _restaurantCenter();
    final connectedCount = _pendingPlaces.where((p) => p.isRoadConnected).length;
    final deliveryOrders = ref
        .watch(ordersControllerProvider)
        .orders
        .where((o) => o.orderType == 'DELIVERY')
        .toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Delivery Areas'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Road Places Map'),
              Tab(text: 'Delivery Orders'),
            ],
          ),
        ),
        body: _loading
            ? const SkeletonList(itemCount: 2, itemHeight: 280, header: true)
            : _error != null
                ? ErrorView(message: _error!, onRetry: _load)
                : TabBarView(
                    children: [
                      ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Card(
                            child: SwitchListTile(
                              title: const Text('Enable Home Delivery',
                                  style: TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: const Text('Master toggle for customer delivery orders'),
                              value: _restaurant?.deliveryEnabled ?? true,
                              onChanged: _toggleDeliveryEnabled,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(Icons.store_mall_directory_rounded,
                                        color: AppColors.info),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Restaurant Base Location',
                                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                        ),
                                        Text(
                                          '${center.latitude.toStringAsFixed(5)}, ${center.longitude.toStringAsFixed(5)}',
                                          style: const TextStyle(
                                              fontSize: 12, color: AppColors.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _saving ? null : _showCoordinatesDialog,
                                    child: const Text('Edit Coords'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SegmentedButton<_DeliveryMapMode>(
                            segments: const [
                              ButtonSegment(
                                value: _DeliveryMapMode.markPlaces,
                                icon: Icon(Icons.add_location_alt_outlined, size: 16),
                                label: Text('Mark Road Places'),
                              ),
                              ButtonSegment(
                                value: _DeliveryMapMode.setRestaurantPin,
                                icon: Icon(Icons.my_location_rounded, size: 16),
                                label: Text('Move Shop Pin'),
                              ),
                            ],
                            selected: {_mode},
                            onSelectionChanged: (sel) {
                              setState(() => _mode = sel.first);
                            },
                          ),
                          if (_mode == _DeliveryMapMode.markPlaces) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _searchCtrl,
                                    onSubmitted: (_) => _searchPlace(),
                                    decoration: const InputDecoration(
                                      hintText: 'Search village / road / landmark (e.g. Malnai)',
                                      prefixIcon: Icon(Icons.search, size: 20),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 48),
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                  ),
                                  onPressed: _searching ? null : _searchPlace,
                                  child: _searching
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2, color: Colors.white),
                                        )
                                      : const Text('Find'),
                                ),
                              ],
                            ),
                            if (_searchResults.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Card(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final hit in _searchResults)
                                      ListTile(
                                        dense: true,
                                        leading: const Icon(Icons.place_outlined,
                                            color: AppColors.info, size: 18),
                                        title: Text(hit.label,
                                            style: const TextStyle(fontSize: 13)),
                                        trailing: const Text('Add Place',
                                            style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.info)),
                                        onTap: () {
                                          _mapCtrl.move(hit.point, 13.5);
                                          _addMarkedPlace(hit.point, suggestedName: hit.label);
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              height: 310,
                              child: Stack(
                                children: [
                                  FlutterMap(
                                    mapController: _mapCtrl,
                                    options: MapOptions(
                                      initialCenter: center,
                                      initialZoom: 14,
                                      onTap: (_, latLng) {
                                        if (_mode == _DeliveryMapMode.markPlaces) {
                                          _addMarkedPlace(latLng);
                                        } else {
                                          _saveRestaurantLocation(latLng);
                                        }
                                      },
                                    ),
                                    children: [
                                      if (_satelliteView) ...[
                                        TileLayer(
                                          key: const ValueKey('zones-sat'),
                                          urlTemplate: kSatelliteTileUrl,
                                          userAgentPackageName: 'com.royalcafepranoo',
                                        ),
                                        TileLayer(
                                          key: const ValueKey('zones-labels'),
                                          urlTemplate: kSatelliteLabelsUrl,
                                          userAgentPackageName: 'com.royalcafepranoo',
                                        ),
                                      ] else
                                        TileLayer(
                                          key: const ValueKey('zones-street'),
                                          urlTemplate: _tileUrl(),
                                          userAgentPackageName: 'com.royalcafepranoo',
                                        ),
                                  PolygonLayer(
                                    polygons: [
                                      ..._zones.where((z) => z.vertices.length >= 3).map((z) {
                                        final color = !z.roadAvailable
                                            ? AppColors.danger
                                            : !z.isActive
                                                ? AppColors.muted
                                                : AppColors.success;
                                        return Polygon(
                                          points: z.vertices,
                                          color: color.withAlpha(42),
                                          borderColor: color,
                                          borderStrokeWidth: 2,
                                        );
                                      }),
                                      ..._pendingPlaces
                                          .where((p) =>
                                              p.isRoadConnected &&
                                              (p.preview?.boundaryVertices.length ?? 0) >= 3)
                                          .map(
                                            (p) => Polygon(
                                              points: p.preview!.boundaryVertices,
                                              color: AppColors.info.withAlpha(50),
                                              borderColor: AppColors.info,
                                              borderStrokeWidth: 2.5,
                                            ),
                                          ),
                                    ],
                                  ),
                                  PolylineLayer(
                                    polylines: [
                                      ..._zones
                                          .where((z) =>
                                              z.isRoadCorridor && z.routeCoordinates.length >= 2)
                                          .map(
                                            (z) => Polyline(
                                              points: z.routeCoordinates,
                                              color: z.roadAvailable && z.isActive
                                                  ? const Color(0xFF065F46)
                                                  : AppColors.muted,
                                              strokeWidth: 4,
                                            ),
                                          ),
                                      ..._pendingPlaces
                                          .where((p) =>
                                              p.isRoadConnected &&
                                              (p.preview?.routeCoordinates.length ?? 0) >= 2)
                                          .map(
                                            (p) => Polyline(
                                              points: p.preview!.routeCoordinates,
                                              color: AppColors.info,
                                              strokeWidth: 4.5,
                                            ),
                                          ),
                                    ],
                                  ),
                                  MarkerLayer(
                                    markers: [
                                      Marker(
                                        point: center,
                                        width: 32,
                                        height: 32,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: AppColors.ink,
                                            shape: BoxShape.circle,
                                            border: Border.all(color: Colors.white, width: 2.5),
                                          ),
                                          child: const Icon(Icons.restaurant,
                                              color: AppColors.gold, size: 16),
                                        ),
                                      ),
                                      ..._zones
                                          .where((z) =>
                                              z.isRoadCorridor &&
                                              z.targetLatitude != null &&
                                              z.targetLongitude != null)
                                          .map(
                                            (z) => Marker(
                                              point: LatLng(z.targetLatitude!, z.targetLongitude!),
                                              width: 22,
                                              height: 22,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color: z.roadAvailable && z.isActive
                                                      ? AppColors.success
                                                      : AppColors.danger,
                                                  shape: BoxShape.circle,
                                                  border: Border.all(color: Colors.white, width: 2),
                                                ),
                                                child: const Icon(Icons.place,
                                                    color: Colors.white, size: 12),
                                              ),
                                            ),
                                          ),
                                      ..._pendingPlaces.asMap().entries.map((entry) {
                                        final idx = entry.key;
                                        final p = entry.value;
                                        final pinColor = p.checking
                                            ? AppColors.accent
                                            : p.isRoadConnected
                                                ? AppColors.info
                                                : AppColors.danger;
                                        return Marker(
                                          point: p.point,
                                          width: 28,
                                          height: 28,
                                          child: GestureDetector(
                                            onTap: () => _removePendingPlace(p),
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: pinColor,
                                                shape: BoxShape.circle,
                                                border: Border.all(color: Colors.white, width: 2),
                                              ),
                                              alignment: Alignment.center,
                                              child: Text(
                                                '${idx + 1}',
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      }),
                                    ],
                                  ),
                                ],
                              ),
                              Positioned(
                                top: 10,
                                right: 10,
                                child: MapStyleTogglePill(
                                  satellite: _satelliteView,
                                  onChanged: (val) => setState(() => _satelliteView = val),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                          const SizedBox(height: 8),
                          if (_mode == _DeliveryMapMode.setRestaurantPin)
                            const Text(
                              'Tap your exact shop location on the map (or tap "Edit Coords") to set the restaurant starting pin.',
                              style: TextStyle(
                                  fontSize: 12, color: AppColors.info, fontWeight: FontWeight.w600),
                            )
                          else ...[
                            const Text(
                              'Tap multiple delivery places on the map (or search above). Every connected road and 100 m around that road will accept orders.',
                              style: TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                            if (_pendingPlaces.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Selected Places (${_pendingPlaces.length})',
                                    style: const TextStyle(
                                        fontSize: 14, fontWeight: FontWeight.w700),
                                  ),
                                  TextButton(
                                    onPressed: _saving ? null : _clearPendingPlaces,
                                    child: const Text('Clear All'),
                                  ),
                                ],
                              ),
                              for (var i = 0; i < _pendingPlaces.length; i++)
                                _PendingPlaceCard(
                                  index: i + 1,
                                  pending: _pendingPlaces[i],
                                  distanceLabel: _formatDistance(
                                      _pendingPlaces[i].preview?.roadDistanceMeters),
                                  onRemove: () => _removePendingPlace(_pendingPlaces[i]),
                                ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _feeCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration:
                                          const InputDecoration(labelText: 'Delivery Fee (₹)'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _minOrderCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(labelText: 'Min Order (₹)'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _etaCtrl,
                                keyboardType: TextInputType.number,
                                decoration:
                                    const InputDecoration(labelText: 'Fallback Delivery ETA (mins)'),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed:
                                    _saving || connectedCount == 0 ? null : _saveConnectedPlaces,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2, color: Colors.white),
                                      )
                                    : const Icon(Icons.add_road_rounded),
                                label: Text(
                                  connectedCount > 0
                                      ? 'Save $connectedCount Connected ${connectedCount == 1 ? 'Place' : 'Places'} (+100m Road)'
                                      : 'Waiting for connected road place...',
                                ),
                              ),
                            ],
                          ],
                          const SizedBox(height: 20),
                          const Text('Saved Delivery Places',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          if (_zones.isEmpty)
                            const Text(
                              'No delivery places saved yet. Tap or search places on the map above.',
                              style: TextStyle(fontSize: 13, color: AppColors.muted),
                            ),
                          ..._zones.map(
                            (z) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment: WrapCrossAlignment.center,
                                              children: [
                                                Text(z.name,
                                                    style: const TextStyle(
                                                        fontWeight: FontWeight.w700, fontSize: 14)),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                      horizontal: 7, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: z.isRoadCorridor
                                                        ? (z.roadAvailable
                                                            ? const Color(0xFFD1FAE5)
                                                            : const Color(0xFFFEE2E2))
                                                        : const Color(0xFFE0F2FE),
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    z.isRoadCorridor
                                                        ? (z.roadAvailable
                                                            ? 'Road OK · ${z.corridorRadiusMeters ?? 100}m'
                                                            : 'No Road')
                                                        : 'Area',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w700,
                                                      color: z.isRoadCorridor
                                                          ? (z.roadAvailable
                                                              ? const Color(0xFF047857)
                                                              : AppColors.danger)
                                                          : AppColors.info,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              z.isRoadCorridor
                                                  ? 'Fee ${formatInr(z.deliveryFeePaise)} · Min ${formatInr(z.minOrderPaise)} · ${_formatDistance(z.roadDistanceMeters)}'
                                                  : 'Fee ${formatInr(z.deliveryFeePaise)} · Min ${formatInr(z.minOrderPaise)}',
                                              style: const TextStyle(
                                                  fontSize: 12, color: AppColors.muted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(
                                        value: z.isActive,
                                        onChanged: (val) => _toggleZoneActive(z, val),
                                      ),
                                      if (z.isRoadCorridor)
                                        IconButton(
                                          icon: const Icon(Icons.sync_rounded),
                                          tooltip: 'Re-check road availability',
                                          onPressed: () => _refreshZoneRoad(z),
                                        ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            color: AppColors.danger),
                                        tooltip: 'Delete place',
                                        onPressed: () => _deleteZone(z),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: deliveryOrders.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, idx) {
                          final order = deliveryOrders[idx];
                          return Card(
                            child: ListTile(
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => OrderDetailScreen(orderId: order.id),
                                  ),
                                );
                              },
                              title: Text(order.orderNumber,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                '${order.status} · ${order.formattedDeliveryAddress}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Text(formatInr(order.totalPaise),
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _PendingPlaceCard extends StatelessWidget {
  const _PendingPlaceCard({
    required this.index,
    required this.pending,
    required this.distanceLabel,
    required this.onRemove,
  });

  final int index;
  final _PendingMarkedPlace pending;
  final String distanceLabel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final ok = pending.isRoadConnected;
    final checking = pending.checking;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        color: checking
            ? Colors.white
            : ok
                ? const Color(0xFFF0FDF4)
                : const Color(0xFFFEF2F2),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: checking
                        ? AppColors.accent
                        : ok
                            ? AppColors.info
                            : AppColors.danger,
                    child: Text(
                      '$index',
                      style: const TextStyle(
                          color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: pending.nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Place Name',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Remove marked place',
                    onPressed: onRemove,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (checking)
                const Row(
                  children: [
                    SizedBox(
                        width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 8),
                    Text('Checking road connectivity from restaurant...',
                        style: TextStyle(fontSize: 12)),
                  ],
                )
              else if (ok)
                Text(
                  'Road connected · $distanceLabel (~${pending.preview?.estimatedTravelMinutes ?? 20} min) · Covers road & 100m buffer',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF065F46),
                  ),
                )
              else
                Text(
                  pending.error ?? 'No road available to this place.',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.danger,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
