import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/state_views.dart';
import '../../core/utils/formatters.dart';
import '../../models/management_models.dart';
import '../orders/order_detail_screen.dart';
import '../orders/orders_controller.dart';

class DeliveryZonesScreen extends ConsumerStatefulWidget {
  const DeliveryZonesScreen({super.key});

  @override
  ConsumerState<DeliveryZonesScreen> createState() => _DeliveryZonesScreenState();
}

class _DeliveryZonesScreenState extends ConsumerState<DeliveryZonesScreen> {
  RestaurantConfigModel? _restaurant;
  List<DeliveryZoneModel> _zones = const [];
  List<LatLng> _draftVertices = [];
  String? _editingZoneId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  final _zoneNameCtrl = TextEditingController(text: 'Delivery Zone');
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
      setState(() {
        _restaurant = RestaurantConfigModel.fromJson(res[0].data as Map<String, dynamic>);
        _zones = (res[1].data as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(DeliveryZoneModel.fromJson)
            .toList();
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

  Future<void> _saveDraftZone() async {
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
    });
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
      _restaurant?.latitude ?? 12.9716,
      _restaurant?.longitude ?? 77.5946,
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
              Tab(text: 'Delivery Zones Map'),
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
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              height: 280,
                              child: FlutterMap(
                                options: MapOptions(
                                  initialCenter: center,
                                  initialZoom: 13,
                                  onTap: (_, latLng) {
                                    setState(() => _draftVertices = [..._draftVertices, latLng]);
                                  },
                                ),
                                children: [
                                  TileLayer(
                                    urlTemplate: _tileUrl(),
                                    userAgentPackageName: 'com.restaurant.ownerapp',
                                  ),
                                  PolygonLayer(
                                    polygons: [
                                      ..._zones
                                          .where((z) => z.id != _editingZoneId && z.vertices.length >= 3)
                                          .map(
                                            (z) => Polygon(
                                              points: z.vertices,
                                              color: AppColors.info.withAlpha(38),
                                              borderColor: AppColors.info,
                                              borderStrokeWidth: 2,
                                            ),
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
                                  MarkerLayer(
                                    markers: [
                                      Marker(
                                        point: center,
                                        width: 22,
                                        height: 22,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: AppColors.ink,
                                            shape: BoxShape.circle,
                                            border: Border.all(color: Colors.white, width: 2.5),
                                          ),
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
                          Text(
                            'Tap map to add boundary points (${_draftVertices.length} points). Tap a numbered pin to remove it.',
                            style: const TextStyle(fontSize: 12, color: AppColors.muted),
                          ),
                          const SizedBox(height: 10),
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
                          const SizedBox(height: 12),
                          TextField(
                            controller: _zoneNameCtrl,
                            decoration: const InputDecoration(labelText: 'Zone Name'),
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
                          FilledButton(
                            onPressed: _saving ? null : _saveDraftZone,
                            child: Text(_editingZoneId == null
                                ? 'Save Delivery Polygon'
                                : 'Update Delivery Polygon'),
                          ),
                          const SizedBox(height: 20),
                          const Text('Saved Delivery Zones',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          ..._zones.map(
                            (z) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Card(
                                child: ListTile(
                                  title: Text(z.name,
                                      style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text(
                                    'Fee ${formatInr(z.deliveryFeePaise)} · Min ${formatInr(z.minOrderPaise)} · ${z.vertices.length} pts',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined),
                                        tooltip: 'Edit zone',
                                        onPressed: () => _startEditZone(z),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline, color: AppColors.danger),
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
