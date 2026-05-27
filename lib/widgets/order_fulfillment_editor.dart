import 'dart:async';

import 'package:flutter/material.dart';

import '../models/order.dart';
import '../services/data_change_notifier.dart';
import '../services/database_service.dart';
import '../services/permission_service.dart';
import '../services/team_service.dart';
import '../utils/tracking_nos_codec.dart';
import 'order_ship_fulfillment_fields.dart';

/// 订单详情内：履约状态编辑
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
  late bool _delivered;
  late List<String> _trackingNos;
  String? _deliveryPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _paid = widget.order.isPaid;
    _shipped = widget.order.isShipped;
    _delivered = widget.order.isDelivered;
    _trackingNos = List<String>.from(widget.order.trackingNos);
    _deliveryPath = widget.order.deliveryPhotoPath;
  }

  Future<void> _save() async {
    if (widget.order.id == null) return;
    setState(() => _saving = true);
    await DatabaseService.instance.updateOrderFulfillment(
      widget.order.id!,
      isPaid: _paid,
      isShipped: _shipped,
      isDelivered: _delivered,
      trackingNosJson: TrackingNosCodec.toDb(_trackingNos),
      trackingNoLegacy: TrackingNosCodec.legacyFirst(_trackingNos),
      deliveryPhotoPath: _deliveryPath,
      clearTrackingNos: _trackingNos.isEmpty,
      clearDeliveryPhoto: _deliveryPath == null,
    );
    final updated = await DatabaseService.instance.getOrderWithItems(
      widget.order.id!,
    );
    if (updated != null) {
      unawaited(TeamService.instance.uploadOrder(updated));
    }
    DataChangeNotifier.instance.orders.bump();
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

  bool get _readOnly => !PermissionService.canEditOrder(
        createdByUserId: widget.order.createdByUserId,
      );

  @override
  Widget build(BuildContext context) {
    final readOnly = _readOnly;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('履约状态', style: TextStyle(fontWeight: FontWeight.bold)),
              if (readOnly) ...[
                const SizedBox(width: 8),
                Text(
                  '（只读）',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          OrderShipFulfillmentFields(
            isPaid: _paid,
            isShipped: _shipped,
            isDelivered: _delivered,
            trackingNos: _trackingNos,
            deliveryPhotoPath: _deliveryPath,
            enabled: !readOnly && !_saving,
            onPaidChanged: (v) => _patch(() async {
              setState(() => _paid = v);
            }),
            onShippedChanged: (v) => _patch(() async {
              setState(() {
                _shipped = v;
                if (!v) _trackingNos = [];
              });
            }),
            onDeliveredChanged: (v) => _patch(() async {
              setState(() {
                _delivered = v;
                if (!v) _deliveryPath = null;
              });
            }),
            onTrackingNosChanged: (nos) => _patch(() async {
              setState(() => _trackingNos = List<String>.from(nos));
            }),
            onDeliveryPhotoChanged: (path) => _patch(() async {
              setState(() => _deliveryPath = path);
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
        if (order.isShipped) _chip('已发货', Colors.orange),
        if (order.isDelivered) _chip('已送货', Colors.teal),
        if (order.trackingNos.isNotEmpty)
          _chip('单号${order.trackingNos.length}', Colors.blue),
      ],
    );
  }

  Widget _chip(String t, Color c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(t, style: TextStyle(fontSize: 10, color: c)),
    );
  }
}
