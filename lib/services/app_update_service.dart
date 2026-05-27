import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../models/app_update_info.dart';
import '../utils/apk_installer.dart';
import '../utils/platform_helper.dart';
import 'app_version_service.dart';
import 'auth_service.dart';
import '../utils/platform_detect_stub.dart'
    if (dart.library.io) '../utils/platform_detect_io.dart' as detect;
import 'platform_api.dart';
import 'platform_config_service.dart';

/// 检查云端版本；支持从 API 服务器 App 内下载并安装：
/// - Android：直链 APK，下载后调起系统安装器
/// - Windows：直链 .exe（Inno Setup 安装包），下载后启动安装器
class AppUpdateService {
  AppUpdateService._();
  static final AppUpdateService instance = AppUpdateService._();

  /// 本次启动内用户点了「稍后」：杀掉进程再打开才会再提示。
  static bool _snoozedThisSession = false;

  /// 最近一次检查失败原因（供「检查更新」展示）。
  String? lastCheckError;

  /// 最近一次成功读到的远端版本（诊断用）。
  AppUpdateInfo? lastFetchedRemote;

  /// 冷启动页是否已完成版本自检（避免登录页/主页重复弹窗）。
  static bool coldStartUpdateChecked = false;

  /// 新一次冷启动时调用（在 [main] 里）。
  static void resetForNewLaunch() {
    _snoozedThisSession = false;
    coldStartUpdateChecked = false;
  }

  /// 用户选择稍后再说：仅当前这次使用期间不再弹窗。
  void snoozeUntilNextLaunch() {
    _snoozedThisSession = true;
  }

  /// 版本检查专用 Dio：覆盖 PlatformApi 的 25s connectTimeout，
  /// 避免 Android DNS 慢/弱网时 _fetchVersionFrom 因 Future.timeout(7s) 抛错被吞，
  /// 表现为「检查更新没反应」。
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 6),
    sendTimeout: const Duration(seconds: 6),
    receiveTimeout: const Duration(seconds: 8),
    // 版本检查只走 GET，不要全局 Content-Type 触发某些 CDN/WAF 的奇怪拦截。
    headers: {
      'Accept': 'application/json',
    },
  ));

  bool get isSupported {
    if (kIsWeb) return false;
    return detect.isAndroid || detect.isWindows;
  }

  bool get _isWindows => !kIsWeb && detect.isWindows;

  static const _signatureMismatchHelp =
      '安装失败：与已安装版本的签名不一致。\n\n'
      '请先卸载手机上的「图可开单打印」旧版，再安装本下载包。\n'
      '卸载后重新登录，在「同步」中可从云端恢复商品与订单数据。';

  static bool _isSignatureMismatchMessage(String? text) {
    if (text == null || text.isEmpty) return false;
    final t = text.toLowerCase();
    return text.contains('签名') ||
        text.contains('不一致') ||
        t.contains('signature') ||
        t.contains('install_failed_update_incompatible') ||
        t.contains('signatures do not match');
  }

  /// 解析最终下载地址（相对路径补全为平台域名）
  static String resolveApkUrl(String? url) {
    final trimmed = (url ?? '').trim();
    if (trimmed.isEmpty) {
      if (!kIsWeb && detect.isWindows) {
        return AppConfig.defaultWindowsDownloadUrl;
      }
      return AppConfig.defaultApkDownloadUrl;
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) {
      return '${AppConfig.defaultPlatformApiUrl}$trimmed';
    }
    return trimmed;
  }

  /// 是否走 App 内下载（.apk / .exe 直链或 API 下载路径）
  static bool shouldDownloadInApp(String? url) {
    final u = resolveApkUrl(url).toLowerCase();
    if (u.endsWith('.apk') || u.endsWith('.exe')) return true;
    return u.contains('/downloads/') ||
        u.contains('/api/v1/app/apk') ||
        u.contains('/api/v1/app/windows');
  }

  /// 版本检查 API 列表：生产环境优先，避免自定义地址返回旧版本后不再请求正式服。
  Future<List<String>> _versionCheckBaseUrls() async {
    const production = AppConfig.defaultPlatformApiUrl;
    final urls = <String>[production];
    final custom = (await PlatformConfigService.instance.getPlatformBaseUrl())
        ?.trim()
        .replaceAll(RegExp(r'/+$'), '');
    if (custom != null &&
        custom.isNotEmpty &&
        custom != production) {
      final uri = Uri.tryParse(custom);
      if (uri != null &&
          uri.hasScheme &&
          (uri.scheme == 'http' || uri.scheme == 'https') &&
          uri.host.isNotEmpty) {
        urls.add(custom);
      }
    }
    return urls;
  }

  bool _isNewer(AppUpdateInfo a, AppUpdateInfo b) {
    if (a.build != b.build) return a.build > b.build;
    return AppUpdateInfo.compareSemver(a.version, b.version) > 0;
  }

  Options _versionRequestOptions() => Options(
        responseType: ResponseType.json,
        // 不设置 sendTimeout（GET 无 body；Dio 5.x 早期对 GET 的 sendTimeout 有歧义，
        // 设了反而可能在弱网时被误判超时）。整体由 receiveTimeout + BaseOptions 控制。
        receiveTimeout: const Duration(seconds: 8),
        headers: {
          'Cache-Control': 'no-cache, no-store',
          'Pragma': 'no-cache',
          'Accept': 'application/json',
        },
      );

  int _cacheBust() => DateTime.now().millisecondsSinceEpoch;

  AppUpdateInfo? _infoFromBody(dynamic body) {
    final parsed = PlatformApi.parseHttpBody(body);
    if (!parsed.ok) {
      lastCheckError = parsed.message ?? '服务器返回错误';
      return null;
    }
    final map = PlatformApi.asMap(parsed.data);
    if (map == null) {
      lastCheckError = '版本信息格式无效';
      return null;
    }
    final info = AppUpdateInfo.fromJson(map, windows: _isWindows);
    if (info.build <= 0 || info.version.isEmpty) {
      lastCheckError = '云端未配置有效版本号';
      return null;
    }
    return info;
  }

  Future<AppUpdateInfo?> _fetchVersionFrom(String base) async {
    // 整体硬超时：连接 6s + 接收 8s + 缓冲 1s ≈ 9s。设到 10s 给 SSL 握手留余地。
    final res = await _dio
        .get<dynamic>(
          '$base/api/v1/app/version',
          queryParameters: {'_t': _cacheBust()},
          options: _versionRequestOptions(),
        )
        .timeout(const Duration(seconds: 10));
    return _infoFromBody(res.data);
  }

  /// GitHub Releases 兜底（API 服务器未部署新版本时，仍能发现 GitHub 上的 APK）。
  Future<AppUpdateInfo?> _fetchVersionFromGitHubRelease() async {
    final repo = AppConfig.githubRepo.trim();
    if (repo.isEmpty) return null;
    try {
      final res = await _dio
          .get<dynamic>(
            'https://api.github.com/repos/$repo/releases/latest',
            queryParameters: {'_t': _cacheBust()},
            options: _versionRequestOptions().copyWith(
              headers: {
                ...?_versionRequestOptions().headers,
                'User-Agent': 'TukeOrder/${AppConfig.appVersion}',
                'Accept': 'application/vnd.github+json',
              },
            ),
          )
          .timeout(const Duration(seconds: 10));
      final body = res.data;
      if (body is! Map) return null;
      final map = Map<String, dynamic>.from(body);

      var tag = (map['tag_name'] as String?)?.trim() ?? '';
      if (tag.startsWith('v') || tag.startsWith('V')) {
        tag = tag.substring(1);
      }
      if (tag.isEmpty) return null;

      var version = tag;
      var build = 0;
      if (tag.contains('+')) {
        final parts = tag.split('+');
        version = parts.first;
        build = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
      }
      if (build <= 0) {
        final installedBuild = AppVersionService.installedBuildNumber;
        final installedVer = AppVersionService.versionName;
        if (AppUpdateInfo.compareSemver(version, installedVer) <= 0) {
          return null;
        }
        build = installedBuild > 0 ? installedBuild + 1 : AppConfig.buildNumber;
      }

      var downloadUrl = AppConfig.defaultApkDownloadUrl;
      if (!_isWindows) {
        final assets = map['assets'];
        if (assets is List) {
          for (final raw in assets) {
            if (raw is! Map) continue;
            final name = (raw['name'] as String?)?.toLowerCase() ?? '';
            final url = raw['browser_download_url'] as String?;
            if (url != null &&
                url.isNotEmpty &&
                name.endsWith('.apk')) {
              downloadUrl = url;
              break;
            }
          }
        }
      }

      final notes = (map['body'] as String?)?.trim();
      return AppUpdateInfo(
        version: version,
        build: build,
        downloadUrl: downloadUrl,
        notes: notes != null && notes.isNotEmpty ? notes : null,
      );
    } catch (e) {
      // 私有仓库 / 无 Release 时忽略，不覆盖主站错误信息
      return null;
    }
  }

  Future<AppUpdateInfo?> checkForUpdate({
    bool manual = false,
    bool onStartup = false,
  }) async {
    if (!isSupported) return null;

    lastCheckError = null;
    await AppVersionService.refresh();

    AppUpdateInfo? best;
    Object? lastError;
    final bases = await _versionCheckBaseUrls();

    for (final base in bases) {
      try {
        final info = await _fetchVersionFrom(base);
        if (info == null) continue;
        if (best == null || _isNewer(info, best)) {
          best = info;
        }
      } on TimeoutException {
        lastError = TimeoutException('$base timed out');
        lastCheckError = '连接服务器超时：$base';
      } catch (e) {
        lastError = e;
        lastCheckError = PlatformApi.errorMessage(e, baseUrl: base);
      }
    }

    final gh = await _fetchVersionFromGitHubRelease();
    if (gh != null) {
      if (best == null || _isNewer(gh, best)) {
        best = gh;
      }
    }

    if (best != null) {
      lastFetchedRemote = best;
      return best;
    }

    if (lastError != null &&
        (lastCheckError == null || lastCheckError!.isEmpty)) {
      lastCheckError = PlatformApi.errorMessage(lastError);
    }
    return null;
  }

  Future<bool> shouldShowPrompt(
    AppUpdateInfo info, {
    bool onStartup = false,
  }) async {
    if (!info.isNewerThanInstalled()) return false;
    if (info.isMandatoryUpdate) return true;
    // 进入主界面 / 回前台：有新版本就弹（不受本次「稍后」影响）
    if (onStartup) return true;
    if (_snoozedThisSession) return false;
    return true;
  }

  /// 浏览器打开下载页（GitHub 等非直链场景兜底）
  Future<String?> openDownload(String url) async {
    final target = resolveApkUrl(url);
    final uri = Uri.tryParse(target);
    if (uri == null) return '下载链接无效';
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok) return '无法打开浏览器，请手动访问：$target';
      return null;
    } catch (e) {
      return PlatformApi.errorMessage(e);
    }
  }

  /// App 内下载安装包并启动安装器。
  ///
  /// 方法名保持向后兼容；内部按平台分支：
  /// - Android → 下载 .apk，FileProvider 调起系统安装器
  /// - Windows → 下载 .exe（Inno Setup），用 `start <setup>` 启动安装器，
  ///   安装器会要求关闭当前 App 后写入新版本。
  Future<String?> downloadAndInstallApk(
    String url, {
    void Function(double progress)? onProgress,
  }) async {
    if (!isSupported) return '当前平台不支持应用内更新';
    if (_isWindows) {
      return _downloadAndRunWindowsSetup(url, onProgress: onProgress);
    }

    final target = resolveApkUrl(url);
    if (!shouldDownloadInApp(target)) {
      return await openDownload(target);
    }

    // 按 file_paths.xml 收窄到 apk/ 子目录（与 FileProvider 暴露范围一致），
    // 避免暴露应用其它私有文件给安装器。
    final dir = await getTemporaryDirectory();
    final apkDir = Directory('${dir.path}/apk');
    if (!await apkDir.exists()) {
      await apkDir.create(recursive: true);
    }
    final file = File('${apkDir.path}/tukorder_update.apk');
    if (await file.exists()) {
      await file.delete();
    }

    Future<void> cleanupBroken() async {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }

    try {
      await _dio.download(
        target,
        file.path,
        options: Options(
          followRedirects: true,
          receiveTimeout: const Duration(minutes: 20),
          validateStatus: (code) => code != null && code >= 200 && code < 400,
        ),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            onProgress?.call(received / total);
          } else {
            onProgress?.call(0);
          }
        },
      );
    } catch (e) {
      // 防止半成品 APK 残留误导用户
      await cleanupBroken();
      return '下载失败：${PlatformApi.errorMessage(e)}';
    }

    if (!await file.exists()) {
      return '下载失败，未找到安装包';
    }
    final size = await file.length();
    if (size < 512 * 1024) {
      await cleanupBroken();
      return '下载失败，安装包不完整（${(size / 1024).toStringAsFixed(0)} KB）';
    }
    // 简单魔数校验（APK = ZIP，前 4 字节应为 0x50 0x4B 0x03 0x04）
    try {
      final head = await file.openRead(0, 4).first;
      if (head.length < 4 ||
          head[0] != 0x50 ||
          head[1] != 0x4B ||
          head[2] != 0x03 ||
          head[3] != 0x04) {
        await cleanupBroken();
        return '下载文件不是有效的 APK 安装包';
      }
    } catch (_) {
      await cleanupBroken();
      return '校验安装包失败，请重试';
    }

    onProgress?.call(1.0);

    if (PlatformHelper.isMobile) {
      await AuthService.instance.persistBeforeAppUpdate();
    }

    if (ApkInstaller.isAndroid) {
      if (!await ApkInstaller.canInstall()) {
        await ApkInstaller.openInstallPermissionSettings();
        return '请允许「安装未知应用」后，返回本 App 再次点击「下载并安装」';
      }
      final installErr = await ApkInstaller.install(file.path);
      if (installErr == null) return null;
      if (_isSignatureMismatchMessage(installErr)) {
        return _signatureMismatchHelp;
      }
      return installErr;
    }

    try {
      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type == ResultType.done) return null;
      if (result.type == ResultType.noAppToOpen) {
        return '无法调起安装程序，请在文件管理器中打开：${file.path}';
      }
      final msg = result.message;
      if (_isSignatureMismatchMessage(msg)) {
        return _signatureMismatchHelp;
      }
      return msg.isNotEmpty ? msg : '安装程序未响应，请重试';
    } catch (e) {
      final err = PlatformApi.errorMessage(e);
      if (_isSignatureMismatchMessage(err)) return _signatureMismatchHelp;
      return err;
    }
  }

  /// Windows 桌面端：下载 .exe 安装包并启动 Inno Setup 安装器。
  Future<String?> _downloadAndRunWindowsSetup(
    String url, {
    void Function(double progress)? onProgress,
  }) async {
    final target = resolveApkUrl(url);
    if (!shouldDownloadInApp(target)) {
      return await openDownload(target);
    }

    final dir = await getTemporaryDirectory();
    final setupDir = Directory('${dir.path}/tukorder_update');
    if (!await setupDir.exists()) {
      await setupDir.create(recursive: true);
    }
    final file = File('${setupDir.path}/tukorder-setup.exe');
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }

    Future<void> cleanupBroken() async {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }

    try {
      await _dio.download(
        target,
        file.path,
        options: Options(
          followRedirects: true,
          receiveTimeout: const Duration(minutes: 30),
          validateStatus: (code) => code != null && code >= 200 && code < 400,
        ),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            onProgress?.call(received / total);
          } else {
            onProgress?.call(0);
          }
        },
      );
    } catch (e) {
      await cleanupBroken();
      return '下载失败：${PlatformApi.errorMessage(e)}';
    }

    if (!await file.exists()) return '下载失败，未找到安装包';
    final size = await file.length();
    if (size < 1024 * 1024) {
      await cleanupBroken();
      return '下载失败，安装包不完整（${(size / 1024).toStringAsFixed(0)} KB）';
    }
    // PE/MZ 魔数校验（Windows 可执行 = 0x4D 0x5A）
    try {
      final head = await file.openRead(0, 2).first;
      if (head.length < 2 || head[0] != 0x4D || head[1] != 0x5A) {
        await cleanupBroken();
        return '下载文件不是有效的 Windows 安装程序';
      }
    } catch (_) {
      await cleanupBroken();
      return '校验安装包失败，请重试';
    }

    onProgress?.call(1.0);

    try {
      // OpenFilex 在 Windows 上等同于 ShellExecute "open"，会启动安装器。
      // 由 Inno Setup 的 CloseApplications=yes 自动关闭当前进程并替换。
      final result = await OpenFilex.open(file.path);
      if (result.type == ResultType.done) return null;
      return result.message.isNotEmpty
          ? result.message
          : '无法启动安装程序，请双击：${file.path}';
    } catch (e) {
      return PlatformApi.errorMessage(e);
    }
  }
}
