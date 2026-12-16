class OwnerUser {
  const OwnerUser({
    required this.id,
    required this.restaurantId,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.role,
    required this.isActive,
  });

  final String id;
  final String restaurantId;
  final String fullName;
  final String email;
  final String? phone;
  final String role;
  final bool isActive;

  factory OwnerUser.fromJson(Map<String, dynamic> json) {
    return OwnerUser(
      id: json['id'] as String,
      restaurantId: json['restaurant_id'] as String,
      fullName: json['full_name'] as String,
      email: json['email'] as String,
      phone: json['phone'] as String?,
      role: json['role'] as String,
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}

class DashboardSummary {
  const DashboardSummary({
    required this.todayOrdersCount,
    required this.todaySalesPaise,
    required this.pendingCount,
    required this.preparingCount,
    required this.readyCount,
    required this.completedCount,
    required this.cancelledOrRejectedCount,
  });

  final int todayOrdersCount;
  final int todaySalesPaise;
  final int pendingCount;
  final int preparingCount;
  final int readyCount;
  final int completedCount;
  final int cancelledOrRejectedCount;

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    return DashboardSummary(
      todayOrdersCount: json['today_orders_count'] as int? ?? 0,
      todaySalesPaise: json['today_sales_paise'] as int? ?? 0,
      pendingCount: json['pending_count'] as int? ?? 0,
      preparingCount: json['preparing_count'] as int? ?? 0,
      readyCount: json['ready_count'] as int? ?? 0,
      completedCount: json['completed_count'] as int? ?? 0,
      cancelledOrRejectedCount: json['cancelled_or_rejected_count'] as int? ?? 0,
    );
  }
}

class OrderAddonSnapshot {
  const OrderAddonSnapshot({required this.name, required this.pricePaise});
  final String name;
  final int pricePaise;

  factory OrderAddonSnapshot.fromJson(Map<String, dynamic> json) {
    return OrderAddonSnapshot(
      name: json['name'] as String? ?? '',
      pricePaise: json['price_paise'] as int? ?? 0,
    );
  }
}

class OrderItemModel {
  const OrderItemModel({
    required this.id,
    required this.itemNameSnapshot,
    required this.variantNameSnapshot,
    required this.unitPricePaise,
    required this.addons,
    required this.quantity,
    required this.lineTotalPaise,
    required this.specialInstructions,
  });

  final String id;
  final String itemNameSnapshot;
  final String? variantNameSnapshot;
  final int unitPricePaise;
  final List<OrderAddonSnapshot> addons;
  final int quantity;
  final int lineTotalPaise;
  final String? specialInstructions;

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    final rawAddons = json['addons_snapshot'] as List<dynamic>? ?? const [];
    return OrderItemModel(
      id: json['id'] as String,
      itemNameSnapshot: json['item_name_snapshot'] as String,
      variantNameSnapshot: json['variant_name_snapshot'] as String?,
      unitPricePaise: json['unit_price_paise'] as int? ?? 0,
      addons: rawAddons
          .whereType<Map<String, dynamic>>()
          .map(OrderAddonSnapshot.fromJson)
          .toList(),
      quantity: json['quantity'] as int? ?? 1,
      lineTotalPaise: json['line_total_paise'] as int? ?? 0,
      specialInstructions: json['special_instructions'] as String?,
    );
  }
}

class OrderStatusStepModel {
  const OrderStatusStepModel({
    required this.id,
    required this.fromStatus,
    required this.toStatus,
    required this.note,
    required this.createdAt,
  });

  final String id;
  final String? fromStatus;
  final String toStatus;
  final String? note;
  final DateTime createdAt;

  factory OrderStatusStepModel.fromJson(Map<String, dynamic> json) {
    return OrderStatusStepModel(
      id: json['id'] as String,
      fromStatus: json['from_status'] as String?,
      toStatus: json['to_status'] as String,
      note: json['note'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

class OwnerOrderModel {
  const OwnerOrderModel({
    required this.id,
    required this.orderNumber,
    required this.orderType,
    required this.status,
    required this.customerName,
    required this.customerPhone,
    required this.tableNumber,
    required this.deliveryAddressSnapshot,
    required this.subtotalPaise,
    required this.taxPaise,
    required this.deliveryFeePaise,
    required this.discountPaise,
    required this.totalPaise,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.specialInstructions,
    required this.estimatedPrepMinutes,
    required this.rejectionReason,
    required this.createdAt,
    required this.items,
    required this.statusHistory,
    this.visitNumber,
  });

  final String id;
  final String orderNumber;
  final String orderType;
  final String status;
  final String customerName;
  /// Empty for table orders placed without a phone number.
  final String customerPhone;

  bool get hasPhone => customerPhone.trim().isNotEmpty;

  /// Which visit this is for the guest (1 = first time), or null when the
  /// guest can't be recognised.
  final int? visitNumber;
  final String? tableNumber;
  final Map<String, dynamic>? deliveryAddressSnapshot;
  final int subtotalPaise;
  final int taxPaise;
  final int deliveryFeePaise;
  final int discountPaise;
  final int totalPaise;
  final String paymentMethod;
  final String paymentStatus;
  final String? specialInstructions;
  final int? estimatedPrepMinutes;
  final String? rejectionReason;
  final DateTime createdAt;
  final List<OrderItemModel> items;
  final List<OrderStatusStepModel> statusHistory;

  double? get deliveryLatitude =>
      (deliveryAddressSnapshot?['latitude'] as num?)?.toDouble();

  double? get deliveryLongitude =>
      (deliveryAddressSnapshot?['longitude'] as num?)?.toDouble();

  bool get hasDeliveryCoordinates =>
      deliveryLatitude != null && deliveryLongitude != null;

  String? get deliveryPlaceName {
    final raw = (deliveryAddressSnapshot?['delivery_place'] as String?)?.trim();
    return (raw != null && raw.isNotEmpty) ? raw : deliveryZoneName;
  }

  String? get deliveryZoneName {
    final raw = (deliveryAddressSnapshot?['zone_name'] as String?)?.trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  String get formattedDeliveryAddress {
    final addr = deliveryAddressSnapshot;
    if (addr == null) return 'Delivery address not provided';
    final parts = <String>[
      if ((addr['address_line1'] as String?)?.isNotEmpty ?? false) addr['address_line1'] as String,
      if ((addr['address_line2'] as String?)?.isNotEmpty ?? false) addr['address_line2'] as String,
      if ((addr['landmark'] as String?)?.isNotEmpty ?? false) 'Near ${addr['landmark']}',
      if ((addr['city'] as String?)?.isNotEmpty ?? false) addr['city'] as String,
      if ((addr['pincode'] as String?)?.isNotEmpty ?? false) addr['pincode'] as String,
    ];
    return parts.isEmpty ? 'Delivery address pinned' : parts.join(', ');
  }

  factory OwnerOrderModel.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    final rawHistory = json['status_history'] as List<dynamic>? ?? const [];
    return OwnerOrderModel(
      id: json['id'] as String,
      orderNumber: json['order_number'] as String,
      orderType: json['order_type'] as String,
      status: json['status'] as String,
      customerName: json['customer_name'] as String,
      customerPhone: json['customer_phone'] as String? ?? '',
      visitNumber: json['visit_number'] as int?,
      tableNumber: json['table_number'] as String?,
      deliveryAddressSnapshot: json['delivery_address_snapshot'] as Map<String, dynamic>?,
      subtotalPaise: json['subtotal_paise'] as int? ?? 0,
      taxPaise: json['tax_paise'] as int? ?? 0,
      deliveryFeePaise: json['delivery_fee_paise'] as int? ?? 0,
      discountPaise: json['discount_paise'] as int? ?? 0,
      totalPaise: json['total_paise'] as int? ?? 0,
      paymentMethod: json['payment_method'] as String,
      paymentStatus: json['payment_status'] as String,
      specialInstructions: json['special_instructions'] as String?,
      estimatedPrepMinutes: json['estimated_prep_minutes'] as int?,
      rejectionReason: json['rejection_reason'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      items: rawItems.whereType<Map<String, dynamic>>().map(OrderItemModel.fromJson).toList(),
      statusHistory: rawHistory
          .whereType<Map<String, dynamic>>()
          .map(OrderStatusStepModel.fromJson)
          .toList(),
    );
  }
}
