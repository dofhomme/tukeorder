import 'dart:io';

import 'package:flutter/material.dart';

Widget buildLogoPreview(String path) =>
    Image.file(File(path), fit: BoxFit.contain);
