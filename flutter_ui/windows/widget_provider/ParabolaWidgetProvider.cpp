// Opt-in Windows 11 Widgets Board COM IWidgetProvider implementation.
// Reads %LOCALAPPDATA%\PARABOLA\widgets\adaptive_card.json synced by
// ParabolaWindowsPlugin::WriteWindowsWidgetBundle and serves Adaptive Card v1.5
// payloads to the Windows 11 Widgets Board host.
//
// Deliberately kept out of flutter_ui/windows/CMakeLists.txt so stock Windows
// FOSS builds compile with zero NuGet / WindowsAppSDK dependencies.

#include <windows.h>
#include <shlobj.h>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>

namespace parabola_win_widgets {

std::string LoadSyncedAdaptiveCardJson() {
  PWSTR localAppData = nullptr;
  std::filesystem::path cardPath =
      std::filesystem::temp_directory_path() / "PARABOLA" / "widgets" / "adaptive_card.json";
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &localAppData)) &&
      localAppData != nullptr) {
    cardPath = std::filesystem::path(localAppData) / L"PARABOLA" / L"widgets" / L"adaptive_card.json";
    CoTaskMemFree(localAppData);
  }
  std::ifstream in(cardPath, std::ios::binary);
  if (!in.is_open()) {
    return R"({"type":"AdaptiveCard","$schema":"http://adaptivecards.io/schemas/adaptive-card.json","version":"1.5","body":[{"type":"TextBlock","text":"PARABOLA Observatory","weight":"Bolder"},{"type":"TextBlock","text":"Open PARABOLA Widget Studio to sync your telemetry.","wrap":true}]})";
  }
  std::ostringstream ss;
  ss << in.rdbuf();
  return ss.str();
}

}  // namespace parabola_win_widgets
