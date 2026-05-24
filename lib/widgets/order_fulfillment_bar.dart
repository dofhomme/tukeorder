import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/sales_sheet_provider.dart';
import 'order_ship_fulfillment_fields.dart';

/// 开单页：付款 / 发货 / 送货 / 已发扫描
class OrderFulfillmentBar extends StatelessWidget {
  const OrderFulfillmentBar({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<SalesSheetProvider>(
      builder: (context, sheet, _) {
        return Material(
          color: const Color(0xFFF5F7FA),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: OrderShipFulfillmentFields(
              isPaid: sheet.isPaid,
              isShipped: sheet.isShipped,
              isDelivered: sheet.isDelivered,
              trackingNos: sheet.trackingNos,
              deliveryPhotoPath: sheet.deliveryPhotoPath,
              onPaidChanged: sheet.setIsPaid,
              onShippedChanged: sheet.setIsShipped,
              onDeliveredChanged: sheet.setIsDelivered,
              onTrackingNosChanged: sheet.setTrackingNos,
              onDeliveryPhotoChanged: sheet.setDeliveryPhotoPath,
            ),
          ),
        );
      },
    );
  }
}
