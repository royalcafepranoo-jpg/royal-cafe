import '../../models/owner_models.dart';

/// Human-friendly labels for backend order enums, shared by every order screen.

String orderStatusLabel(String status) => switch (status) {
      'PENDING' => 'New',
      'ACCEPTED' => 'Accepted',
      'PREPARING' => 'Preparing',
      'READY' => 'Ready',
      'OUT_FOR_DELIVERY' => 'Out for delivery',
      'DELIVERED' => 'Delivered',
      'COLLECTED' => 'Collected',
      'SERVED' => 'Served',
      'REJECTED' => 'Rejected',
      'CANCELLED' => 'Cancelled',
      _ => _titleCase(status),
    };

String orderTypeLabel(String orderType) => switch (orderType) {
      'DINE_IN' => 'Dine-in',
      'DELIVERY' => 'Delivery',
      'TAKEAWAY' => 'Takeaway',
      _ => _titleCase(orderType),
    };

/// "Dine-in · Table 4", "Delivery", "Takeaway".
String orderChannelLabel(OwnerOrderModel order) {
  final base = orderTypeLabel(order.orderType);
  if (order.orderType == 'DINE_IN' && (order.tableNumber?.isNotEmpty ?? false)) {
    return '$base · ${order.tableNumber}';
  }
  return base;
}

String paymentLabel(String method, String status) {
  return switch ((method, status)) {
    ('COD', 'COD_PENDING') => 'Cash · not collected yet',
    ('COD', 'COD_COLLECTED') => 'Cash · collected',
    (_, 'PAID') => 'Paid online',
    (_, 'PENDING') => 'Online · payment pending',
    (_, 'FAILED') => 'Online · payment failed',
    (_, 'REFUND_PENDING') => 'Refund pending',
    (_, 'REFUNDED') => 'Refunded',
    _ => '${method == 'COD' ? 'Cash' : _titleCase(method)} · ${_titleCase(status)}',
  };
}

/// "Just now", "4 min ago", "1 hr 12 min ago", "2 days ago".
String timeAgo(DateTime from, DateTime now) {
  final diff = now.difference(from);
  if (diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) {
    final mins = diff.inMinutes % 60;
    return mins == 0 ? '${diff.inHours} hr ago' : '${diff.inHours} hr $mins min ago';
  }
  final days = diff.inDays;
  return days == 1 ? '1 day ago' : '$days days ago';
}

/// When the kitchen accepted the order, from status history, falling back to
/// the order's creation time.
DateTime acceptedAt(OwnerOrderModel order) {
  for (final step in order.statusHistory) {
    if (step.toStatus == 'ACCEPTED') return step.createdAt;
  }
  return order.createdAt;
}

/// Minutes left until the promised prep time runs out (negative when late),
/// or null when the order has no prep estimate or is not being cooked.
int? prepMinutesLeft(OwnerOrderModel order, DateTime now) {
  final prep = order.estimatedPrepMinutes;
  if (prep == null) return null;
  if (order.status != 'ACCEPTED' && order.status != 'PREPARING') return null;
  final due = acceptedAt(order).add(Duration(minutes: prep));
  final secondsLeft = due.difference(now).inSeconds;
  return secondsLeft >= 0 ? (secondsLeft / 60).ceil() : -((-secondsLeft) / 60).ceil();
}

/// "Aarav · +919876543210", or just the name for table orders placed
/// without a phone number.
String customerLine(OwnerOrderModel order) =>
    order.hasPhone ? '${order.customerName} · ${order.customerPhone}' : order.customerName;

/// Guests on their 5th visit or later are shown as regulars.
const kRegularFromVisit = 5;

/// "New guest", "2nd visit", "Regular · 7th visit"; null when unknown.
String? visitLabel(int? visitNumber) {
  if (visitNumber == null || visitNumber < 1) return null;
  if (visitNumber == 1) return 'New guest';
  final nth = '$visitNumber${_ordinalSuffix(visitNumber)} visit';
  return visitNumber >= kRegularFromVisit ? 'Regular · $nth' : nth;
}

String _ordinalSuffix(int n) {
  final lastTwo = n % 100;
  if (lastTwo >= 11 && lastTwo <= 13) return 'th';
  return switch (n % 10) {
    1 => 'st',
    2 => 'nd',
    3 => 'rd',
    _ => 'th',
  };
}

String _titleCase(String raw) {
  final words = raw.toLowerCase().split('_').where((w) => w.isNotEmpty);
  final text = words.join(' ');
  return text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
}
