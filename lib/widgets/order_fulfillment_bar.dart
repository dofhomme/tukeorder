import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/sales_sheet_provider.dart';
import '../services/order_photo_service.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as logo_preview;

/// 开单页：付款 / 拿货 / 送货 状态与拍照
class OrderFulfillmentBar extends StatelessWidget {
  const OrderFulfillmentBar({super.key});

  Future<void> _pickPhoto(
    BuildContext context,
    SalesSheetProvider sheet, {
    required bool pickup,
    required bool fromCamera,
  }) async {
    final path = await OrderPhotoService.instance.pickAndSave(
      fromCamera: fromCamera,
    );
    if (path == null) return;
    if (!context.mounted) return;
    if (pickup) {
      sheet.setPickupPhotoPath(path);
    } else {
      sheet.setDeliveryPhotoPath(path);
    }
  }

  Future<void> _showPhotoOptions(
    BuildContext context,
    SalesSheetProvider sheet, {
    required bool pickup,
  }) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: Text(pickup ? '拍照记录拿货' : '拍照记录送货'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('从相册选择'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            if ((pickup ? sheet.pickupPhotoPath : sheet.deliveryPhotoPath) !=
                null)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('清除照片', style: TextStyle(color: Colors.red)),
                onTap: () => Navigator.pop(ctx, 'clear'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'camera':
        await _pickPhoto(context, sheet, pickup: pickup, fromCamera: true);
      case 'gallery':
        await _pickPhoto(context, sheet, pickup: pickup, fromCamera: false);
      case 'clear':
        if (pickup) {
          sheet.setPickupPhotoPath(null);
        } else {
          sheet.setDeliveryPhotoPath(null);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<SalesSheetProvider>(
      builder: (context, sheet, _) {
        return Material(
          color: const Color(0xFFF5F7FA),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  label: const Text('已付款'),
                  selected: sheet.isPaid,
                  onSelected: sheet.setIsPaid,
                  selectedColor: Colors.green.shade100,
                ),
                FilterChip(
                  label: const Text('已拿货'),
                  selected: sheet.isPickedUp,
                  onSelected: sheet.setIsPickedUp,
                  selectedColor: Colors.blue.shade100,
                ),
                FilterChip(
                  label: const Text('已送货'),
                  selected: sheet.isDelivered,
                  onSelected: sheet.setIsDelivered,
                  selectedColor: Colors.orange.shade100,
                ),
                ActionChip(
                  avatar: Icon(
                    sheet.pickupPhotoPath != null
                        ? Icons.check_circle
                        : Icons.camera_alt_outlined,
                    size: 18,
                    color: sheet.pickupPhotoPath != null
                        ? Colors.green
                        : null,
                  ),
                  label: const Text('拿货照'),
                  onPressed: () => _showPhotoOptions(context, sheet, pickup: true),
                ),
                ActionChip(
                  avatar: Icon(
                    sheet.deliveryPhotoPath != null
                        ? Icons.check_circle
                        : Icons.local_shipping_outlined,
                    size: 18,
                    color: sheet.deliveryPhotoPath != null
                        ? Colors.green
                        : null,
                  ),
                  label: const Text('送货照'),
                  onPressed: () =>
                      _showPhotoOptions(context, sheet, pickup: false),
                ),
                if (sheet.pickupPhotoPath != null)
                  _thumb(sheet.pickupPhotoPath!),
                if (sheet.deliveryPhotoPath != null)
                  _thumb(sheet.deliveryPhotoPath!),
              ],
            ),
          ),
        );
      },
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
