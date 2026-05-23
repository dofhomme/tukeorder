/// 打印模式
enum PrintMode {
  defaultMode('default', '默认'),
  compat('compat', '兼容模式'),
  dense('dense', '压缩模式');

  const PrintMode(this.id, this.label);
  final String id;
  final String label;

  static PrintMode fromId(String? id) {
    return PrintMode.values.firstWhere(
      (e) => e.id == id,
      orElse: () => PrintMode.defaultMode,
    );
  }
}

/// 打印设置（小票选项）
class PrintOptionsSettings {
  const PrintOptionsSettings({
    this.printProfit = false,
    this.printLineNumber = true,
    this.printArrears = false,
    this.printAddress = true,
    this.autoSaveOrderAfterPrint = false,
    this.printMissingCorrection = 0,
    this.printMode = PrintMode.defaultMode,
  });

  final bool printProfit;
  final bool printLineNumber;
  final bool printArrears;
  final bool printAddress;
  final bool autoSaveOrderAfterPrint;
  final int printMissingCorrection;
  final PrintMode printMode;

  PrintOptionsSettings copyWith({
    bool? printProfit,
    bool? printLineNumber,
    bool? printArrears,
    bool? printAddress,
    bool? autoSaveOrderAfterPrint,
    int? printMissingCorrection,
    PrintMode? printMode,
  }) =>
      PrintOptionsSettings(
        printProfit: printProfit ?? this.printProfit,
        printLineNumber: printLineNumber ?? this.printLineNumber,
        printArrears: printArrears ?? this.printArrears,
        printAddress: printAddress ?? this.printAddress,
        autoSaveOrderAfterPrint:
            autoSaveOrderAfterPrint ?? this.autoSaveOrderAfterPrint,
        printMissingCorrection:
            printMissingCorrection ?? this.printMissingCorrection,
        printMode: printMode ?? this.printMode,
      );

  static const defaults = PrintOptionsSettings();
}
