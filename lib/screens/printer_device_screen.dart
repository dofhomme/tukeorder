import 'dart:async';
import 'dart:io' show Process;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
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
import '../utils/app_toast.dart';

/// 连接蓝牙打印机
class PrinterDeviceScreen extends StatefulWidget {
  const PrinterDeviceScreen({super.key, this.fromPrintFlow = false});

  /// 从「打印」入口进入：仅快速重连上次 COM，避免遍历全部端口导致界面卡死。
  final bool fromPrintFlow;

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
  StreamSubscription<List<PrinterDevice>>? _scanSub;

  @override
  void initState() {
    super.initState();
    _scanSub = _service.scanResults.listen(_onScanResults);
    _loadPaperWidth();
    _checkAndScan();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    super.dispose();
  }

  void _onScanResults(List<PrinterDevice> list) {
    if (!PlatformHelper.isWindows || list.isEmpty || !mounted) return;
    final pick = _pickDefaultDevice(list);
    if (pick == null) return;
    final replace = _selected == null ||
        _selected!.isOutgoingCom == false ||
        !_selected!.isLikelyPrinter;
    if (replace) {
      setState(() => _selected = pick);
    }
  }

  /// Windows：优先选「传出·可打印」且识别为打印机的 COM。
  PrinterDevice? _pickDefaultDevice(List<PrinterDevice> list) {
    for (final d in list) {
      if (d.isLikelyPrinter && d.isOutgoingCom == true) return d;
    }
    for (final d in list) {
      if (d.isOutgoingCom == true) return d;
    }
    for (final d in list) {
      if (d.isLikelyPrinter) return d;
    }
    return list.isNotEmpty ? list.first : null;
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
    final canAutoConnect = (PlatformHelper.isWindows || PlatformHelper.isMobile) &&
        !PlatformHelper.isDemoMode;
    if (canAutoConnect) {
      final needAuto = !_service.isConnected ||
          (PlatformHelper.isWindows &&
              _service.currentDevice?.isOutgoingCom == false);
      if (needAuto) {
        setState(() {
          _connecting = true;
          _statusMsg = PlatformHelper.isMobile
              ? '正在自动连接上次使用的打印机…'
              : '正在自动检测并连接打印机…';
        });
        Future<bool> connectTask;
        if (widget.fromPrintFlow && PlatformHelper.isWindows) {
          connectTask = _service.quickReconnectLastPort();
        } else {
          connectTask = _service.autoConnectBestPort();
        }
        final timeoutSecs =
            widget.fromPrintFlow && PlatformHelper.isWindows ? 6 : 25;
        final ok = await connectTask.timeout(
          Duration(seconds: timeoutSecs),
          onTimeout: () => false,
        );
        if (!mounted) return;
        setState(() {
          _connecting = false;
          _scanning = false;
          _statusMsg = _service.scanHint ??
              (widget.fromPrintFlow
                  ? '未连接打印机，请手动选择 COM 端口后点「连接」'
                  : null);
          _selected = _service.currentDevice ?? _selected;
        });
        if (ok) {
          _toast('已自动连接打印机，可直接点「打印测试页」');
        }
        return;
      }
    }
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
                    ? '配对打印机后，App 会自动检测并连接可打印 COM 端口，无需手动区分 COM3/COM4。'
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
              initialData: _service.lastScanResults,
              builder: (_, snap) {
                final list = snap.data ?? const [];
                if (list.isEmpty) {
                  return _emptyState();
                }
                final printers =
                    list.where((d) => d.isLikelyPrinter).toList();
                final others =
                    list.where((d) => !d.isLikelyPrinter).toList();
                return ListView(
                  children: [
                    _summaryBar(printers.length, others.length),
                    if (printers.isNotEmpty) ...[
                      _groupHeader(
                        '识别到的打印机',
                        '${printers.length} 台',
                        Colors.blue.shade700,
                      ),
                      ...printers.map((d) => _deviceTile(d, isPrinter: true)),
                    ],
                    if (others.isNotEmpty) ...[
                      _groupHeader(
                        PlatformHelper.isWindows
                            ? '不可打印端口（系统自动跳过）'
                            : '其它已配对蓝牙设备',
                        '${others.length} 个（按需选择）',
                        Colors.grey.shade600,
                      ),
                      ...others.map((d) => _deviceTile(d, isPrinter: false)),
                    ],
                    // Windows 上无论是否识别到打印机，都加一张"驱动不可用怎么办"卡片，
                    // 因为很多用户配对成功但 Windows 不自动建出站 COM 端口。
                    if (PlatformHelper.isWindows) ...[
                      const SizedBox(height: 8),
                      _windowsDriverHelpCard(),
                    ],
                    if (printers.isEmpty) ...[
                      const SizedBox(height: 8),
                      _printerMissingCard(),
                    ],
                    const SizedBox(height: 16),
                  ],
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
                        label: Text(_connecting
                            ? '连接中…'
                            : (PlatformHelper.isWindows ? '重新自动连接' : '连接')),
                        onPressed: (_connecting ||
                                (!PlatformHelper.isWindows && _selected == null))
                            ? null
                            : () async {
                                setState(() => _connecting = true);
                                final ok = PlatformHelper.isWindows
                                    ? await _service.autoConnectBestPort()
                                    : await _service.connect(_selected!);
                                if (!mounted) return;
                                setState(() {
                                  _connecting = false;
                                  _statusMsg = _service.scanHint;
                                  _selected = _service.currentDevice ?? _selected;
                                });
                                if (ok) {
                                  _toast(PlatformHelper.isWindows
                                      ? '已自动连接可打印端口'
                                      : '连接成功，可点「打印测试页」');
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

  Widget _emptyState() {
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
                          '2. Windows「设置→蓝牙和其它设备」点「添加设备」配对\n'
                          '   （PIN: 0000 或 1234）\n'
                          '3. 配对后系统自动分配 COM 端口\n'
                          '4. 回到本页点右上角刷新\n'
                          '5. 选中蓝牙串口（标蓝）后点「连接」'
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

  Widget _summaryBar(int printerCount, int otherCount) {
    final total = printerCount + otherCount;
    final isOk = printerCount > 0;
    return Container(
      width: double.infinity,
      color: isOk ? Colors.blue.shade50 : Colors.orange.shade50,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(
            isOk ? Icons.print_outlined : Icons.warning_amber_rounded,
            color: isOk ? Colors.blue.shade700 : Colors.orange.shade800,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isOk
                  ? (PlatformHelper.isWindows
                      ? '已识别 $printerCount 个蓝牙打印机串口（共 $total 个 COM 端口）'
                      : '已识别 $printerCount 台打印机（共 $total 个已配对设备）')
                  : (PlatformHelper.isWindows
                      ? '未识别到蓝牙打印机串口（共 $total 个 COM 端口）。'
                          '请确认已在 Windows 设置里成功配对，或往下手动选择 COM 端口。'
                      : '未识别到打印机（共 $total 个已配对设备）。可往下查找其它设备，或重新配对打印机。'),
              style: TextStyle(
                fontSize: 13,
                color: isOk
                    ? Colors.blue.shade900
                    : Colors.orange.shade900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupHeader(String title, String suffix, Color color) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const Spacer(),
          Text(
            suffix,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _deviceTile(PrinterDevice d, {required bool isPrinter}) {
    final isCurrent = _service.currentDevice?.address == d.address;
    final isSelected = _selected?.address == d.address;
    final name = d.name?.isNotEmpty == true ? d.name! : '未命名设备';
    Color leadingColor;
    IconData leadingIcon;
    if (isCurrent) {
      leadingColor = Colors.green;
      leadingIcon = Icons.print;
    } else if (isPrinter) {
      leadingColor = Colors.blue.shade700;
      leadingIcon = Icons.print_outlined;
    } else {
      leadingColor = Colors.grey.shade500;
      leadingIcon = Icons.bluetooth;
    }
    return ListTile(
      leading: Icon(leadingIcon, color: leadingColor),
      title: Row(
        children: [
          Flexible(
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isPrinter ? null : Colors.grey.shade800,
              ),
            ),
          ),
          if (isPrinter) ...[
            const SizedBox(width: 6),
            _comBadge('打印机', Colors.blue.shade50, Colors.blue.shade800,
                Colors.blue.shade200),
          ],
          if (PlatformHelper.isWindows && d.isOutgoingCom == true) ...[
            const SizedBox(width: 6),
            _comBadge('传出·可打印', Colors.green.shade50,
                Colors.green.shade800, Colors.green.shade300),
          ],
          if (PlatformHelper.isWindows && d.isOutgoingCom == false) ...[
            const SizedBox(width: 6),
            _comBadge('传入·勿选', Colors.orange.shade50,
                Colors.orange.shade900, Colors.orange.shade300),
          ],
        ],
      ),
      subtitle: Text(
        d.address ?? '',
        style: TextStyle(
          fontSize: 12,
          color: Colors.grey.shade600,
        ),
      ),
      trailing: isCurrent
          ? const Text('已连接',
              style: TextStyle(color: Colors.green))
          : (isSelected
              ? const Icon(Icons.check_circle, color: Colors.blue)
              : null),
      onTap: () => setState(() => _selected = d),
    );
  }

  Widget _comBadge(
    String label,
    Color bg,
    Color fg,
    Color border,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// Windows 端专属：处理「配对成功但驱动程序不可用 / 没有 COM 端口」
  Widget _windowsDriverHelpCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _showWindowsDriverHelp,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: Colors.blue.shade800),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Windows 提示"驱动程序不可用"？',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.blue.shade900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '蓝牙配对成功 ≠ 创建了 COM 端口。点这里查看 3 步开启串口服务。',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.blue.shade900,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: Colors.blue.shade700),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showWindowsDriverHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Windows 蓝牙打印机：手动启用串口'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '为什么会出现"驱动程序不可用"',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '国产热敏打印机不向 Windows 提供专用打印驱动，'
                'Windows 配对后默认不会自动启用串口服务（SPP），'
                '因此提示"驱动程序不可用"且不创建 COM 端口。'
                '本 App 走的是 SPP 串口通道，只要手动启用即可正常工作。',
                style: TextStyle(
                  color: Colors.grey.shade800,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '操作步骤（5 分钟）',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '① 右键「开始」按钮 → 选择「控制面板」（或在搜索栏输入 control）\n'
                '② 进入「硬件和声音 → 设备和打印机」（视图模式选「类别」最快找到）\n'
                '③ 找到你的蓝牙打印机图标 → 右键 → 「属性」\n'
                '④ 切到「服务」标签页 → 勾选「Serial Port (SPP)…」服务 → 应用\n'
                '⑤ 系统提示"正在安装设备" → 等待几秒钟，会自动分配 COM 端口\n'
                '⑥ 回到本 App 点右上角刷新，新增的 COM 端口会标蓝显示',
                style: TextStyle(
                  color: Colors.grey.shade800,
                  height: 1.7,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '与「打印机和扫描仪」的关系',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '本 App 不经过 Windows 打印后台（Print Spooler），直接向「传出」COM 发送 ESC/POS 字节（GBK 中文 + LF 换行）。\n'
                '系统里打印机显示「脱机」不影响本 App；关键是设备管理器里要有传出 COM，且测试页能打出居中 Hello。',
                style: TextStyle(
                  color: Colors.grey.shade800,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.amber.shade300),
                ),
                child: Text(
                  '如果属性窗口里没有「服务」标签页，'
                  '说明 Windows 没把打印机当成蓝牙音频/HID 复合设备：\n'
                  '此时打开「设置 → 蓝牙和其它设备 → 更多蓝牙设置 → COM 端口」\n'
                  '点「添加」→ 选「传出」→ 选你的打印机 → 服务选「SerialPort」→ 确定',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.amber.shade900,
                    height: 1.6,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '搞完之后回这里点刷新即可。若仍找不到端口，'
                '请截图发给客服微信 ${AppConfig.customerServiceWechat}。',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade700,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('稍后再说'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await _openControlPanelDevices();
            },
            icon: const Icon(Icons.devices, size: 18),
            label: const Text('打开「设备和打印机」'),
          ),
        ],
      ),
    );
  }

  /// 直接打开 Windows 的「设备和打印机」面板。
  ///
  /// 用 explorer.exe 调系统 shell 命名空间（这个 GUID 在 Win 7+ 一直存在），
  /// 失败时退回到「设置 → 蓝牙」。
  Future<void> _openControlPanelDevices() async {
    if (!PlatformHelper.isWindows) {
      await _openWindowsBluetoothSettings();
      return;
    }
    try {
      final r = await Process.run('explorer.exe', [
        'shell:::{A8A91A66-3A7D-4424-8D24-04E180695C7A}',
      ]);
      // explorer 会以 0 退出（即使新开窗口），失败才非 0
      if (r.exitCode == 0 || r.exitCode == 1) return;
    } catch (_) {}
    await _openWindowsBluetoothSettings();
  }

  Widget _printerMissingCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _showPrinterMissingHelp,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.help_outline,
                    color: Colors.orange.shade800),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '我的打印机不见了？',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.orange.shade900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '常见原因：长时间未连接被系统取消配对、换电池后 MAC 变化、'
                        '手机重启后蓝牙缓存丢失。点这里查看修复步骤。',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.orange.shade900,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right,
                    color: Colors.orange.shade700),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showPrinterMissingHelp() {
    final isWin = PlatformHelper.isWindows;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('找回丢失的打印机'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '按下面顺序尝试：',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(
                isWin
                    ? '1. 确认打印机已开机、有纸、电量充足\n'
                        '2. 打印机长按电源键 3~5 秒进入配对模式（指示灯快闪）\n'
                        '3. Windows「设置 → 蓝牙和其它设备」中：\n'
                        '   · 如果列表里还能看到旧的打印机记录，先「移除设备」\n'
                        '   · 再点「添加设备」重新配对（PIN 通常 0000 / 1234）\n'
                        '4. 配对成功后稍等几秒，Windows 会自动给打印机分配 COM 端口\n'
                        '5. 回到本页面，点右上角刷新图标\n'
                        '6. 在「识别到的打印机」分组里选中并点「连接」'
                    : '1. 确认打印机已开机、有纸、电量充足\n'
                        '2. 打印机长按电源键 3~5 秒进入配对模式（指示灯快闪）\n'
                        '3. 手机「设置 → 蓝牙」中：\n'
                        '   · 如果列表里还能看到旧的打印机记录，先「取消配对」\n'
                        '   · 再点「添加设备」重新配对（PIN 通常 0000 / 1234）\n'
                        '4. 回到本页面，点右上角刷新图标\n'
                        '5. 在「识别到的打印机」分组里选中并点「连接」',
                style: TextStyle(
                  color: Colors.grey.shade800,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isWin
                    ? '提示：本 App 在 Windows 上走的是「蓝牙虚拟 COM 端口」方案，'
                        '兼容性最好。在「设置 → 蓝牙和其它设备 → 更多蓝牙设置 → COM 端口」'
                        '标签页可以看到打印机配对后的「传出」端口号。'
                    : '提示：如果换过打印机的电池或恢复出厂设置，'
                        '它的蓝牙 MAC 地址可能变了，必须取消旧配对再重新配对。',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade700,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
          if (isWin)
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openWindowsBluetoothSettings();
              },
              icon: const Icon(Icons.settings_bluetooth, size: 18),
              label: const Text('打开蓝牙设置'),
            )
          else
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _checkAndScan();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('刷新列表'),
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
                  '6. 配对成功后，系统会自动分配 COM 端口（约 5 秒内）\n'
                  '7. 回到本 App 点右上角刷新，选择标为「蓝牙」的串口连接'
              : '1. 打开手机的「设置 → 蓝牙」\n'
                  '2. 打印机开机（B 系列常显示为 B11-xxxx，在「可用设备」里）\n'
                  '3. 点打印机名称完成配对（不在「已配对的设备」里则 App 连不上）\n'
                  '4. 输入 PIN（常见 0000 或 1234）\n'
                  '5. 配对成功后出现在「已配对的设备」，回到本 App 点刷新 → 连接',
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
    AppToast.info(context, msg);
  }

  Future<void> _runTestPrint() async {
    setState(() => _testPrinting = true);
    try {
      await _service.printSelfTest();
      if (!mounted) return;
      _toast('测试页已发送，请查看打印机出纸');
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst(RegExp(r'^StateError:\s*'), '');
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('测试打印无反应'),
          content: Text(msg),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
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
        final next = wechat
            ? _template!.copyWith(wechatQrPath: path)
            : _template!.copyWith(alipayQrPath: path);
        await PrintTemplateService.instance.save(next);
        if (!mounted) return;
        setState(() => _template = next);
        _toast('已绑定${wechat ? '微信' : '支付宝'}收款码，正在同步到云端…');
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
        final next = wechat
            ? _template!.copyWith(wechatQrPath: path)
            : _template!.copyWith(alipayQrPath: path);
        await PrintTemplateService.instance.save(next);
        if (!mounted) return;
        setState(() => _template = next);
        _toast('已识别并生成${wechat ? '微信' : '支付宝'}收款码，正在同步到云端…');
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
    AppToast.info(context, msg);
  }

  PrintTemplateSettings _mergedTemplate() {
    final t = _template!;
    return t.copyWith(
      headerTitle: _headerCtrl.text.trim(),
      footerText: _footerCtrl.text.trim(),
    );
  }

  Future<void> _persistTemplate({bool showToast = false}) async {
    if (_template == null) return;
    final next = _mergedTemplate();
    await PrintTemplateService.instance.save(next);
    if (!mounted) return;
    setState(() => _template = next);
    if (showToast) {
      AppToast.info(context, '模版已保存，正在同步到云端…');
    }
  }

  Future<void> _save() async => _persistTemplate(showToast: true);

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
                  onChanged: (v) {
                    setState(
                      () => _template = t.copyWith(enlargeHeaderFont: v),
                    );
                    unawaited(_persistTemplate());
                  },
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
                  onChanged: (v) {
                    setState(
                      () => _template = t.copyWith(printPaymentQr: v),
                    );
                    unawaited(_persistTemplate());
                  },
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
                        onClear: () {
                          setState(
                            () => _template = t.copyWith(clearWechatQr: true),
                          );
                          unawaited(_persistTemplate());
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _paymentQrCard(
                        title: '支付宝',
                        accent: const Color(0xFF1677FF),
                        path: t.alipayQrPath,
                        onPick: () => _pickPaymentQr(wechat: false),
                        onClear: () {
                          setState(
                            () => _template = t.copyWith(clearAlipayQr: true),
                          );
                          unawaited(_persistTemplate());
                        },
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
