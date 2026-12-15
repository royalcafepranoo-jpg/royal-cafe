import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../theme/app_theme.dart';

/// Rounded dish photo with the Royal logo as placeholder and error fallback.
class DishThumbnail extends StatelessWidget {
  const DishThumbnail({
    super.key,
    required this.imageUrl,
    this.size = 64,
    this.width,
    this.height,
    this.radius = 12,
  });

  final String? imageUrl;
  final double size;
  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = AppConfig.mediaUrl(imageUrl);
    final w = width ?? size;
    final h = height ?? size;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = w.isFinite ? (w * dpr).round() : null;
    final logoPadding = h.isFinite ? h * 0.12 : 8.0;

    Widget logo() => Container(
          color: AppColors.goldSoft,
          alignment: Alignment.center,
          padding: EdgeInsets.all(logoPadding),
          child: ClipOval(
            child: Image.asset('assets/images/royal_logo.jpg', fit: BoxFit.cover),
          ),
        );

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: w,
        height: h,
        child: url == null
            ? logo()
            : Image.network(
                url,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                errorBuilder: (context, error, stackTrace) => logo(),
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : Container(color: AppColors.goldSoft),
              ),
      ),
    );
  }
}
