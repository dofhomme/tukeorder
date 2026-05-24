import 'package:flutter/material.dart';

/// 输入或扫描运单号（当前为手动输入，后续可接摄像头扫码）
Future<String?> showTrackingNoDialog(
  BuildContext context, {
  String? initial,
}) async {
  final ctrl = TextEditingController(text: initial ?? '');
  try {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('运单号'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '扫描或手动输入运单号',
            prefixIcon: Icon(Icons.qr_code_scanner),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty) return null;
    return result;
  } finally {
    ctrl.dispose();
  }
}
