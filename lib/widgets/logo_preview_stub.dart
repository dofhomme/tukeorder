import 'package:flutter/material.dart';

Widget buildLogoPreview(String path) =>
    Image.network(path, fit: BoxFit.contain);
