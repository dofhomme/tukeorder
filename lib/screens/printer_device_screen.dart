import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/print_template_settings.dart';
import '../widgets/logo_preview_stub.dart'
    if (dart.library.io) '../widgets/logo_preview_io.dart' as img_preview;
import '../providers/printer_provider.dart';
import '../services/payment_qr_service.dart';
import '../services/print_template_service.dart';
import '../services/printer/printer.dart';
import '../utils/formatters.dart';
import '../utils/permission_helper.dart';
import '../utils/platform_helper.dart';
import '../widgets/receipt_template_preview.dart';
import 'payment_qr_scan_screen.dart';
import 'print_template_sheet.dart';

/// 连接蓝牙打印机
class PrinterDeviceScreen extends StatefulWidget {
  const PrinterDeviceScreen({super.key});

  @override
  State<PrinterDeviceScreen> createState() => _PrinterDeviceScreenState();
}

class _PrinterDeviceScreenState extends State<PrinterDeviceScreen> {
  final PrinterService _service = Printer.instance;
  PrinterDevice? _selected;
  int _paperWidth = 58;
  bool _scanning = false;
  bool _connecting = false;
  bool _testPrinting = false;
  String? _statusMsg;

  @override
  void initState() {
    super.initState();
    _loadPaperWidth();
    _checkAndScan();
  }

  Future<void> _loadPaperWidth() async {
    final mm = await _service.paperWidth();
    if (mounted) setState(() => _paperWidth = mm);
  }

  Future<void> _checkAndScan() async {
    if (PlatformHelper.isDemoMode) {
      setState(() => _statusMsg = '当前为电脑预览模式，仅显示演示打印机。真机请安装 APK 测试。');
      await _service.startScan();
      return;
    }
    setState(() {
      _scanning = true;
      _statusMsg = '正在扫描…（含系统已配对设备）';
    });
    if (PlatformHelper.isMobile) {
      final ok = await PermissionHelper.requestBluetoothPermissions();
      if (!ok && mounted) {
        setState(() {
          _scanning = false;
          _statusMsg = _service.scanHint ??
              '未授予蓝牙权限。请打开「附近设备/蓝牙」和定位（Android 11 及以下）';
        });
        return;
      }
    }
    await _service.startScan(timeout: const Duration(seconds: 12));
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _statusMsg = _service.scanHint;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('连接打印机'),
        actions: [
          StreamBuilder<bool>(
            stream: _service.isScanning,
            initialData: false,
            builder: (_, snap) => IconButton(
              icon: Icon(snap.data == true ? Icons.stop : Icons.refresh),
              onPressed: () async {
                if (snap.data == true) {
                  await _service.stopScan();
                } else {
                  await _checkAndScan();
                }
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _connectionBar(),
          _paperWidthBar(),
          const Divider(height: 1),
          if (_statusMsg != null && _statusMsg!.isNotEmpty) ...[
            Material(
              color: Colors.orange.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _statusMsg!,
                  style: TextStyle(fontSize: 13, color: Colors.orange.shade900),
                ),
              ),
            ),
          ],
          if (!PlatformHelper.isDemoMode)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(
                PlatformHelper.isWindows
                    ? '请先在 Windows 设置 → 蓝牙 中配对打印机（PIN 常见 0000），再在本页刷新。'
                    : '便携开单机请先在手机「设置→蓝牙」配对（PIN 常见 0000），再在本页刷新。',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Wrap(
              spacing: 4,
              children: [
                if (!PlatformHelper.isWindows)
                  TextButton.icon(
                    onPressed: openAppSettings,
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('应用权限'),
                  ),
                if (PlatformHelper.isWindows)
                  TextButton.icon(
                    onPressed: _openWindowsBluetoothSettings,
                    icon: const Icon(Icons.settings_bluetooth, size: 18),
                    label: const Text('打开 Windows 蓝牙设置'),
                  ),
                if (!PlatformHelper.isDemoMode)
                  TextButton.icon(
                    onPressed: _showPairingHelp,
                    icon: const Icon(Icons.bluetooth, size: 18),
                    label: const Text('如何配对'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<PrinterDevice>>(
              stream: _service.scanResults,
              initialData: const [],
              builder: (_, snap) {
                final list = snap.data ?? const [];
                if (list.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.bluetooth_searching,
                              size: 48, color: Colors.grey.shade400),
                          const SizedBox(height: 16),
                          const Text(
                            '未发现设备',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            PlatformHelper.isDemoMode
                                ? '当前平台无真实打印通道\n请使用 Android APK 或 Windows 安装包'
                                : (PlatformHelper.isWindows
                                    ? '1. 打印机开机、进入配对模式\n'
                                        '2. Windows「设置→蓝牙」中点「添加设备」并配对\n'
                                        '   （PIN: 0000 或 1234）\n'
                                        '3. 回到本页点右上角刷新\n'
                                        '4. 选中设备后点「连接」'
                                    : '1. 打印机开机、进入配对模式\n'
                                        '2. 手机「设置→蓝牙」搜索并配对（PIN: 0000 或 1234）\n'
                                        '3. 回到本页点右上角刷新\n'
                                        '4. 选中设备后点「连接」'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.grey.shade700,
                              height: 1.5,
                            ),
                          ),
                          if (!PlatformHelper.isDemoMode) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _scanning ? null : _checkAndScan,
                              icon: const Icon(Icons.refresh),
                              label: const Text('重新扫描'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final d = list[i];
                    final isCurrent =
                        _service.currentDevice?.address == d.address;
                    return ListTile(
                      leading: Icon(
                        Icons.bluetooth,
                        color: isCurrent ? Colors.green : Colors.blueGrey,
                      ),
                      title: Text(
                        d.name?.isNotEmpty == true ? d.name! : '未命名设备',
                      ),
                      subtitle: Text(d.address ?? ''),
                      trailing: isCurrent
                          ? const Text('已连接',
                              style: TextStyle(color: Colors.green))
                          : (_selected?.address == d.address
                              ? const Icon(Icons.check_circle,
                                  color: Colors.blue)
                              : null),
                      onTap: () => setState(() => _selected = d),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Consumer<PrinterProvider>(
                builder: (_, printer, __) => Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: _testPrinting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.print_outlined),
                        label: Text(_testPrinting ? '打印中…' : '打印测试页'),
                        onPressed: !printer.isConnected || _testPrinting
                            ? null
                            : () => _runTestPrint(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        icon: _connecting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.link),
                        label: Text(_connecting ? '连接中…' : '连接'),
                        onPressed: _selected == null || _connecting
                            ? null
                            : () async {
                                setState(() => _connecting = true);
                                final ok = await _service.connect(_selected!);
                                if (!mounted) return;
                                setState(() {
                                  _connecting = false;
                                  _statusMsg = _service.scanHint;
                                });
                                if (ok) {
                                  _toast('连接成功，可点「打印测试页」');
                                } else {
                                  _showConnectFailDialog(_service.scanHint);
                                }
                              },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _connectionBar() {
    return Consumer<PrinterProvider>(
      builder: (_, p, __) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        color: p.isConnected ? Colors.green.shade50 : Colors.orange.shade50,
        child: Row(
          children: [
            Icon(
              p.isConnected ? Icons.check_circle : Icons.warning_amber,
              color: p.isConnected ? Colors.green : Colors.orange,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                p.isConnected
                    ? '已连接: ${p.deviceName ?? '未知'}${p.isDemoMode ? '（演示）' : ''}'
                    : '未连接打印机',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (p.isConnected)
              TextButton(
                onPressed: () => _service.disconnect(),
                child: const Text('断开'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _paperWidthBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Text('小票纸宽: '),
          ChoiceChip(
            label: const Text('58mm'),
            selected: _paperWidth == 58,
            onSelected: (_) async {
              await _service.setPaperWidth(58);
              setState(() => _paperWidth = 58);
            },
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('80mm'),
            selected: _paperWidth == 80,
            onSelected: (_) async {
              await _service.setPaperWidth(80);
              setState(() => _paperWidth = 80);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openWindowsBluetoothSettings() async {
    final uri = Uri.parse('ms-settings:bluetooth');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        _toast('打开蓝牙设置失败，请手动从「开始 → 设置 → 蓝牙」进入');
      }
    } catch (e) {
      if (!mounted) return;
      _toast('打开失败: $e');
    }
  }

  void _showPairingHelp() {
    final isWin = PlatformHelper.isWindows;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('如何配对打印机'),
        content: Text(
          isWin
              ? '1. 打印机开机并进入配对模式\n'
                  '2. Windows：开始 → 设置 → 蓝牙和其它设备\n'
                  '3. 点「添加蓝牙或其它设备」→ 选择「蓝牙」\n'
                  '4. 在列表中点你的打印机型号\n'
                  '5. 如需 PIN，常见 0000 或 1234\n'
                  '6. 配对成功后，回到本 App 点右上角刷新'
              : '1. 打开手机的「设置 → 蓝牙」\n'
                  '2. 打印机开机并进入配对模式\n'
                  '3. 在系统蓝牙列表里点你的打印机\n'
                  '4. 输入 PIN（常见 0000 或 1234）\n'
                  '5. 配对成功后回到本 App，点右上角刷新',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  void _showConnectFailDialog(String? hint) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('连接失败'),
        content: Text(
          hint ??
              '请先在系统蓝牙中配对打印机，再返回 App 连接。\n常见 PIN：0000 或 1234',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
        ],
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _runTestPrint() async {
    setState(() => _testPrinting = true);
    try {
      await _service.printSelfTest();
      if (!mounted) return;
      _toast('测试页已发送，请查看打印机出纸');
    } catch (e) {
      if (!mounted) return;
      _toast('打印失败: $e');
    } finally {
      if (mounted) setState(() => _testPrinting = false);
    }
  }
}

/// 打印模版配置（抬头、足部、预览）
class PrintTemplateConfigScreen extends StatefulWidget {
  const PrintTemplateConfigScreen({super.key});

  @override
  State<PrintTemplateConfigScreen> createState() =>
      _PrintTemplateConfigScreenState();
}

class _PrintTemplateConfigScreenState extends State<PrintTemplateConfigScreen> {
  final _headerCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();
  PrintTemplateSettings? _template;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await PrintTemplateService.instance.loadWithDefaults();
    if (!mounted) return;
    setState(() {
      _template = t;
      _headerCtrl.text = t.headerTitle;
      _footerCtrl.text = t.footerText;
      _loading = false;
    });
  }

  Future<void> _pickPaymentQr({required bool wechat}) async {
    if (_template == null) return;

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: Text(wechat ? '扫描微信收款码' : '扫描支付宝收款码'),
              subtitle: const Text('识别后自动生成可支付的二维码'),
              onTap: () => Navigator.pop(ctx, 'scan'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择收款码图片'),
              subtitle: const Text('识别图片中的二维码并绑定'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;

    try {
      if (action == 'scan') {
        if (!PlatformHelper.isMobile) {
          _toast('当前环境请从相册选择收款码图片');
          return;
        }
        final payload = await Navigator.push<String>(
          context,
          MaterialPageRoute(
            builder: (_) => PaymentQrScanScreen(wechat: wechat),
          ),
        );
        if (payload == null) return;
        final path = await PaymentQrService.instance.bindFromPayload(
          payload,
          wechat: wechat,
        );
        if (!mounted) return;
        setState(() {
          _template = wechat
              ? _template!.copyWith(wechatQrPath: path)
              : _template!.copyWith(alipayQrPath: path);
        });
        _toast('已绑定${wechat ? '微信' : '支付宝'}收款码');
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1200,
          imageQuality: 95,
        );
        if (picked == null) return;
        final path = await PaymentQrService.instance.bindFromImageFile(
          picked.path,
          wechat: wechat,
        );
        if (!mounted) return;
        setState(() {
          _template = wechat
              ? _template!.copyWith(wechatQrPath: path)
              : _template!.copyWith(alipayQrPath: path);
        });
        _toast('已识别并生成${wechat ? '微信' : '支付宝'}收款码');
      }
    } on PaymentQrException catch (e) {
      if (!mounted) return;
      _toast(e.message);
    } catch (e) {
      if (!mounted) return;
      _toast('绑定失败: $e');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  Future<void> _save() async {
    if (_template == null) return;
    final next = _template!.copyWith(
      headerTitle: _headerCtrl.text.trim(),
      footerText: _footerCtrl.text.trim(),
    );
    await PrintTemplateService.instance.save(next);
    if (mounted) {
      setState(() => _template = next);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('模版已保存')),
      );
    }
  }

  Future<void> _changeTemplate() async {
    if (_template == null) return;
    final picked = await PrintTemplateSheet.show(
      context,
      current: _template!.template,
    );
    if (picked != null) {
      setState(() => _template = _template!.copyWith(template: picked));
    }
  }

  @override
  void dispose() {
    _headerCtrl.dispose();
    _footerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _template == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final t = _template!;
  final timeStr = Formatters.dateTime(t.effectiveTime);

    return Scaffold(
      appBar: AppBar(
        title: const Text('打印模版'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text('保存', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                const Text('打印模版', style: TextStyle(fontSize: 15)),
                const Spacer(),
                TextButton(
                  onPressed: _changeTemplate,
                  child: const Text('更改打印模版'),
                ),
              ],
            ),
          ),
          ReceiptTemplatePreview(
            settings: t.copyWith(
              headerTitle: _headerCtrl.text.trim().isEmpty
                  ? t.headerTitle
                  : _headerCtrl.text.trim(),
              footerText: _footerCtrl.text.trim(),
            ),
            compact: true,
          ),
          ListTile(
            title: const Text('时间'),
            subtitle: Text(timeStr),
            trailing: TextButton(
              onPressed: () async {
                await PrintTemplateService.instance.resetTimeToNow();
                await _load();
              },
              child: const Text('重置'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('抬头', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                TextField(
                  controller: _headerCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'XXXX有限公司',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('加大抬头字体'),
                  value: t.enlargeHeaderFont,
                  onChanged: (v) =>
                      setState(() => _template = t.copyWith(enlargeHeaderFont: v)),
                ),
                const Text('底部', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                TextField(
                  controller: _footerCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: '谢谢惠顾',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 20),
                const Text(
                  '收款二维码',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '扫描或上传微信、支付宝收款码，自动识别并生成标准二维码，保存后打印在小票底部',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('小票上打印收款码'),
                  value: t.printPaymentQr,
                  onChanged: (v) =>
                      setState(() => _template = t.copyWith(printPaymentQr: v)),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _paymentQrCard(
                        title: '微信',
                        accent: const Color(0xFF07C160),
                        path: t.wechatQrPath,
                        onPick: () => _pickPaymentQr(wechat: true),
                        onClear: () => setState(
                          () => _template = t.copyWith(clearWechatQr: true),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _paymentQrCard(
                        title: '支付宝',
                        accent: const Color(0xFF1677FF),
                        path: t.alipayQrPath,
                        onPick: () => _pickPaymentQr(wechat: false),
                        onClear: () => setState(
                          () => _template = t.copyWith(clearAlipayQr: true),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentQrCard({
    required String title,
    required Color accent,
    required String? path,
    required VoidCallback onPick,
    required VoidCallback onClear,
  }) {
    final hasImage = path != null && path.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: accent,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(4),
            ),
            child: hasImage
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: img_preview.buildLogoPreview(path),
                  )
                : Icon(Icons.qr_code_2, size: 48, color: Colors.grey.shade400),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onPick,
              icon: const Icon(Icons.qr_code_scanner, size: 18),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 6),
                visualDensity: VisualDensity.compact,
                backgroundColor: accent,
              ),
              label: Text(hasImage ? '重新绑定' : '扫描绑定'),
            ),
          ),
          if (hasImage)
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('清除', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
