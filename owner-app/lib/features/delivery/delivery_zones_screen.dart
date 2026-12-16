import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/state_views.dart';
import '../../models/management_models.dart';
import '../orders/order_detail_screen.dart';
import '../orders/orders_controller.dart';

enum _ZoneMapMode { markRoad, setRestaurant, drawPolygon }

/// Default fallback map center near Pranoo / Magga Morh, Doda when no coordinates are saved yet.
const _kDefaultMapCenter = LatLng(33.0953, 75.6050);

class DeliveryZonesScreen extends ConsumerStatefulWidget {
  const DeliveryZonesScreen({super.key});

  @override
  ConsumerState<DeliveryZonesScreen> createState() => _DeliveryZonesScreenState();
}

class _DeliveryZonesScreenState extends ConsumerState<DeliveryZonesScreen> {
  final MapController _mapCtrl = MapController();

  RestaurantConfigModel? _restaurant;
  List<DeliveryZoneModel> _zones = const [];
  _ZoneMapMode _mode = _ZoneMapMode.markRoad;

  // Road corridor marking state
  LatLng? _markedPoint;
  RoadCorridorPreviewModel? _roadPreview;
  bool _checkingRoad = false;
  String? _roadCheckError;

  // Manual polygon state
  List<LatLng> _draftVertices = [];
  String? _editingZoneId;

  bool _loading = true;
  bool _saving = false;
  String? _error;

  final _zoneNameCtrl = TextEditingController(text: 'Road Delivery Place');
  final _feeCtrl = TextEditingController(text: '40');
  final _minOrderCtrl = TextEditingController(text: '200');
  final _etaCtrl = TextEditingController(text: '35');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _zoneNameCtrl.dispose();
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
      _mapCtrl.move(point, 14);
      setState(() => _mode = _ZoneMapMode.markRoad);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Restaurant location updated! Now tap places on roads to mark delivery.'),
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

  Future<void> _previewRoadTo(LatLng point) async {
    setState(() {
      _markedPoint = point;
      _roadPreview = null;
      _roadCheckError = null;
      _checkingRoad = true;
    });
    try {
      final resp = await ref.read(dioProvider).post(
        '/owner/delivery-zones/preview-road',
        data: {
          'target_latitude': point.latitude,
          'target_longitude': point.longitude,
          'corridor_radius_meters': 200,
        },
      );
      if (!mounted) return;
      final preview = RoadCorridorPreviewModel.fromJson(resp.data as Map<String, dynamic>);
      setState(() {
        _roadPreview = preview;
        _checkingRoad = false;
        if (preview.estimatedTravelMinutes != null) {
          _etaCtrl.text = '${preview.estimatedTravelMinutes}';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingRoad = false;
        _roadCheckError = extractApiError(e);
      });
    }
  }

  Future<void> _saveRoadCorridor() async {
    final point = _markedPoint;
    final preview = _roadPreview;
    if (point == null || preview == null || !preview.roadAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tap a place on the map with an available road first.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final feePaise = ((double.tryParse(_feeCtrl.text.trim()) ?? 0) * 100).round();
      final minOrderPaise = ((double.tryParse(_minOrderCtrl.text.trim()) ?? 0) * 100).round();
      final etaMins = int.tryParse(_etaCtrl.text.trim()) ?? preview.estimatedTravelMinutes ?? 35;

      await ref.read(dioProvider).post(
        '/owner/delivery-zones/road-corridor',
        data: {
          'name': _zoneNameCtrl.text.trim().isEmpty
              ? 'Road Stop ${_zones.length + 1}'
              : _zoneNameCtrl.text.trim(),
          'target_latitude': point.latitude,
          'target_longitude': point.longitude,
          'corridor_radius_meters': 200,
          'delivery_fee_paise': feePaise,
          'min_order_paise': minOrderPaise,
          'estimated_delivery_minutes': etaMins,
        },
      );
      if (!mounted) return;
      _clearDraft();
      _zoneNameCtrl.text = 'Road Stop ${_zones.length + 2}';
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Marked place saved (covers road + 200m around road).'),
            backgroundColor: AppColors.success,
          ),
        );
      }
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

  Future<void> _saveDraftPolygon() async {
    if (_draftVertices.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tap at least 3 points on the map to form a delivery polygon.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final feePaise = ((double.tryParse(_feeCtrl.text.trim()) ?? 0) * 100).round();
      final minOrderPaise = ((double.tryParse(_minOrderCtrl.text.trim()) ?? 0) * 100).round();
      final etaMins = int.tryParse(_etaCtrl.text.trim()) ?? 35;

      final payload = {
        'name': _zoneNameCtrl.text.trim().isEmpty ? 'Delivery Zone' : _zoneNameCtrl.text.trim(),
        'boundary': DeliveryZoneModel.toGeoJsonPolygon(_draftVertices),
        'delivery_fee_paise': feePaise,
        'min_order_paise': minOrderPaise,
        'estimated_delivery_minutes': etaMins,
      };
      final dio = ref.read(dioProvider);
      if (_editingZoneId == null) {
        await dio.post('/owner/delivery-zones', data: payload);
      } else {
        await dio.patch('/owner/delivery-zones/$_editingZoneId', data: payload);
      }
      _clearDraft();
      await _load();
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
      message: 'Customers in this area will no longer be able to order delivery. '
          'This cannot be undone.',
      confirmLabel: 'Delete Zone',
      destructive: true,
    );
    if (!confirmed) return;
    final id = zone.id;
    try {
      await ref.read(dioProvider).delete('/owner/delivery-zones/$id');
      if (_editingZoneId == id) _clearDraft();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(extractApiError(e)), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  void _startEditZone(DeliveryZoneModel z) {
    setState(() {
      _mode = _ZoneMapMode.drawPolygon;
      _editingZoneId = z.id;
      _draftVertices = List<LatLng>.from(z.vertices);
      _zoneNameCtrl.text = z.name;
      _feeCtrl.text = (z.deliveryFeePaise / 100).toStringAsFixed(0);
      _minOrderCtrl.text = (z.minOrderPaise / 100).toStringAsFixed(0);
      _etaCtrl.text = '${z.estimatedDeliveryMinutes ?? 35}';
    });
  }

  void _clearDraft() {
    setState(() {
      _editingZoneId = null;
      _draftVertices = [];
      _markedPoint = null;
      _roadPreview = null;
      _roadCheckError = null;
    });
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
                hintText: '33.095300, 75.605000',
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
            content: Text('Could not read coordinates. Use "lat, lng" e.g. 33.0953, 75.6050'),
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
    final center = LatLng(
      _restaurant?.latitude ?? _kDefaultMapCenter.latitude,
      _restaurant?.longitude ?? _kDefaultMapCenter.longitude,
    );
    final deliveryOrders = ref
        .watch(ordersControllerProvider)
        .orders
        .where((o) => o.orderType == 'DELIVERY')
        .toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Delivery Management'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Road & Zones Map'),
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
                          SegmentedButton<_ZoneMapMode>(
                            segments: const [
                              ButtonSegment(
                                value: _ZoneMapMode.markRoad,
                                icon: Icon(Icons.alt_route_rounded, size: 16),
                                label: Text('Road Place'),
                              ),
                              ButtonSegment(
                                value: _ZoneMapMode.setRestaurant,
                                icon: Icon(Icons.my_location_rounded, size: 16),
                                label: Text('Shop Pin'),
                              ),
                              ButtonSegment(
                                value: _ZoneMapMode.drawPolygon,
                                icon: Icon(Icons.polyline_outlined, size: 16),
                                label: Text('Polygon'),
                              ),
                            ],
                            selected: {_mode},
                            onSelectionChanged: (sel) {
                              setState(() {
                                _mode = sel.first;
                                _clearDraft();
                              });
                            },
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              height: 300,
                              child: FlutterMap(
                                mapController: _mapCtrl,
                                options: MapOptions(
                                  initialCenter: center,
                                  initialZoom: 13.5,
                                  onTap: (_, latLng) {
                                    if (_mode == _ZoneMapMode.markRoad) {
                                      _previewRoadTo(latLng);
                                    } else if (_mode == _ZoneMapMode.setRestaurant) {
                                      _saveRestaurantLocation(latLng);
                                    } else {
                                      setState(() => _draftVertices = [..._draftVertices, latLng]);
                                    }
                                  },
                                ),
                                children: [
                                  TileLayer(
                                    urlTemplate: _tileUrl(),
                                    userAgentPackageName: 'com.royalcafepranoo',
                                  ),
                                  PolygonLayer(
                                    polygons: [
                                      ..._zones
                                          .where((z) => z.id != _editingZoneId && z.vertices.length >= 3)
                                          .map((z) {
                                        final color = !z.roadAvailable
                                            ? AppColors.danger
                                            : !z.isActive
                                                ? AppColors.muted
                                                : z.isRoadCorridor
                                                    ? AppColors.success
                                                    : AppColors.info;
                                        return Polygon(
                                          points: z.vertices,
                                          color: color.withAlpha(42),
                                          borderColor: color,
                                          borderStrokeWidth: 2,
                                        );
                                      }),
                                      if (_roadPreview != null &&
                                          _roadPreview!.roadAvailable &&
                                          _roadPreview!.boundaryVertices.length >= 3)
                                        Polygon(
                                          points: _roadPreview!.boundaryVertices,
                                          color: AppColors.info.withAlpha(56),
                                          borderColor: AppColors.info,
                                          borderStrokeWidth: 2.5,
                                        ),
                                      if (_draftVertices.length >= 3)
                                        Polygon(
                                          points: _draftVertices,
                                          color: AppColors.accent.withAlpha(64),
                                          borderColor: AppColors.accent,
                                          borderStrokeWidth: 2.5,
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
                                      if (_roadPreview != null &&
                                          _roadPreview!.roadAvailable &&
                                          _roadPreview!.routeCoordinates.length >= 2)
                                        Polyline(
                                          points: _roadPreview!.routeCoordinates,
                                          color: AppColors.info,
                                          strokeWidth: 4.5,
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
                                      if (_markedPoint != null)
                                        Marker(
                                          point: _markedPoint!,
                                          width: 30,
                                          height: 30,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: _roadPreview?.roadAvailable == false
                                                  ? AppColors.danger
                                                  : AppColors.info,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 2.5),
                                            ),
                                            child: const Icon(Icons.flag_rounded,
                                                color: Colors.white, size: 15),
                                          ),
                                        ),
                                      ..._draftVertices.asMap().entries.map(
                                            (entry) => Marker(
                                              point: entry.value,
                                              width: 24,
                                              height: 24,
                                              child: GestureDetector(
                                                onTap: () {
                                                  setState(() {
                                                    _draftVertices.removeAt(entry.key);
                                                  });
                                                },
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    color: AppColors.accent,
                                                    shape: BoxShape.circle,
                                                    border: Border.all(color: Colors.white, width: 2),
                                                  ),
                                                  alignment: Alignment.center,
                                                  child: Text(
                                                    '${entry.key + 1}',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (_mode == _ZoneMapMode.setRestaurant)
                            const Text(
                              'Tap your exact restaurant spot on the map (or tap "Edit Coords" above) to move the restaurant base pin.',
                              style: TextStyle(fontSize: 12, color: AppColors.info, fontWeight: FontWeight.w600),
                            )
                          else if (_mode == _ZoneMapMode.markRoad) ...[
                            const Text(
                              'Tap any destination place on a road. Customers along that road and within 200 m around it can order — only if a road connects.',
                              style: TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                            if (_checkingRoad) ...[
                              const SizedBox(height: 8),
                              const Row(
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                  SizedBox(width: 8),
                                  Text('Checking road connection from restaurant...',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ] else if (_roadCheckError != null) ...[
                              const SizedBox(height: 8),
                              _StatusNotice(
                                text: _roadCheckError!,
                                ok: false,
                              ),
                            ] else if (_roadPreview != null) ...[
                              const SizedBox(height: 8),
                              _StatusNotice(
                                ok: _roadPreview!.roadAvailable,
                                text: _roadPreview!.roadAvailable
                                    ? 'Road available · ${_formatDistance(_roadPreview!.roadDistanceMeters)} '
                                        '(~${_roadPreview!.estimatedTravelMinutes ?? 20} min) · Covers road & 200m buffer'
                                    : (_roadPreview!.reason ??
                                        'No drivable road connects the restaurant to this spot.'),
                              ),
                            ],
                          ] else ...[
                            Text(
                              'Tap map to add boundary points (${_draftVertices.length} points). Tap a numbered pin to remove it.',
                              style: const TextStyle(fontSize: 12, color: AppColors.muted),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                OutlinedButton(
                                  onPressed: _draftVertices.isEmpty
                                      ? null
                                      : () => setState(() => _draftVertices.removeLast()),
                                  child: const Text('Undo Point'),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: _draftVertices.isEmpty && _editingZoneId == null
                                      ? null
                                      : _clearDraft,
                                  child: const Text('Clear'),
                                ),
                              ],
                            ),
                          ],
                          if (_mode != _ZoneMapMode.setRestaurant) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _zoneNameCtrl,
                              decoration: InputDecoration(
                                labelText: _mode == _ZoneMapMode.markRoad
                                    ? 'Place / Road Name (e.g. Malnai Road)'
                                    : 'Zone Name',
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _feeCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(labelText: 'Delivery Fee (₹)'),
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
                              decoration: const InputDecoration(labelText: 'Est. Delivery (mins)'),
                            ),
                            const SizedBox(height: 12),
                            if (_mode == _ZoneMapMode.markRoad)
                              FilledButton.icon(
                                onPressed: _saving ||
                                        _checkingRoad ||
                                        _roadPreview == null ||
                                        !_roadPreview!.roadAvailable
                                    ? null
                                    : _saveRoadCorridor,
                                icon: const Icon(Icons.add_road_rounded),
                                label: const Text('Save Marked Road Place (200m)'),
                              )
                            else
                              FilledButton(
                                onPressed: _saving ? null : _saveDraftPolygon,
                                child: Text(_editingZoneId == null
                                    ? 'Save Delivery Polygon'
                                    : 'Update Delivery Polygon'),
                              ),
                          ],
                          const SizedBox(height: 20),
                          const Text('Marked Places & Delivery Zones',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          if (_zones.isEmpty)
                            const Text(
                              'No delivery places marked yet. Tap a road destination on the map above to add one.',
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
                                                            ? 'Road OK · ${z.corridorRadiusMeters ?? 200}m'
                                                            : 'No Road')
                                                        : 'Polygon',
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
                                                  : 'Fee ${formatInr(z.deliveryFeePaise)} · Min ${formatInr(z.minOrderPaise)} · ${z.vertices.length} pts',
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
                                        )
                                      else
                                        IconButton(
                                          icon: const Icon(Icons.edit_outlined),
                                          tooltip: 'Edit zone',
                                          onPressed: () => _startEditZone(z),
                                        ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            color: AppColors.danger),
                                        tooltip: 'Delete zone',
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

class _StatusNotice extends StatelessWidget {
  const _StatusNotice({required this.text, required this.ok});

  final String text;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: ok ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: ok ? const Color(0xFFA7F3D0) : const Color(0xFFFECACA),
        ),
      ),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle_outline : Icons.warning_amber_rounded,
            size: 18,
            color: ok ? AppColors.success : AppColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: ok ? const Color(0xFF065F46) : AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
