import 'package:flutter/material.dart';

import '../screens/tracking_scan_screen.dart';
import '../services/order_photo_service.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as logo_preview;

/// 首页履约：已付款 / 已发货 / 已送货；已发货仅送货照；已发扫描多单号
class OrderShipFulfillmentFields extends StatelessWidget {
  const OrderShipFulfillmentFields({
    super.key,
    required this.isPaid,
    required this.isShipped,
    required this.isDelivered,
    required this.trackingNos,
    required this.deliveryPhotoPath,
    required this.onPaidChanged,
    required this.onShippedChanged,
    required this.onDeliveredChanged,
    required this.onTrackingNosChanged,
    required this.onDeliveryPhotoChanged,
    this.enabled = true,
  });

  final bool isPaid;
  final bool isShipped;
  final bool isDelivered;
  final List<String> trackingNos;
  final String? deliveryPhotoPath;
  final ValueChanged<bool> onPaidChanged;
  final ValueChanged<bool> onShippedChanged;
  final ValueChanged<bool> onDeliveredChanged;
  final ValueChanged<List<String>> onTrackingNosChanged;
  final ValueChanged<String?> onDeliveryPhotoChanged;
  final bool enabled;

  Future<void> _pickDeliveryPhoto(BuildContext context) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('拍照记录送货'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('从相册选择'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            if (deliveryPhotoPath != null)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title:
                    const Text('清除照片', style: TextStyle(color: Colors.red)),
                onTap: () => Navigator.pop(ctx, 'clear'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'camera':
        final path =
            await OrderPhotoService.instance.pickAndSave(fromCamera: true);
        if (path != null) onDeliveryPhotoChanged(path);
      case 'gallery':
        final path =
            await OrderPhotoService.instance.pickAndSave(fromCamera: false);
        if (path != null) onDeliveryPhotoChanged(path);
      case 'clear':
        onDeliveryPhotoChanged(null);
    }
  }

  Future<void> _openScan(BuildContext context) async {
    final result = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => TrackingScanScreen(initial: trackingNos),
      ),
    );
    if (result != null) {
      onTrackingNosChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto =
        deliveryPhotoPath != null && deliveryPhotoPath!.isNotEmpty;

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilterChip(
          label: const Text('已付款'),
          selected: isPaid,
          onSelected: enabled ? onPaidChanged : null,
          selectedColor: Colors.green.shade100,
        ),
        FilterChip(
          label: const Text('已发货'),
          selected: isShipped,
          onSelected: enabled ? onShippedChanged : null,
          selectedColor: Colors.orange.shade100,
        ),
        FilterChip(
          label: const Text('已送货'),
          selected: isDelivered,
          onSelected: enabled ? onDeliveredChanged : null,
          selectedColor: Colors.teal.shade100,
        ),
        ActionChip(
          avatar: Icon(
            trackingNos.isNotEmpty
                ? Icons.check_circle
                : Icons.qr_code_scanner,
            size: 18,
            color: trackingNos.isNotEmpty ? Colors.green : null,
          ),
          label: Text(
            trackingNos.isEmpty ? '已发' : '已发(${trackingNos.length})',
          ),
          onPressed: !enabled ? null : () => _openScan(context),
        ),
        if (isShipped) ...[
          ActionChip(
            avatar: Icon(
              hasPhoto ? Icons.check_circle : Icons.local_shipping_outlined,
              size: 18,
              color: hasPhoto ? Colors.green : null,
            ),
            label: const Text('送货照'),
            onPressed:
                !enabled ? null : () => _pickDeliveryPhoto(context),
          ),
          if (hasPhoto) _thumb(deliveryPhotoPath!),
        ],
        ...trackingNos.map(
          (no) => InputChip(
            label: Text(no, style: const TextStyle(fontSize: 12)),
            onDeleted: enabled
                ? () {
                    final next = List<String>.from(trackingNos)..remove(no);
                    onTrackingNosChanged(next);
                  }
                : null,
          ),
        ),
      ],
    );
  }

  Widget _thumb(String path) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        width: 36,
        height: 36,
        child: logo_preview.buildLogoPreview(path),
      ),
    );
  }
}
