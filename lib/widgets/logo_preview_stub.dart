import 'package:flutter/material.dart';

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
  return SizedBox(
    width: w,
    height: h,
    child: Icon(Icons.image_outlined, size: w * 0.45, color: Colors.grey),
  );
}
