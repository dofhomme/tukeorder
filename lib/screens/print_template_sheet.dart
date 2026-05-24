import 'package:flutter/material.dart';

import '../models/print_template_settings.dart';
import '../widgets/receipt_template_preview.dart';

/// 选择打印模版（2×2 网格，与参考 App 一致）
class PrintTemplateSheet extends StatelessWidget {
  const PrintTemplateSheet({super.key, required this.current});

  final PrintTemplateType current;

  static Future<PrintTemplateType?> show(
    BuildContext context, {
    required PrintTemplateType current,
  }) {
    return showModalBottomSheet<PrintTemplateType>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (_) => PrintTemplateSheet(current: current),
    );
  }

  @override
  Widget build(BuildContext context) {
    const types = PrintTemplateType.values;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '选择打印模板',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 0.72,
              children: types.map((t) {
                final selected = t == current;
                return _TemplateCard(
                  type: t,
                  selected: selected,
                  onTap: () => Navigator.pop(context, t),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final PrintTemplateType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: selected ? const Color(0xFF2196F3) : Colors.grey.shade300,
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
          color: Colors.white,
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 28),
              child: ReceiptTemplatePreview(
                settings: PrintTemplateSettings(template: type),
                compact: true,
                mini: true,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(6),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (type.isDefault) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2196F3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: const Text(
                          '默认',
                          style: TextStyle(color: Colors.white, fontSize: 9),
                        ),
                      ),
                    ],
                    Text(
                      type.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            selected ? FontWeight.bold : FontWeight.normal,
                        color: selected
                            ? const Color(0xFF2196F3)
                            : Colors.black87,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (selected)
              const Positioned(
                top: 4,
                right: 4,
                child: Icon(
                  Icons.check_circle,
                  color: Color(0xFF2196F3),
                  size: 18,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
