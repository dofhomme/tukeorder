import 'package:flutter/material.dart';

import '../screens/tracking_scan_screen.dart';
import '../services/order_photo_service.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as logo_preview;

/// 首页履约：已付款 / 已发货 / 已送货
/// - 已付款：勾选表示已收款
/// - 已发货：点击打开快递单号扫描（可连续扫多个）
/// - 已送货：点击拍照或从相册选择送货凭证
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

  Future<String?> _pickDeliveryPhoto(BuildContext context) async {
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
    if (!context.mounted || action == null) return null;
    switch (action) {
      case 'camera':
        return OrderPhotoService.instance.pickAndSave(fromCamera: true);
      case 'gallery':
        return OrderPhotoService.instance.pickAndSave(fromCamera: false);
      case 'clear':
        onDeliveryPhotoChanged(null);
        onDeliveredChanged(false);
        return null;
      default:
        return null;
    }
  }

  Future<void> _onShippedTap(BuildContext context) async {
    if (!enabled) return;
    final wasShipped = isShipped;
    final prevNos = List<String>.from(trackingNos);
    final result = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => TrackingScanScreen(initial: trackingNos),
      ),
    );
    if (result == null) {
      if (!wasShipped && prevNos.isEmpty) onShippedChanged(false);
      return;
    }
    onTrackingNosChanged(result);
    onShippedChanged(result.isNotEmpty || wasShipped);
  }

  Future<void> _onDeliveredTap(BuildContext context) async {
    if (!enabled) return;
    final hadPhoto =
        deliveryPhotoPath != null && deliveryPhotoPath!.isNotEmpty;
    final path = await _pickDeliveryPhoto(context);
    if (path != null) {
      onDeliveryPhotoChanged(path);
      onDeliveredChanged(true);
    } else if (hadPhoto) {
      onDeliveredChanged(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto =
        deliveryPhotoPath != null && deliveryPhotoPath!.isNotEmpty;
    final shippedLabel = trackingNos.isEmpty
        ? '已发货'
        : '已发货(${trackingNos.length})';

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
        ActionChip(
          avatar: Icon(
            isShipped || trackingNos.isNotEmpty
                ? Icons.check_circle
                : Icons.local_shipping_outlined,
            size: 18,
            color: isShipped || trackingNos.isNotEmpty
                ? Colors.orange.shade800
                : null,
          ),
          label: Text(shippedLabel),
          backgroundColor: isShipped ? Colors.orange.shade100 : null,
          onPressed: enabled ? () => _onShippedTap(context) : null,
        ),
        ActionChip(
          avatar: Icon(
            hasPhoto ? Icons.check_circle : Icons.fact_check_outlined,
            size: 18,
            color: hasPhoto ? Colors.teal.shade800 : null,
          ),
          label: const Text('已送货'),
          backgroundColor: isDelivered ? Colors.teal.shade100 : null,
          onPressed: enabled ? () => _onDeliveredTap(context) : null,
        ),
        if (hasPhoto) _thumb(deliveryPhotoPath!),
        ...trackingNos.map(
          (no) => InputChip(
            label: Text(no, style: const TextStyle(fontSize: 12)),
            onDeleted: enabled
                ? () {
                    final next = List<String>.from(trackingNos)..remove(no);
                    onTrackingNosChanged(next);
                    if (next.isEmpty) onShippedChanged(false);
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
        child: logo_preview.buildLogoPreview(path, width: 36, height: 36),
      ),
    );
  }
}
