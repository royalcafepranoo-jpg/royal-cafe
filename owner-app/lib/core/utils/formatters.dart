import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

final _inrFormatter = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

final _inrDecimalFormatter = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

String formatInr(int paise) {
  if (paise % 100 == 0) {
    return _inrFormatter.format(paise / 100);
  }
  return _inrDecimalFormatter.format(paise / 100);
}

String formatOrderTime(DateTime dt) {
  final local = dt.toLocal();
  return DateFormat('hh:mm a · dd MMM').format(local);
}

String extractApiError(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map<String, dynamic>) {
      final errObj = data['error'];
      if (errObj is Map<String, dynamic> && errObj['message'] is String) {
        return errObj['message'] as String;
      }
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError) {
      return 'Cannot reach restaurant server. Check your connection.';
    }
    return error.message ?? 'Network request failed.';
  }
  return error.toString();
}
