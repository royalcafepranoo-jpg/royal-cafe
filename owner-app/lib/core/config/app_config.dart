class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://royal-cafe-api.onrender.com/api/v1',
  );

  static String get normalizedApiBaseUrl =>
      apiBaseUrl.endsWith('/') ? apiBaseUrl.substring(0, apiBaseUrl.length - 1) : apiBaseUrl;

  static String ownerOrdersWsUrl(String accessToken) {
    final base = normalizedApiBaseUrl;
    final wsBase = base.startsWith('https://')
        ? base.replaceFirst('https://', 'wss://')
        : base.replaceFirst('http://', 'ws://');
    return '$wsBase/ws/owner/orders?token=${Uri.encodeQueryComponent(accessToken)}';
  }

  /// Backend origin without the /api/v1 suffix, for media like /uploads/....
  static String get backendOrigin {
    final base = normalizedApiBaseUrl;
    final idx = base.indexOf('/api/');
    return idx == -1 ? base : base.substring(0, idx);
  }

  /// Network URL for a dish image, or null when the app should show the logo.
  /// Web-only bundled assets (/images/...) are not reachable from the app.
  static String? mediaUrl(String? path) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    if (path.startsWith('/uploads/') || path.startsWith('/menu-photos/')) {
      return '$backendOrigin$path';
    }
    return null;
  }
}
