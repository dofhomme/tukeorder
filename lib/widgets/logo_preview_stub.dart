import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kWebLogoB64 = 'shop.logo.base64';
const _kWebLogoPath = 'web://shop_logo.jpg';

Widget buildLogoPreview(
  String path, {
  double? width,
  double? height,
}) {
  final w = width ?? 56;
  final h = height ?? 56;
  if (path.startsWith('blob:') ||
      path.startsWith('http://') ||
      path.startsWith('https://')) {
    return Image.network(
      path,
      width: w,
      height: h,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => Icon(
        Icons.broken_image_outlined,
        size: w * 0.5,
        color: Colors.grey,
      ),
    );
  }
  if (path == _kWebLogoPath) {
    return FutureBuilder<String?>(
      future: SharedPreferences.getInstance()
          .then((p) => p.getString(_kWebLogoB64)),
      builder: (context, snap) {
        final b64 = snap.data;
        if (b64 == null || b64.isEmpty) {
          return Icon(Icons.image_outlined, size: w * 0.45, color: Colors.grey);
        }
        try {
          return Image.memory(
            base64Decode(b64),
            width: w,
            height: h,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(
              Icons.broken_image_outlined,
              size: w * 0.5,
              color: Colors.grey,
            ),
          );
        } catch (_) {
          return Icon(Icons.broken_image_outlined, size: w * 0.5, color: Colors.grey);
        }
      },
    );
  }
  return SizedBox(
    width: w,
    height: h,
    child: Icon(Icons.image_outlined, size: w * 0.45, color: Colors.grey),
  );
}
