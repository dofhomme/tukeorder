import 'package:flutter/material.dart';

import '../models/order.dart';
import '../models/ship_mode.dart';
import '../services/database_service.dart';
import 'order_ship_fulfillment_fields.dart';

/// 订单详情内：付款 / 发货 状态编辑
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
  late bool _shipped;
  ShipMode? _shipMode;
  String? _trackingNo;
  String? _deliveryPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _paid = widget.order.isPaid;
    _shipped = widget.order.isShipped;
    _shipMode = widget.order.shipMode;
    _trackingNo = widget.order.trackingNo;
    _deliveryPath = widget.order.deliveryPhotoPath;
  }

  Future<void> _save() async {
    if (widget.order.id == null) return;
    setState(() => _saving = true);
    await DatabaseService.instance.updateOrderFulfillment(
      widget.order.id!,
      isPaid: _paid,
      isShipped: _shipped,
      shipMode: _shipMode?.dbValue,
      trackingNo: _trackingNo,
      deliveryPhotoPath: _deliveryPath,
      clearShipMode: !_shipped || _shipMode == null,
      clearTrackingNo: _trackingNo == null,
      clearDeliveryPhoto: _deliveryPath == null,
    );
    if (mounted) {
      setState(() => _saving = false);
      widget.onUpdated();
    }
  }

  Future<void> _patch(Future<void> Function() action) async {
    if (_saving) return;
    await action();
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
          OrderShipFulfillmentFields(
            isPaid: _paid,
            isShipped: _shipped,
            shipMode: _shipMode,
            trackingNo: _trackingNo,
            deliveryPhotoPath: _deliveryPath,
            enabled: !_saving,
            onPaidChanged: (v) => _patch(() async {
              setState(() => _paid = v);
            }),
            onShippedChanged: (v) => _patch(() async {
              setState(() {
                _shipped = v;
                if (!v) {
                  _shipMode = null;
                  _trackingNo = null;
                  _deliveryPath = null;
                } else {
                  _shipMode ??= ShipMode.transport;
                }
              });
            }),
            onShipModeChanged: (m) => _patch(() async {
              setState(() {
                _shipMode = m;
                if (m == ShipMode.transport) {
                  _deliveryPath = null;
                } else {
                  _trackingNo = null;
                }
              });
            }),
            onTrackingNoChanged: (no) => _patch(() async {
              setState(() {
                _trackingNo = no;
                if (no != null) {
                  _deliveryPath = null;
                  _shipMode ??= ShipMode.transport;
                }
              });
            }),
            onDeliveryPhotoChanged: (path) => _patch(() async {
              setState(() {
                _deliveryPath = path;
                if (path != null) {
                  _trackingNo = null;
                  _shipMode ??= ShipMode.sent;
                }
              });
            }),
          ),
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
        if (order.isShipped) _chip(order.shipStatusLabel, Colors.teal),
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
