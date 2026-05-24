# 更新日志（Changelog�?

本项目所有显著的版本变更都会记录在此。版本号遵循 [Semantic Versioning](https://semver.org/lang/zh-CN/)：`主版�?次版�?补丁`�?

每次发布前请使用 `pwsh tool/bump_version.ps1 -Level patch|minor|major` 自动递增版本号；它会同时更新 `pubspec.yaml`、`lib/config/app_config.dart` 与本文件�?

---

## [1.0.2] - 2026-05-24

### 变更�?Level�?

- �˵���������������ѡ�񡢿��˳��˵���������Լ���ݵ���ɨ��

## [1.0.1] - 2026-05-24

### 变更�?Level�?

- �ƶ�˫��ͬ����������Լ�ع��������Զ�������

## [1.0.0] - 2026-05-22

### 新增（Added�?
- 项目首版发布�?
- 蓝牙热敏打印（基�?`bluetooth_print_v2`）：扫描 / 连接 / 自检 / 打印小票�?
- 本地商品库（基于 `sqflite`）：货号、品名、规格、单位、价格、库存、条码�?
- 远程数据一键同步（基于 `dio`）：兼容多种 JSON 结构，字段中英文映射�?
- 订单管理：开�?/ 历史 / 重打�?
- 58mm / 80mm 纸宽切换，自动适配列宽�?
- 启动后自动重连上次配对的打印机�?
- **桌面预览模式**：Windows / macOS / Linux 环境下使�?`MockPrinterService`，弹出文本小票预览窗口，无需真实硬件即可调试�?
- 演示数据：一键加�?10 条假商品方便测试�?
- "关于" 页面展示版本号、作者、依赖列表�?

### 工程
- PowerShell 工具脚本：`tool/setup.ps1`（一次性初始化）、`tool/build_apk.ps1`（一键打包）、`tool/bump_version.ps1`（版本递增）�?
