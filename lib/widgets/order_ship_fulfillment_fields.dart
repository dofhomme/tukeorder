import 'package:flutter/material.dart';

import '../models/ship_mode.dart';
import '../services/order_photo_service.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as logo_preview;
import '../widgets/tracking_no_dialog.dart';

/// 发货履约 UI：已付款、已发货、运送/已发、运单号/送货照
class OrderShipFulfillmentFields extends StatelessWidget {
  const OrderShipFulfillmentFields({
    super.key,
    required this.isPaid,
    required this.isShipped,
    required this.shipMode,
    required this.trackingNo,
    required this.deliveryPhotoPath,
    required this.onPaidChanged,
    required this.onShippedChanged,
    required this.onShipModeChanged,
    required this.onTrackingNoChanged,
    required this.onDeliveryPhotoChanged,
    this.enabled = true,
  });

  final bool isPaid;
  final bool isShipped;
  final ShipMode? shipMode;
  final String? trackingNo;
  final String? deliveryPhotoPath;
  final ValueChanged<bool> onPaidChanged;
  final ValueChanged<bool> onShippedChanged;
  final ValueChanged<ShipMode> onShipModeChanged;
  final ValueChanged<String?> onTrackingNoChanged;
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
        final path = await OrderPhotoService.instance
            .pickAndSave(fromCamera: true);
        if (path != null) onDeliveryPhotoChanged(path);
      case 'gallery':
        final path = await OrderPhotoService.instance
            .pickAndSave(fromCamera: false);
        if (path != null) onDeliveryPhotoChanged(path);
      case 'clear':
        onDeliveryPhotoChanged(null);
    }
  }

  Future<void> _enterTrackingNo(BuildContext context) async {
    final no = await showTrackingNoDialog(context, initial: trackingNo);
    if (no != null) onTrackingNoChanged(no);
  }

  @override
  Widget build(BuildContext context) {
    final hasTracking = trackingNo != null && trackingNo!.isNotEmpty;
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
        if (isShipped) ...[
          ChoiceChip(
            label: const Text('运送'),
            selected: shipMode == ShipMode.transport,
            onSelected: enabled
                ? (v) {
                    if (v) onShipModeChanged(ShipMode.transport);
                  }
                : null,
            selectedColor: Colors.blue.shade100,
          ),
          ChoiceChip(
            label: const Text('已发'),
            selected: shipMode == ShipMode.sent,
            onSelected: enabled
                ? (v) {
                    if (v) onShipModeChanged(ShipMode.sent);
                  }
                : null,
            selectedColor: Colors.teal.shade100,
          ),
          ActionChip(
            avatar: Icon(
              hasTracking ? Icons.check_circle : Icons.qr_code_scanner,
              size: 18,
              color: hasTracking ? Colors.green : null,
            ),
            label: Text(hasTracking ? '单号:$trackingNo' : '扫描单号'),
            onPressed: !enabled
                ? null
                : () {
                    if (hasPhoto) {
                      onDeliveryPhotoChanged(null);
                    }
                    _enterTrackingNo(context);
                  },
          ),
          ActionChip(
            avatar: Icon(
              hasPhoto ? Icons.check_circle : Icons.local_shipping_outlined,
              size: 18,
              color: hasPhoto ? Colors.green : null,
            ),
            label: const Text('送货照'),
            onPressed: !enabled
                ? null
                : () {
                    if (hasTracking) {
                      onTrackingNoChanged(null);
                    }
                    _pickDeliveryPhoto(context);
                  },
          ),
          if (hasPhoto) _thumb(deliveryPhotoPath!),
        ],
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
