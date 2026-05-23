import 'package:flutter/material.dart';

import '../models/print_template_settings.dart';

/// 选择打印模版
class PrintTemplateSheet extends StatelessWidget {
  const PrintTemplateSheet({super.key, required this.current});

  final PrintTemplateType current;

  static Future<PrintTemplateType?> show(
    BuildContext context, {
    required PrintTemplateType current,
  }) {
    return showModalBottomSheet<PrintTemplateType>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (_) => PrintTemplateSheet(current: current),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '选择打印模版',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
          ...PrintTemplateType.values.map((t) {
            final selected = t == current;
            return ListTile(
              leading: Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? Theme.of(context).colorScheme.primary : null,
              ),
              title: Text(t.label),
              subtitle: Text(
                t == PrintTemplateType.verticalTable
                    ? '表格式：商品、数量、单价、金额'
                    : '按自定义文本逐行打印',
                style: const TextStyle(fontSize: 12),
              ),
              onTap: () => Navigator.pop(context, t),
            );
          }),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
