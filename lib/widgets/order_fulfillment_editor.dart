import 'package:flutter/material.dart';

import '../models/order.dart';
import '../services/database_service.dart';
import '../services/order_photo_service.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as logo_preview;

/// 订单详情内：付款 / 拿货 / 送货 状态编辑
class OrderFulfillmentEditor extends StatefulWidget {
  const OrderFulfillmentEditor({
    super.key,
    required this.order,
    required this.onUpdated,
  });

  final Order order;
  final VoidCallback onUpdated;

  @override
  State<OrderFulfillmentEditor> createState() => _OrderFulfillmentEditorState();
}

class _OrderFulfillmentEditorState extends State<OrderFulfillmentEditor> {
  late bool _paid;
  late bool _picked;
  late bool _delivered;
  String? _pickupPath;
  String? _deliveryPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _paid = widget.order.isPaid;
    _picked = widget.order.isPickedUp;
    _delivered = widget.order.isDelivered;
    _pickupPath = widget.order.pickupPhotoPath;
    _deliveryPath = widget.order.deliveryPhotoPath;
  }

  Future<void> _save() async {
    if (widget.order.id == null) return;
    setState(() => _saving = true);
    await DatabaseService.instance.updateOrderFulfillment(
      widget.order.id!,
      isPaid: _paid,
      isPickedUp: _picked,
      isDelivered: _delivered,
      pickupPhotoPath: _pickupPath,
      deliveryPhotoPath: _deliveryPath,
      clearPickupPhoto: _pickupPath == null,
      clearDeliveryPhoto: _deliveryPath == null,
    );
    if (mounted) {
      setState(() => _saving = false);
      widget.onUpdated();
    }
  }

  Future<void> _pickPhoto({required bool pickup, required bool camera}) async {
    final path = await OrderPhotoService.instance.pickAndSave(fromCamera: camera);
    if (path == null) return;
    setState(() {
      if (pickup) {
        _pickupPath = path;
      } else {
        _deliveryPath = path;
      }
    });
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('履约状态', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              FilterChip(
                label: const Text('已付款'),
                selected: _paid,
                onSelected: _saving
                    ? null
                    : (v) async {
                        setState(() => _paid = v);
                        await _save();
                      },
              ),
              FilterChip(
                label: const Text('已拿货'),
                selected: _picked,
                onSelected: _saving
                    ? null
                    : (v) async {
                        setState(() => _picked = v);
                        await _save();
                      },
              ),
              FilterChip(
                label: const Text('已送货'),
                selected: _delivered,
                onSelected: _saving
                    ? null
                    : (v) async {
                        setState(() => _delivered = v);
                        await _save();
                      },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: _saving
                    ? null
                    : () => _pickPhoto(pickup: true, camera: true),
                icon: const Icon(Icons.camera_alt, size: 18),
                label: const Text('拿货照'),
              ),
              TextButton.icon(
                onPressed: _saving
                    ? null
                    : () => _pickPhoto(pickup: false, camera: true),
                icon: const Icon(Icons.local_shipping, size: 18),
                label: const Text('送货照'),
              ),
            ],
          ),
          if (_pickupPath != null || _deliveryPath != null)
            Row(
              children: [
                if (_pickupPath != null) _photoThumb(_pickupPath!, '拿货'),
                if (_deliveryPath != null) _photoThumb(_deliveryPath!, '送货'),
              ],
            ),
        ],
      ),
    );
  }

  Widget _photoThumb(String path, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 64,
              height: 64,
              child: logo_preview.buildLogoPreview(path),
            ),
          ),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }
}

/// 订单列表状态标签
class OrderStatusChips extends StatelessWidget {
  const OrderStatusChips({super.key, required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      children: [
        if (order.isPaid)
          _chip('已付', Colors.green)
        else
          _chip('未付', Colors.orange),
        if (order.isPickedUp) _chip('已拿货', Colors.blue),
        if (order.isDelivered) _chip('已送', Colors.teal),
      ],
    );
  }

  Widget _chip(String t, Color c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withOpacity(0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(t, style: TextStyle(fontSize: 10, color: c)),
    );
  }
}
