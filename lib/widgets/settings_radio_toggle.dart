import 'package:flutter/material.dart';

import '../models/advanced_settings.dart';

import '../config/app_colors.dart';

/// 截图风格：标题 + 红色说明 + 右侧圆形勾选
class SettingsRadioToggle extends StatelessWidget {
  const SettingsRadioToggle({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  static Color get _accent => AppColors.accentRed;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13, color: _accent),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _RadioCircle(checked: value),
          ],
        ),
      ),
    );
  }
}

class _RadioCircle extends StatelessWidget {
  const _RadioCircle({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    if (checked) {
      return Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: SettingsRadioToggle._accent,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.check, color: Colors.white, size: 18),
      );
    }
    return Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Colors.grey.shade400, width: 1.5),
      ),
    );
  }
}

/// 币种单选（截图底部 Wrap 布局）
class SettingsCurrencyPicker extends StatelessWidget {
  const SettingsCurrencyPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final AppCurrency value;
  final ValueChanged<AppCurrency> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '币种',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 12,
            children: AppCurrency.values.map((c) {
              final selected = c == value;
              return InkWell(
                onTap: () => onChanged(c),
                borderRadius: BorderRadius.circular(4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _RadioCircle(checked: selected),
                    const SizedBox(width: 8),
                    Text(c.label, style: const TextStyle(fontSize: 15)),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
