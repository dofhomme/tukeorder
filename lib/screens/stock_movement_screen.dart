import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/stock_movement.dart';
import '../services/stock_service.dart';
import '../utils/db_load_helper.dart';
import '../widgets/app_page_ui.dart';

/// 出入库记录
class StockMovementScreen extends StatefulWidget {
  const StockMovementScreen({super.key});

  @override
  State<StockMovementScreen> createState() => _StockMovementScreenState();
}

class _StockMovementScreenState extends State<StockMovementScreen> {
  List<StockMovement> _list = [];
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await runDbLoad(
      () => StockService.instance.recentMovements(limit: 300),
      fallback: <StockMovement>[],
    );
    if (!mounted) return;
    setState(() {
      _list = result.data;
      _loadError = result.error;
      _loading = false;
    });
  }

  Color _typeColor(StockMovementType t) {
    switch (t) {
      case StockMovementType.stockIn:
        return Colors.green;
      case StockMovementType.stockOut:
        return Colors.orange;
      case StockMovementType.orderOut:
        return Colors.blue;
      case StockMovementType.orderReturn:
        return Colors.green;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('出入库记录'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!),
                      const SizedBox(height: 12),
                      TextButton(onPressed: _load, child: const Text('重试')),
                    ],
                  ),
                )
              : _list.isEmpty
                  ? const Center(child: Text('暂无出入库记录'))
              : AppListBody(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: _list.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final m = _list[i];
                          final inbound = m.type == StockMovementType.stockIn ||
                              m.type == StockMovementType.orderReturn;
                          final sign = inbound ? '+' : '-';
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  _typeColor(m.type).withValues(alpha: 0.15),
                              child: Icon(
                                inbound
                                    ? Icons.arrow_downward
                                    : Icons.arrow_upward,
                                color: _typeColor(m.type),
                                size: 20,
                              ),
                            ),
                            title: Text(m.productName),
                            subtitle: Text(
                              '${m.type.label}  $sign${m.quantity}'
                              '${m.stockAfter != null ? '  → 库存 ${m.stockAfter}' : ''}'
                              '${m.orderNo != null ? '\n单号 ${m.orderNo}' : ''}'
                              '${m.remark != null && m.remark!.isNotEmpty ? '\n${m.remark}' : ''}',
                            ),
                            isThreeLine: true,
                            trailing: Text(
                              DateFormat('MM-dd HH:mm').format(m.createdAt),
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
    );
  }
}
