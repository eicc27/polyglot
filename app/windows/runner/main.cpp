#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter_windows.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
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
  constexpr unsigned int kInitialWidth = 1200;
  constexpr unsigned int kInitialHeight = 780;
  unsigned int origin_x = 80;
  unsigned int origin_y = 60;
  HMONITOR monitor = MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO monitor_info{};
  monitor_info.cbSize = sizeof(monitor_info);
  if (GetMonitorInfo(monitor, &monitor_info)) {
    const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
    const double scale = dpi > 0 ? dpi / 96.0 : 1.0;
    const double work_w =
        (monitor_info.rcWork.right - monitor_info.rcWork.left) / scale;
    const double work_h =
        (monitor_info.rcWork.bottom - monitor_info.rcWork.top) / scale;
    if (work_w > kInitialWidth) {
      origin_x = static_cast<unsigned int>(
          monitor_info.rcWork.left / scale + (work_w - kInitialWidth) / 2.0);
    }
    if (work_h > kInitialHeight) {
      origin_y = static_cast<unsigned int>(
          monitor_info.rcWork.top / scale + (work_h - kInitialHeight) / 2.0);
    }
  }
  Win32Window::Point origin(origin_x, origin_y);
  Win32Window::Size size(kInitialWidth, kInitialHeight);
  if (!window.Create(L"Polyglot", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
