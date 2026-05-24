import 'dart:io';

import 'package:flutter/material.dart';

Widget buildLogoPreview(
  String path, {
  double? width,
  double? height,
}) =>
    Image.file(
      File(path),
      width: width,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Icon(
        Icons.broken_image_outlined,
        size: (width != null && height != null)
            ? (width < height ? width : height) * 0.5
            : 32,
        color: Colors.grey,
      ),
    );
