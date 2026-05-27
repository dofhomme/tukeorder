import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../utils/app_toast.dart';

/// 修改密码对话框。
///
/// - 校验：旧密码非空、新密码 ≥ 6 位、与确认密码一致、与旧密码不同
/// - 提交：`AuthService.changePassword`；成功后弹 toast 并自动关闭
/// - 失败：保留输入，按服务端返回的错误提示
class ChangePasswordDialog {
  ChangePasswordDialog._();

  static Future<void> show(BuildContext context) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ChangePasswordForm(),
    );
  }
}

class _ChangePasswordForm extends StatefulWidget {
  const _ChangePasswordForm();

  @override
  State<_ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends State<_ChangePasswordForm> {
  final _oldCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _submitting = false;
  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;

  @override
  void dispose() {
    _oldCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final oldPwd = _oldCtrl.text.trim();
    final newPwd = _newCtrl.text.trim();
    final confirm = _confirmCtrl.text.trim();
    if (oldPwd.isEmpty || newPwd.isEmpty || confirm.isEmpty) {
      AppToast.info(context, '请填写全部字段');
      return;
    }
    if (newPwd.length < 6) {
      AppToast.info(context, '新密码至少 6 位');
      return;
    }
    if (newPwd == oldPwd) {
      AppToast.info(context, '新密码不能与原密码相同');
      return;
    }
    if (newPwd != confirm) {
      AppToast.info(context, '两次输入的新密码不一致');
      return;
    }
    setState(() => _submitting = true);
    final r = await AuthService.instance.changePassword(
      oldPassword: oldPwd,
      newPassword: newPwd,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (r.ok) {
      AppToast.info(context, '密码已修改');
      Navigator.of(context).pop();
    } else {
      AppToast.error(context, r.error ?? '修改失败');
    }
  }

  InputDecoration _decoration({
    required String label,
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    return InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
      suffixIcon: IconButton(
        icon: Icon(obscure ? Icons.visibility_off : Icons.visibility, size: 20),
        onPressed: onToggle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('修改密码'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _oldCtrl,
              obscureText: _obscureOld,
              textInputAction: TextInputAction.next,
              decoration: _decoration(
                label: '原密码',
                obscure: _obscureOld,
                onToggle: () => setState(() => _obscureOld = !_obscureOld),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _newCtrl,
              obscureText: _obscureNew,
              textInputAction: TextInputAction.next,
              decoration: _decoration(
                label: '新密码（至少 6 位）',
                obscure: _obscureNew,
                onToggle: () => setState(() => _obscureNew = !_obscureNew),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmCtrl,
              obscureText: _obscureConfirm,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: _decoration(
                label: '确认新密码',
                obscure: _obscureConfirm,
                onToggle: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('确认修改'),
        ),
      ],
    );
  }
}
