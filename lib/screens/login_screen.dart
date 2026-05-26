import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_colors.dart';
import '../config/app_config.dart';
import '../providers/auth_provider.dart';
import '../services/auth_service.dart';
import '../services/app_version_service.dart';
import '../utils/app_update_trigger.dart';
import '../widgets/app_page_ui.dart';
import '../utils/app_toast.dart';

/// 未登录时全屏登录页（退出账号后只能停留在此页）。
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phoneCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  bool _registerMode = false;
  bool _busy = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _prefillSavedPhone();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateTrigger.schedule(onStartup: true);
    });
  }

  Future<void> _prefillSavedPhone() async {
    final phone = await AuthService.instance.loggedInPhone;
    if (!mounted || phone == null || phone.isEmpty) return;
    _phoneCtrl.text = phone;
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final phone = _phoneCtrl.text.trim();
    final pwd = _pwdCtrl.text;
    if (phone.isEmpty || pwd.isEmpty) {
      _toast('请输入手机号和密码');
      return;
    }
    if (phone.length < 11) {
      _toast('请输入11位手机号');
      return;
    }
    if (pwd.length < 6) {
      _toast('密码至少 6 位');
      return;
    }
    setState(() => _busy = true);
    final auth = context.read<AuthProvider>();
    final r = _registerMode
        ? await auth.register(phone: phone, password: pwd)
        : await auth.login(phone: phone, password: pwd);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      _toast(r.error ?? '失败');
    } else if (r.error != null && r.error!.trim().isNotEmpty) {
      _toast(r.error!);
    }
  }

  void _toast(String msg) {
    AppToast.info(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBg,
      body: Column(
        children: [
          const AppBrandHeader(title: AppConfig.appName),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Consumer<AuthProvider>(
                    builder: (_, auth, __) {
                      final notice = auth.logoutNotice;
                      if (notice == null || notice.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Material(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  color: Colors.orange.shade800,
                                  size: 22,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    notice,
                                    style: TextStyle(
                                      color: Colors.orange.shade900,
                                      fontSize: 14,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  Center(
                    child: Image.asset(
                      'assets/images/login_logo.png',
                      height: 72,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: '手机号',
                      prefixIcon: Icon(Icons.phone_android),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _pwdCtrl,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: '密码',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure ? Icons.visibility_off : Icons.visibility,
                        ),
                        onPressed: () =>
                            setState(() => _obscure = !_obscure),
                      ),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: _busy
                        ? const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 22,
                                height: 22,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              ),
                              SizedBox(width: 12),
                              Text('正在登录并同步云端…'),
                            ],
                          )
                        : Text(_registerMode ? '商铺注册' : '登录'),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _registerMode = !_registerMode),
                    child: Text(
                      _registerMode
                          ? '已有账号？去登录'
                          : '老板首次使用？商铺注册',
                    ),
                  ),
                  if (!_registerMode)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '员工账号由老板在「我的团队」创建，请直接登录',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                          height: 1.4,
                        ),
                      ),
                    ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Text(
                '© ${DateTime.now().year} ${AppConfig.author} 版权所有  '
                '${AppVersionService.versionFullDisplay}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
