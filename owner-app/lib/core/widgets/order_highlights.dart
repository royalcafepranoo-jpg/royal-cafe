import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/owner_models.dart';
import '../theme/app_theme.dart';
import '../utils/order_labels.dart';

/// Shared prep time presets offered when accepting a pending order.
const kPrepTimeOptions = [10, 15, 20, 30, 45];

/// High-contrast prep-time chip selector so the active duration is always
/// legible (never dark text on a dark chip).
class PrepTimeChips extends StatelessWidget {
  const PrepTimeChips({
    super.key,
    required this.selectedMinutes,
    required this.onSelected,
  });

  final int selectedMinutes;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: kPrepTimeOptions.map((mins) {
        final selected = selectedMinutes == mins;
        return ChoiceChip(
          label: Text('$mins mins'),
          selected: selected,
          selectedColor: AppColors.info,
          backgroundColor: Colors.white,
          checkmarkColor: Colors.white,
          side: BorderSide(
            color: selected ? AppColors.info : AppColors.border,
          ),
          labelStyle: TextStyle(
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.ink,
          ),
          onSelected: onSelected == null ? null : (_) => onSelected!(mins),
        );
      }).toList(),
    );
  }
}

/// Color-coded channel / table pill so Dine-In table numbers, Delivery, and
/// Takeaway stand out at a glance without dark-on-gold contrast issues.
class OrderChannelPill extends StatelessWidget {
  const OrderChannelPill({
    super.key,
    required this.orderType,
    this.tableNumber,
    this.uppercase = false,
  });

  final String orderType;
  final String? tableNumber;
  final bool uppercase;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color border, Color fg, IconData icon) = switch (orderType) {
      'DINE_IN' => (
          const Color(0xFFD1FAE5),
          const Color(0xFFA7F3D0),
          const Color(0xFF047857),
          Icons.table_restaurant_rounded,
        ),
      'DELIVERY' => (
          const Color(0xFFE0F2FE),
          const Color(0xFFBAE6FD),
          const Color(0xFF0369A1),
          Icons.delivery_dining_rounded,
        ),
      _ => (
          const Color(0xFFEDE9FE),
          const Color(0xFFDDD6FE),
          const Color(0xFF5B21B6),
          Icons.shopping_bag_rounded,
        ),
    };

    final raw = switch (orderType) {
      'DINE_IN' =>
        (tableNumber?.isNotEmpty ?? false) ? 'Dine-in · $tableNumber' : 'Dine-in',
      _ => orderTypeLabel(orderType),
    };
    final label = uppercase ? raw.toUpperCase() : raw;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tinted customer name line (with optional phone) for quick visual scanning.
class CustomerHighlight extends StatelessWidget {
  const CustomerHighlight({
    super.key,
    required this.name,
    this.phone,
    this.fontSize = 15,
  });

  final String name;
  final String? phone;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final cleanPhone = phone?.trim();
    final hasPhone = cleanPhone != null && cleanPhone.isNotEmpty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFBFDBFE)),
          ),
          child: const Icon(Icons.person_rounded, size: 15, color: Color(0xFF1D4ED8)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 2,
            children: [
              Text(
                name,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1E40AF),
                ),
              ),
              if (hasPhone)
                Text(
                  '· $cleanPhone',
                  style: TextStyle(
                    fontSize: fontSize - 1,
                    fontWeight: FontWeight.w500,
                    color: AppColors.muted,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Free high-resolution satellite imagery + place labels overlay for hilly maps.
const kSatelliteTileUrl =
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
const kSatelliteLabelsUrl =
    'https://services.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';
const kStreetTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// Compact Map / Satellite toggle pill overlaid on interactive maps.
class MapStyleTogglePill extends StatelessWidget {
  const MapStyleTogglePill({
    super.key,
    required this.satellite,
    required this.onChanged,
  });

  final bool satellite;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      elevation: 2,
      borderRadius: BorderRadius.circular(10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StyleChip(
            label: 'Satellite',
            icon: Icons.satellite_alt_rounded,
            selected: satellite,
            onTap: () => onChanged(true),
          ),
          _StyleChip(
            label: 'Map',
            selected: !satellite,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _StyleChip extends StatelessWidget {
  const _StyleChip({
    required this.label,
    this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: selected ? Colors.white : AppColors.ink),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Launches external map navigation to the customer's pinned coordinates.
Future<void> openDeliveryDirections(double lat, double lng) async {
  final uri = Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng',
  );
  if (await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

/// Displays the delivery route/zone badge, address text, coordinates,
/// optional mini map pin, and a one-tap Google Maps navigation button.
class DeliveryDestinationSection extends StatelessWidget {
  const DeliveryDestinationSection({
    super.key,
    required this.order,
    this.showMap = false,
  });

  final OwnerOrderModel order;
  final bool showMap;

  @override
  Widget build(BuildContext context) {
    final lat = order.deliveryLatitude;
    final lng = order.deliveryLongitude;
    final placeName = order.deliveryPlaceName;
    final zoneName = order.deliveryZoneName;
    final showCorridorNote = zoneName != null &&
        placeName != null &&
        zoneName.toLowerCase() != placeName.toLowerCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (placeName != null) ...[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFE0F2FE),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFBAE6FD)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.place_rounded, size: 14, color: Color(0xFF0369A1)),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Delivery Place: $placeName',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0369A1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (showCorridorNote)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1FAE5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.alt_route_rounded, size: 13, color: Color(0xFF047857)),
                      const SizedBox(width: 4),
                      Text(
                        'Via $zoneName road',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF047857),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.location_on_outlined, size: 16, color: Color(0xFF0369A1)),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                order.formattedDeliveryAddress,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
        if (lat != null && lng != null) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'GPS: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  foregroundColor: const Color(0xFF0369A1),
                  side: const BorderSide(color: Color(0xFFBAE6FD)),
                ),
                onPressed: () => openDeliveryDirections(lat, lng),
                icon: const Icon(Icons.directions_rounded, size: 16),
                label: const Text(
                  'Open in Google Maps',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (showMap) ...[
            const SizedBox(height: 10),
            _DeliveryPinMiniMap(lat: lat, lng: lng),
          ],
        ],
      ],
    );
  }
}

class _DeliveryPinMiniMap extends StatefulWidget {
  const _DeliveryPinMiniMap({required this.lat, required this.lng});

  final double lat;
  final double lng;

  @override
  State<_DeliveryPinMiniMap> createState() => _DeliveryPinMiniMapState();
}

class _DeliveryPinMiniMapState extends State<_DeliveryPinMiniMap> {
  bool _satellite = true;

  @override
  Widget build(BuildContext context) {
    final target = LatLng(widget.lat, widget.lng);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: 175,
        child: Stack(
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter: target,
                initialZoom: 16,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                ),
              ),
              children: [
                if (_satellite) ...[
                  TileLayer(
                    key: const ValueKey('mini-sat'),
                    urlTemplate: kSatelliteTileUrl,
                    userAgentPackageName: 'com.royalcafepranoo',
                  ),
                  TileLayer(
                    key: const ValueKey('mini-labels'),
                    urlTemplate: kSatelliteLabelsUrl,
                    userAgentPackageName: 'com.royalcafepranoo',
                  ),
                ] else
                  TileLayer(
                    key: const ValueKey('mini-street'),
                    urlTemplate: kStreetTileUrl,
                    userAgentPackageName: 'com.royalcafepranoo',
                  ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: target,
                      width: 34,
                      height: 34,
                      child: const Icon(
                        Icons.location_pin,
                        color: AppColors.danger,
                        size: 34,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: 8,
              right: 8,
              child: MapStyleTogglePill(
                satellite: _satellite,
                onChanged: (val) => setState(() => _satellite = val),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
