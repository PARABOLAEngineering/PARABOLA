#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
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
  std::vector<std::string> launch_args = command_line_arguments;

  std::wstring window_title = L"PARABOLA";
  for (size_t i = 0; i < launch_args.size(); ++i) {
    std::string raw_title;
    if (launch_args[i].rfind("--window-title=", 0) == 0) {
      raw_title = launch_args[i].substr(15);
    } else if (launch_args[i] == "--window-title" && i + 1 < launch_args.size()) {
      raw_title = launch_args[++i];
    }
    if (!raw_title.empty()) {
      int needed = ::MultiByteToWideChar(
          CP_UTF8, 0, raw_title.c_str(), static_cast<int>(raw_title.size()),
          nullptr, 0);
      if (needed > 0) {
        std::wstring wide_sub(needed, L'\0');
        ::MultiByteToWideChar(
            CP_UTF8, 0, raw_title.c_str(), static_cast<int>(raw_title.size()),
            &wide_sub[0], needed);
        window_title = L"PARABOLA — " + wide_sub;
      }
    }
  }

  bool widget_mode = false;
  for (const auto& a : launch_args) {
    if (a == "--parabola-widget" || a.rfind("--parabola-widget=", 0) == 0) {
      widget_mode = true;
    }
  }
  if (widget_mode) window_title = L"PARABOLA chart widget";

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, std::move(launch_args));
  Win32Window::Point origin(10, 10);
  Win32Window::Size size = widget_mode ? Win32Window::Size(360, 360)
                                       : Win32Window::Size(1280, 720);
  if (!window.Create(window_title, origin, size)) {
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
