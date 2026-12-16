import 'package:latlong2/latlong.dart';

class RestaurantConfigModel {
  const RestaurantConfigModel({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.deliveryEnabled,
    required this.takeawayEnabled,
    required this.dineInEnabled,
    required this.isAcceptingOrders,
    required this.mapProvider,
    required this.mapPublicKey,
  });

  final String id;
  final String name;
  final double? latitude;
  final double? longitude;
  final bool deliveryEnabled;
  final bool takeawayEnabled;
  final bool dineInEnabled;
  final bool isAcceptingOrders;
  final String mapProvider;
  final String mapPublicKey;

  factory RestaurantConfigModel.fromJson(Map<String, dynamic> json) {
    final mapCfg = json['map_config'] as Map<String, dynamic>? ?? const {};
    return RestaurantConfigModel(
      id: json['id'] as String,
      name: json['name'] as String,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      deliveryEnabled: json['delivery_enabled'] as bool? ?? true,
      takeawayEnabled: json['takeaway_enabled'] as bool? ?? true,
      dineInEnabled: json['dine_in_enabled'] as bool? ?? true,
      isAcceptingOrders: json['is_accepting_orders'] as bool? ?? true,
      mapProvider: mapCfg['provider'] as String? ?? 'osm',
      mapPublicKey: mapCfg['public_api_key'] as String? ?? '',
    );
  }
}

class CategoryModel {
  const CategoryModel({
    required this.id,
    required this.name,
    required this.description,
    required this.sortOrder,
    required this.isActive,
  });

  final String id;
  final String name;
  final String? description;
  final int sortOrder;
  final bool isActive;

  factory CategoryModel.fromJson(Map<String, dynamic> json) {
    return CategoryModel(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      sortOrder: json['sort_order'] as int? ?? 0,
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}

class ItemVariantModel {
  const ItemVariantModel({
    required this.id,
    required this.name,
    required this.priceDeltaPaise,
    required this.isDefault,
    required this.isAvailable,
  });

  final String id;
  final String name;
  final int priceDeltaPaise;
  final bool isDefault;
  final bool isAvailable;

  factory ItemVariantModel.fromJson(Map<String, dynamic> json) {
    return ItemVariantModel(
      id: json['id'] as String,
      name: json['name'] as String,
      priceDeltaPaise: json['price_delta_paise'] as int? ?? 0,
      isDefault: json['is_default'] as bool? ?? false,
      isAvailable: json['is_available'] as bool? ?? true,
    );
  }
}

class ItemAddonModel {
  const ItemAddonModel({
    required this.id,
    required this.name,
    required this.pricePaise,
    required this.isAvailable,
  });

  final String id;
  final String name;
  final int pricePaise;
  final bool isAvailable;

  factory ItemAddonModel.fromJson(Map<String, dynamic> json) {
    return ItemAddonModel(
      id: json['id'] as String,
      name: json['name'] as String,
      pricePaise: json['price_paise'] as int? ?? 0,
      isAvailable: json['is_available'] as bool? ?? true,
    );
  }
}

class MenuItemModel {
  const MenuItemModel({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.description,
    required this.imageUrl,
    required this.basePricePaise,
    required this.dietaryType,
    required this.isAvailable,
    required this.isFeatured,
    required this.variants,
    required this.addons,
  });

  final String id;
  final String categoryId;
  final String name;
  final String? description;
  final String? imageUrl;
  final int basePricePaise;
  final String dietaryType;
  final bool isAvailable;
  final bool isFeatured;
  final List<ItemVariantModel> variants;
  final List<ItemAddonModel> addons;

  factory MenuItemModel.fromJson(Map<String, dynamic> json) {
    final vars = json['variants'] as List<dynamic>? ?? const [];
    final adds = json['addons'] as List<dynamic>? ?? const [];
    return MenuItemModel(
      id: json['id'] as String,
      categoryId: json['category_id'] as String,
      name: json['name'] as String,
      description: json['description'] as String?,
      imageUrl: json['image_url'] as String?,
      basePricePaise: json['base_price_paise'] as int? ?? 0,
      dietaryType: json['dietary_type'] as String? ?? 'NONE',
      isAvailable: json['is_available'] as bool? ?? true,
      isFeatured: json['is_featured'] as bool? ?? false,
      variants: vars.whereType<Map<String, dynamic>>().map(ItemVariantModel.fromJson).toList(),
      addons: adds.whereType<Map<String, dynamic>>().map(ItemAddonModel.fromJson).toList(),
    );
  }
}

class QRCodeSummaryModel {
  const QRCodeSummaryModel({
    required this.id,
    required this.token,
    required this.isActive,
    required this.lastScannedAt,
  });

  final String id;
  final String token;
  final bool isActive;
  final DateTime? lastScannedAt;

  factory QRCodeSummaryModel.fromJson(Map<String, dynamic> json) {
    return QRCodeSummaryModel(
      id: json['id'] as String,
      token: json['token'] as String,
      isActive: json['is_active'] as bool? ?? true,
      lastScannedAt: json['last_scanned_at'] != null
          ? DateTime.parse(json['last_scanned_at'] as String)
          : null,
    );
  }
}

class OwnerTableModel {
  const OwnerTableModel({
    required this.id,
    required this.tableNumber,
    required this.label,
    required this.capacity,
    required this.isActive,
    required this.activeQr,
    required this.customerQrUrl,
  });

  final String id;
  final String tableNumber;
  final String? label;
  final int capacity;
  final bool isActive;
  final QRCodeSummaryModel? activeQr;
  final String? customerQrUrl;

  factory OwnerTableModel.fromJson(Map<String, dynamic> json) {
    final qr = json['active_qr'] as Map<String, dynamic>?;
    return OwnerTableModel(
      id: json['id'] as String,
      tableNumber: json['table_number'] as String,
      label: json['label'] as String?,
      capacity: json['capacity'] as int? ?? 4,
      isActive: json['is_active'] as bool? ?? true,
      activeQr: qr != null ? QRCodeSummaryModel.fromJson(qr) : null,
      customerQrUrl: json['customer_qr_url'] as String?,
    );
  }
}

class DeliveryZoneModel {
  const DeliveryZoneModel({
    required this.id,
    required this.name,
    this.zoneType = 'POLYGON',
    required this.vertices,
    this.targetLatitude,
    this.targetLongitude,
    this.corridorRadiusMeters,
    this.roadDistanceMeters,
    this.routeCoordinates = const [],
    this.roadAvailable = true,
    required this.deliveryFeePaise,
    required this.minOrderPaise,
    required this.estimatedDeliveryMinutes,
    required this.isActive,
  });

  final String id;
  final String name;
  final String zoneType;
  final List<LatLng> vertices;
  final double? targetLatitude;
  final double? targetLongitude;
  final int? corridorRadiusMeters;
  final int? roadDistanceMeters;
  final List<LatLng> routeCoordinates;
  final bool roadAvailable;
  final int deliveryFeePaise;
  final int minOrderPaise;
  final int? estimatedDeliveryMinutes;
  final bool isActive;

  bool get isRoadCorridor => zoneType == 'ROAD_CORRIDOR';

  factory DeliveryZoneModel.fromJson(Map<String, dynamic> json) {
    final boundary = json['boundary'] as Map<String, dynamic>? ?? const {};
    final coords = boundary['coordinates'] as List<dynamic>? ?? const [];
    final outerRing = coords.isNotEmpty ? (coords.first as List<dynamic>) : const [];
    final points = _parseLatLngList(outerRing);
    // Strip closing duplicate vertex for interactive vertex editing
    if (points.length >= 2 &&
        points.first.latitude == points.last.latitude &&
        points.first.longitude == points.last.longitude) {
      points.removeLast();
    }

    final rawRoute = json['route_coordinates'] as List<dynamic>? ?? const [];

    return DeliveryZoneModel(
      id: json['id'] as String,
      name: json['name'] as String,
      zoneType: json['zone_type'] as String? ?? 'POLYGON',
      vertices: points,
      targetLatitude: (json['target_latitude'] as num?)?.toDouble(),
      targetLongitude: (json['target_longitude'] as num?)?.toDouble(),
      corridorRadiusMeters: json['corridor_radius_meters'] as int?,
      roadDistanceMeters: json['road_distance_meters'] as int?,
      routeCoordinates: _parseLatLngList(rawRoute),
      roadAvailable: json['road_available'] as bool? ?? true,
      deliveryFeePaise: json['delivery_fee_paise'] as int? ?? 0,
      minOrderPaise: json['min_order_paise'] as int? ?? 0,
      estimatedDeliveryMinutes: json['estimated_delivery_minutes'] as int?,
      isActive: json['is_active'] as bool? ?? true,
    );
  }

  static List<LatLng> _parseLatLngList(List<dynamic> rawCoords) {
    final points = <LatLng>[];
    for (final rawPt in rawCoords) {
      if (rawPt is List<dynamic> && rawPt.length >= 2) {
        final lng = (rawPt[0] as num).toDouble();
        final lat = (rawPt[1] as num).toDouble();
        points.add(LatLng(lat, lng));
      }
    }
    return points;
  }

  static Map<String, dynamic> toGeoJsonPolygon(List<LatLng> vertices) {
    final ring = vertices.map((p) => <double>[p.longitude, p.latitude]).toList();
    if (ring.isNotEmpty) {
      ring.add(<double>[vertices.first.longitude, vertices.first.latitude]);
    }
    return {
      'type': 'Polygon',
      'coordinates': [ring],
    };
  }
}

class RoadCorridorPreviewModel {
  const RoadCorridorPreviewModel({
    required this.roadAvailable,
    this.reason,
    required this.originLatitude,
    required this.originLongitude,
    required this.targetLatitude,
    required this.targetLongitude,
    required this.corridorRadiusMeters,
    required this.roadDistanceMeters,
    this.estimatedTravelMinutes,
    required this.routeCoordinates,
    required this.boundaryVertices,
  });

  final bool roadAvailable;
  final String? reason;
  final double originLatitude;
  final double originLongitude;
  final double targetLatitude;
  final double targetLongitude;
  final int corridorRadiusMeters;
  final int roadDistanceMeters;
  final int? estimatedTravelMinutes;
  final List<LatLng> routeCoordinates;
  final List<LatLng> boundaryVertices;

  factory RoadCorridorPreviewModel.fromJson(Map<String, dynamic> json) {
    final boundary = json['boundary'] as Map<String, dynamic>?;
    final coords = boundary?['coordinates'] as List<dynamic>? ?? const [];
    final outerRing = coords.isNotEmpty ? (coords.first as List<dynamic>) : const [];
    final polyPoints = DeliveryZoneModel._parseLatLngList(outerRing);
    if (polyPoints.length >= 2 &&
        polyPoints.first.latitude == polyPoints.last.latitude &&
        polyPoints.first.longitude == polyPoints.last.longitude) {
      polyPoints.removeLast();
    }
    final rawRoute = json['route_coordinates'] as List<dynamic>? ?? const [];
    return RoadCorridorPreviewModel(
      roadAvailable: json['road_available'] as bool? ?? false,
      reason: json['reason'] as String?,
      originLatitude: (json['origin_latitude'] as num).toDouble(),
      originLongitude: (json['origin_longitude'] as num).toDouble(),
      targetLatitude: (json['target_latitude'] as num).toDouble(),
      targetLongitude: (json['target_longitude'] as num).toDouble(),
      corridorRadiusMeters: json['corridor_radius_meters'] as int? ?? 200,
      roadDistanceMeters: json['road_distance_meters'] as int? ?? 0,
      estimatedTravelMinutes: json['estimated_travel_minutes'] as int?,
      routeCoordinates: DeliveryZoneModel._parseLatLngList(rawRoute),
      boundaryVertices: polyPoints,
    );
  }
}

class SalesPointModel {
  const SalesPointModel({
    required this.label,
    required this.orderCount,
    required this.revenuePaise,
  });

  final String label;
  final int orderCount;
  final int revenuePaise;
}

class PaymentBreakdownModel {
  const PaymentBreakdownModel({
    required this.onlinePaidCount,
    required this.onlinePaidPaise,
    required this.onlinePendingOrFailedCount,
    required this.refundedOrPendingCount,
    required this.refundedPaise,
    required this.codCollectedCount,
    required this.codCollectedPaise,
    required this.codPendingCount,
    required this.codPendingPaise,
  });

  final int onlinePaidCount;
  final int onlinePaidPaise;
  final int onlinePendingOrFailedCount;
  final int refundedOrPendingCount;
  final int refundedPaise;
  final int codCollectedCount;
  final int codCollectedPaise;
  final int codPendingCount;
  final int codPendingPaise;

  factory PaymentBreakdownModel.fromJson(Map<String, dynamic> json) {
    return PaymentBreakdownModel(
      onlinePaidCount: json['online_paid_count'] as int? ?? 0,
      onlinePaidPaise: json['online_paid_paise'] as int? ?? 0,
      onlinePendingOrFailedCount: json['online_pending_or_failed_count'] as int? ?? 0,
      refundedOrPendingCount: json['refunded_or_pending_count'] as int? ?? 0,
      refundedPaise: json['refunded_paise'] as int? ?? 0,
      codCollectedCount: json['cod_collected_count'] as int? ?? 0,
      codCollectedPaise: json['cod_collected_paise'] as int? ?? 0,
      codPendingCount: json['cod_pending_count'] as int? ?? 0,
      codPendingPaise: json['cod_pending_paise'] as int? ?? 0,
    );
  }
}

class BestSellerModel {
  const BestSellerModel({
    required this.itemName,
    required this.quantitySold,
    required this.revenuePaise,
  });

  final String itemName;
  final int quantitySold;
  final int revenuePaise;

  factory BestSellerModel.fromJson(Map<String, dynamic> json) {
    return BestSellerModel(
      itemName: json['item_name'] as String? ?? '',
      quantitySold: json['quantity_sold'] as int? ?? 0,
      revenuePaise: json['revenue_paise'] as int? ?? 0,
    );
  }
}

class SalesReportModel {
  const SalesReportModel({
    required this.totalOrders,
    required this.totalRevenuePaise,
    required this.dailySales,
    required this.monthlySales,
    required this.ordersByType,
    required this.paymentBreakdown,
    required this.bestSellingItems,
  });

  final int totalOrders;
  final int totalRevenuePaise;
  final List<SalesPointModel> dailySales;
  final List<SalesPointModel> monthlySales;
  final List<SalesPointModel> ordersByType;
  final PaymentBreakdownModel paymentBreakdown;
  final List<BestSellerModel> bestSellingItems;

  factory SalesReportModel.fromJson(Map<String, dynamic> json) {
    final daily = json['daily_sales'] as List<dynamic>? ?? const [];
    final monthly = json['monthly_sales'] as List<dynamic>? ?? const [];
    final byType = json['orders_by_type'] as List<dynamic>? ?? const [];
    final best = json['best_selling_items'] as List<dynamic>? ?? const [];
    return SalesReportModel(
      totalOrders: json['total_orders'] as int? ?? 0,
      totalRevenuePaise: json['total_revenue_paise'] as int? ?? 0,
      dailySales: daily
          .whereType<Map<String, dynamic>>()
          .map((e) => SalesPointModel(
                label: e['date'] as String? ?? '',
                orderCount: e['order_count'] as int? ?? 0,
                revenuePaise: e['revenue_paise'] as int? ?? 0,
              ))
          .toList(),
      monthlySales: monthly
          .whereType<Map<String, dynamic>>()
          .map((e) => SalesPointModel(
                label: e['month'] as String? ?? '',
                orderCount: e['order_count'] as int? ?? 0,
                revenuePaise: e['revenue_paise'] as int? ?? 0,
              ))
          .toList(),
      ordersByType: byType
          .whereType<Map<String, dynamic>>()
          .map((e) => SalesPointModel(
                label: e['order_type'] as String? ?? '',
                orderCount: e['order_count'] as int? ?? 0,
                revenuePaise: e['revenue_paise'] as int? ?? 0,
              ))
          .toList(),
      paymentBreakdown: PaymentBreakdownModel.fromJson(
        json['payment_breakdown'] as Map<String, dynamic>? ?? const {},
      ),
      bestSellingItems:
          best.whereType<Map<String, dynamic>>().map(BestSellerModel.fromJson).toList(),
    );
  }
}
