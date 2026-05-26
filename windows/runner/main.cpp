#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

// 与窗口标题一致（图可开单打印）
constexpr wchar_t kWindowTitle[] = L"\u56FE\u53EF\u5F00\u5355\u6253\u5370";
constexpr wchar_t kSingleInstanceMutexName[] =
    L"Global\\cn.tuke.kaidan_printer.single_instance";

BOOL CALLBACK FindMainWindowProc(HWND hwnd, LPARAM param) {
  wchar_t title[256] = {};
  const int len = ::GetWindowTextW(hwnd, title, 256);
  if (len > 0 && wcscmp(title, kWindowTitle) == 0) {
    *reinterpret_cast<HWND*>(param) = hwnd;
    return FALSE;
  }
  return TRUE;
}

HWND FindExistingMainWindow() {
  HWND hwnd = nullptr;
  ::EnumWindows(FindMainWindowProc, reinterpret_cast<LPARAM>(&hwnd));
  return hwnd;
}

bool ActivateExistingInstance() {
  HWND hwnd = FindExistingMainWindow();
  if (!hwnd) {
    return false;
  }
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }
  ::SetForegroundWindow(hwnd);
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  HANDLE single_instance_mutex =
      ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutexName);
  if (single_instance_mutex == nullptr) {
    return EXIT_FAILURE;
  }
  if (::GetLastError() == ERROR_ALREADY_EXISTS) {
    ActivateExistingInstance();
    ::CloseHandle(single_instance_mutex);
    return EXIT_SUCCESS;
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  // 用 \uXXXX 转义避免源文件编码差异导致 MSVC 把中文字面量编成乱码。
  // \u56FE\u53EF\u5F00\u5355\u6253\u5370 = "图可开单打印"
  if (!window.Create(L"\u56FE\u53EF\u5F00\u5355\u6253\u5370", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::ReleaseMutex(single_instance_mutex);
  ::CloseHandle(single_instance_mutex);
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
