#include "parabola_windows_plugin.h"
#include "parabola_notifications_win.h"

#include <appmodel.h>
#include <dpapi.h>
#include <flutter/standard_method_codec.h>
#include <roapi.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wincrypt.h>
#include <windows.applicationmodel.h>
#include <winstring.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cmath>
#include <cstdlib>
#include <cwchar>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <system_error>
#include <thread>
#include <timezoneapi.h>

namespace {

constexpr char kChannelName[] = "science.deptoftheunseen.parabola/platform";

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int needed = MultiByteToWideChar(
      CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(
      CP_UTF8, 0, utf8.c_str(), static_cast<int>(utf8.size()), out.data(), needed);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  const int needed = WideCharToMultiByte(
      CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
      nullptr, 0, nullptr, nullptr);
  if (needed <= 0) return std::string();
  std::string out(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(
      CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
      out.data(), needed, nullptr, nullptr);
  return out;
}

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

std::string InferMimeType(const std::string& filename) {
  const auto dot = filename.rfind('.');
  if (dot == std::string::npos) return "application/octet-stream";
  const std::string ext = ToLowerAscii(filename.substr(dot + 1));
  if (ext == "png") return "image/png";
  if (ext == "jpg" || ext == "jpeg") return "image/jpeg";
  if (ext == "webp") return "image/webp";
  if (ext == "pdf") return "application/pdf";
  if (ext == "parabola") return "application/vnd.parabola+json";
  if (ext == "parabola-backup") return "application/vnd.parabola.backup+json";
  if (ext == "txt" || ext == "md" || ext == "toml" || ext == "csv") {
    return "text/plain";
  }
  return "application/octet-stream";
}

void AppendJsonEscaped(std::ostringstream& os, const std::string& s) {
  os << '"';
  for (unsigned char ch : s) {
    switch (ch) {
      case '"': os << "\\\""; break;
      case '\\': os << "\\\\"; break;
      case '\b': os << "\\b"; break;
      case '\f': os << "\\f"; break;
      case '\n': os << "\\n"; break;
      case '\r': os << "\\r"; break;
      case '\t': os << "\\t"; break;
      default:
        if (ch < 0x20) {
          char buf[8];
          snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(ch));
          os << buf;
        } else {
          os << static_cast<char>(ch);
        }
    }
  }
  os << '"';
}

void EncodableToJsonStream(std::ostringstream& os, const flutter::EncodableValue& val) {
  if (val.IsNull()) {
    os << "null";
  } else if (const auto* b = std::get_if<bool>(&val)) {
    os << (*b ? "true" : "false");
  } else if (const auto* i32 = std::get_if<int32_t>(&val)) {
    os << *i32;
  } else if (const auto* i64 = std::get_if<int64_t>(&val)) {
    os << *i64;
  } else if (const auto* d = std::get_if<double>(&val)) {
    if (std::isfinite(*d)) {
      os << *d;
    } else {
      os << "null";
    }
  } else if (const auto* s = std::get_if<std::string>(&val)) {
    AppendJsonEscaped(os, *s);
  } else if (const auto* list = std::get_if<flutter::EncodableList>(&val)) {
    os << '[';
    for (size_t i = 0; i < list->size(); ++i) {
      if (i > 0) os << ',';
      EncodableToJsonStream(os, (*list)[i]);
    }
    os << ']';
  } else if (const auto* map = std::get_if<flutter::EncodableMap>(&val)) {
    os << '{';
    bool first = true;
    for (const auto& kv : *map) {
      if (!first) os << ',';
      first = false;
      if (const auto* ks = std::get_if<std::string>(&kv.first)) {
        AppendJsonEscaped(os, *ks);
      } else {
        os << "\"key\"";
      }
      os << ':';
      EncodableToJsonStream(os, kv.second);
    }
    os << '}';
  } else {
    os << "null";
  }
}

std::filesystem::path GetWindowsWidgetsDir() {
  PWSTR localAppData = nullptr;
  std::filesystem::path dir = std::filesystem::temp_directory_path() / "PARABOLA" / "widgets";
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &localAppData)) &&
      localAppData != nullptr) {
    dir = std::filesystem::path(localAppData) / L"PARABOLA" / L"widgets";
    CoTaskMemFree(localAppData);
  }
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  return dir;
}

bool WriteWindowsWidgetBundle(const flutter::EncodableMap* args) {
  if (!args) return false;
  const auto dir = GetWindowsWidgetsDir();
  std::ostringstream timeline_os;
  EncodableToJsonStream(timeline_os, flutter::EncodableValue(*args));
  {
    std::ofstream out(dir / "widget_timeline.json", std::ios::binary | std::ios::trunc);
    if (!out.is_open()) return false;
    const std::string s = timeline_os.str();
    out.write(s.data(), static_cast<std::streamsize>(s.size()));
    if (!out.good()) return false;
  }
  auto card_it = args->find(flutter::EncodableValue("adaptiveCard"));
  if (card_it != args->end() && !card_it->second.IsNull()) {
    std::ostringstream card_os;
    EncodableToJsonStream(card_os, card_it->second);
    std::ofstream card_out(dir / "adaptive_card.json", std::ios::binary | std::ios::trunc);
    if (card_out.is_open()) {
      const std::string cs = card_os.str();
      card_out.write(cs.data(), static_cast<std::streamsize>(cs.size()));
    }
  }
  return true;
}

struct MonitorEnumContext {
  int count = 0;
  std::string secondary_name;
  int width = 0;
  int height = 0;
};

BOOL CALLBACK MonitorEnumCallback(
    HMONITOR monitor, HDC hdc, LPRECT rect, LPARAM data) {
  auto* ctx = reinterpret_cast<MonitorEnumContext*>(data);
  MONITORINFOEXW mi;
  ZeroMemory(&mi, sizeof(mi));
  mi.cbSize = sizeof(mi);
  if (GetMonitorInfoW(monitor, &mi)) {
    ctx->count += 1;
    if ((mi.dwFlags & MONITORINFOF_PRIMARY) == 0 && ctx->secondary_name.empty()) {
      ctx->secondary_name = WideToUtf8(mi.szDevice);
      ctx->width = mi.rcMonitor.right - mi.rcMonitor.left;
      ctx->height = mi.rcMonitor.bottom - mi.rcMonitor.top;
    }
  }
  return TRUE;
}

std::optional<std::string> ReadBundleIfParabola(const std::filesystem::path& path) {
  std::error_code ec;
  if (!std::filesystem::is_regular_file(path, ec)) return std::nullopt;
  const auto sz = std::filesystem::file_size(path, ec);
  if (ec || sz == 0 || sz > 4 * 1024 * 1024) return std::nullopt;
  const std::string ext = ToLowerAscii(WideToUtf8(path.extension().wstring()));
  if (ext != ".parabola" && ext != ".json") return std::nullopt;

  std::ifstream ifs(path, std::ios::binary);
  if (!ifs.is_open()) return std::nullopt;
  std::ostringstream ss;
  ss << ifs.rdbuf();
  const std::string text = ss.str();
  if (text.find("parabola-bundle-v1") != std::string::npos) {
    return text;
  }
  return std::nullopt;
}

constexpr UINT kWmLocationReady = WM_APP + 42;
constexpr wchar_t kLocationMsgClass[] = L"ParabolaLocationDispatchClass";

struct PendingLocationResult {
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
  flutter::EncodableMap payload;
};

LRESULT CALLBACK LocationDispatchWndProc(
    HWND hwnd, UINT msg, WPARAM wparam, LPARAM lparam) {
  if (msg == kWmLocationReady) {
    std::unique_ptr<PendingLocationResult> item(
        reinterpret_cast<PendingLocationResult*>(lparam));
    if (item && item->result) {
      item->result->Success(flutter::EncodableValue(std::move(item->payload)));
    }
    return 0;
  }
  return DefWindowProcW(hwnd, msg, wparam, lparam);
}

std::string DetectWindowsTimezoneKey() {
  DYNAMIC_TIME_ZONE_INFORMATION dtzi;
  ZeroMemory(&dtzi, sizeof(dtzi));
  if (GetDynamicTimeZoneInformation(&dtzi) != TIME_ZONE_ID_INVALID) {
    std::string key = WideToUtf8(dtzi.TimeZoneKeyName);
    if (!key.empty()) return key;
    std::string std_name = WideToUtf8(dtzi.StandardName);
    if (!std_name.empty()) return std_name;
  }
  return "UTC";
}

flutter::EncodableMap QueryWindowsLocation() {
  const std::string tz_fallback = DetectWindowsTimezoneKey();
  flutter::EncodableMap out;
  out[flutter::EncodableValue("timezone")] = flutter::EncodableValue(tz_fallback);

  SECURITY_ATTRIBUTES sa;
  ZeroMemory(&sa, sizeof(sa));
  sa.nLength = sizeof(sa);
  sa.bInheritHandle = TRUE;

  HANDLE read_pipe = nullptr;
  HANDLE write_pipe = nullptr;
  if (!CreatePipe(&read_pipe, &write_pipe, &sa, 0)) {
    out[flutter::EncodableValue("source")] = flutter::EncodableValue("timezone");
    return out;
  }
  SetHandleInformation(read_pipe, HANDLE_FLAG_INHERIT, 0);

  STARTUPINFOW si;
  ZeroMemory(&si, sizeof(si));
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;
  si.hStdOutput = write_pipe;
  si.hStdError = write_pipe;

  PROCESS_INFORMATION pi;
  ZeroMemory(&pi, sizeof(pi));

  std::wstring cmd =
      L"powershell.exe -NoProfile -NonInteractive -Command \""
      L"$tz = [System.TimeZoneInfo]::Local.Id; "
      L"try { "
      L"Add-Type -AssemblyName System.Device -ErrorAction Stop; "
      L"$w = New-Object System.Device.Location.GeoCoordinateWatcher([System.Device.Location.GeoPositionAccuracy]::Default); "
      L"$w.TryStart($false, [TimeSpan]::FromMilliseconds(2200)) | Out-Null; "
      L"$sw = [Diagnostics.Stopwatch]::StartNew(); "
      L"while ($w.Status -eq 'Initializing' -and $sw.ElapsedMilliseconds -lt 2200) { Start-Sleep -Milliseconds 100 }; "
      L"$c = $w.Position.Location; "
      L"if (-not $c.IsUnknown) { Write-Output ('LAT=' + $c.Latitude + ';LON=' + $c.Longitude + ';TZ=' + $tz); exit 0 } "
      L"} catch {}; "
      L"Write-Output ('TZ=' + $tz)\"";

  std::string captured;
  if (CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, TRUE,
                     CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
    CloseHandle(write_pipe);
    write_pipe = nullptr;
    WaitForSingleObject(pi.hProcess, 3500);
    DWORD exit_code = STILL_ACTIVE;
    if (GetExitCodeProcess(pi.hProcess, &exit_code) && exit_code == STILL_ACTIVE) {
      TerminateProcess(pi.hProcess, 1);
    }
    char buf[512];
    DWORD bytes_read = 0;
    while (ReadFile(read_pipe, buf, sizeof(buf) - 1, &bytes_read, nullptr) &&
           bytes_read > 0) {
      captured.append(buf, bytes_read);
    }
    CloseHandle(pi.hProcess);
    CloseHandle(pi.hThread);
  }
  if (write_pipe != nullptr) CloseHandle(write_pipe);
  CloseHandle(read_pipe);

  const auto parse_kv = [&](const std::string& key) -> std::optional<std::string> {
    const std::string token = key + "=";
    const auto pos = captured.find(token);
    if (pos == std::string::npos) return std::nullopt;
    const auto start = pos + token.size();
    auto end = captured.find_first_of(";\r\n", start);
    if (end == std::string::npos) end = captured.size();
    std::string val = captured.substr(start, end - start);
    if (val.empty()) return std::nullopt;
    return val;
  };

  if (const auto tz_val = parse_kv("TZ")) {
    out[flutter::EncodableValue("timezone")] = flutter::EncodableValue(*tz_val);
  }
  if (const auto lat_s = parse_kv("LAT")) {
    if (const auto lon_s = parse_kv("LON")) {
      char* end_la = nullptr;
      char* end_lo = nullptr;
      const double la = std::strtod(lat_s->c_str(), &end_la);
      const double lo = std::strtod(lon_s->c_str(), &end_lo);
      if (end_la != lat_s->c_str() && end_lo != lon_s->c_str() &&
          std::abs(la) <= 90.0 && std::abs(lo) <= 180.0) {
        out[flutter::EncodableValue("lat")] = flutter::EncodableValue(la);
        out[flutter::EncodableValue("lon")] = flutter::EncodableValue(lo);
        out[flutter::EncodableValue("source")] =
            flutter::EncodableValue("windows_location");
        return out;
      }
    }
  }
  out[flutter::EncodableValue("source")] = flutter::EncodableValue("timezone");
  return out;
}

}  // namespace

ParabolaWindowsPlugin::ParabolaWindowsPlugin(
    flutter::FlutterEngine* engine, HWND hwnd)
    : hwnd_(hwnd) {
  WNDCLASSW wc;
  ZeroMemory(&wc, sizeof(wc));
  wc.lpfnWndProc = LocationDispatchWndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = kLocationMsgClass;
  RegisterClassW(&wc);
  msg_hwnd_ = CreateWindowExW(
      0, kLocationMsgClass, L"", 0, 0, 0, 0, 0,
      HWND_MESSAGE, nullptr, GetModuleHandleW(nullptr), nullptr);

  ConfigureVaultDirectory();
  parabola::EnsureToastIdentity();
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine->messenger(), kChannelName,
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        HandleMethodCall(call, std::move(result));
      });
}

ParabolaWindowsPlugin::~ParabolaWindowsPlugin() {
  if (alive_) *alive_ = false;
  if (msg_hwnd_ != nullptr) {
    DestroyWindow(msg_hwnd_);
    msg_hwnd_ = nullptr;
  }
}

void ParabolaWindowsPlugin::ConfigureVaultDirectory() {
  PWSTR local_app_data = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local_app_data)) &&
      local_app_data != nullptr) {
    std::filesystem::path vault(local_app_data);
    CoTaskMemFree(local_app_data);
    vault /= "PARABOLA_VAULT";
    std::error_code ec;
    std::filesystem::create_directories(vault / "cases", ec);
    const std::wstring wvault = vault.wstring();
    SetEnvironmentVariableW(L"PARABOLA_VAULT_DIR", wvault.c_str());
  }
}

void ParabolaWindowsPlugin::IngestCommandLineArgs(const std::vector<std::string>& args) {
  for (const auto& raw : args) {
    if (raw.rfind("parabola://v1/", 0) == 0) {
      flutter::EncodableMap payload;
      payload[flutter::EncodableValue("type")] = flutter::EncodableValue("share_payload");
      payload[flutter::EncodableValue("shareText")] = flutter::EncodableValue(raw);
      initial_incoming_payload_ = std::move(payload);
      return;
    }
    const std::filesystem::path p(Utf8ToWide(raw));
    if (const auto bundle_text = ReadBundleIfParabola(p)) {
      flutter::EncodableMap payload;
      payload[flutter::EncodableValue("type")] = flutter::EncodableValue("share_payload");
      payload[flutter::EncodableValue("shareText")] = flutter::EncodableValue(*bundle_text);
      initial_incoming_payload_ = std::move(payload);
      return;
    }
  }
}

void ParabolaWindowsPlugin::NotifyDisplayChanged() {
  if (!channel_) return;
  auto status = CurrentExternalDisplayStatus();
  channel_->InvokeMethod(
      "onExternalDisplayChanged",
      std::make_unique<flutter::EncodableValue>(std::move(status)));
}

void ParabolaWindowsPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  const std::string& method = call.method_name();

  if (method == "getNotificationIdentity") {
    result->Success(flutter::EncodableValue(parabola::ToastAppUserModelId()));
    return;
  }

  if (method == "pickFiles") {
    result->Success(PickFiles(args));
    return;
  }

  if (method == "saveDocument") {
    result->Success(SaveDocument(args));
    return;
  }

  if (method == "pickDirectory") {
    result->Success(PickDirectory());
    return;
  }

  if (method == "openFile") {
    std::string path;
    if (args) {
      auto it = args->find(flutter::EncodableValue("path"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) path = *s;
      }
    }
    if (path.empty()) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    const HINSTANCE res = ShellExecuteW(
        hwnd_, L"open", Utf8ToWide(path).c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    result->Success(flutter::EncodableValue(reinterpret_cast<INT_PTR>(res) > 32));
    return;
  }

  if (method == "shareNearby" || method == "shareFile") {
    std::string path;
    if (args) {
      auto it = args->find(flutter::EncodableValue("path"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) path = *s;
      }
    }
    result->Success(flutter::EncodableValue(ShareNearbyFile(path)));
    return;
  }

  if (method == "shareText") {
    result->Success(flutter::EncodableValue(false));
    return;
  }

  if (method == "getExternalDisplayStatus") {
    result->Success(flutter::EncodableValue(CurrentExternalDisplayStatus()));
    return;
  }

  if (method == "openCastPicker") {
    result->Success(flutter::EncodableValue(OpenCastSettingsPicker()));
    return;
  }

  if (method == "pushExternalStageState" || method == "disconnectExternalDisplay") {
    result->Success(flutter::EncodableValue(false));
    return;
  }

  if (method == "consumeInitialIncomingIntent") {
    if (initial_incoming_payload_.has_value()) {
      flutter::EncodableValue out(*initial_incoming_payload_);
      initial_incoming_payload_.reset();
      result->Success(out);
    } else {
      result->Success();
    }
    return;
  }

  if (method == "openExternalUrl") {
    std::string url;
    if (args) {
      auto it = args->find(flutter::EncodableValue("url"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) url = *s;
      }
    }
    result->Success(flutter::EncodableValue(OpenExternalUrl(url)));
    return;
  }

  if (method == "getMessagingCapabilities" || method == "stageNativeStickerPack") {
    PWSTR localAppData = nullptr;
    std::filesystem::path stickerDir = std::filesystem::temp_directory_path() / "PARABOLA" / "stickers";
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &localAppData)) &&
        localAppData != nullptr) {
      stickerDir = std::filesystem::path(localAppData) / L"PARABOLA" / L"stickers";
      CoTaskMemFree(localAppData);
    }
    std::error_code ec;
    std::filesystem::create_directories(stickerDir, ec);
    const std::string dirUtf8 = WideToUtf8(stickerDir.wstring());
    if (method == "stageNativeStickerPack") {
      result->Success(flutter::EncodableValue(dirUtf8));
      return;
    }
    flutter::EncodableMap caps;
    caps[flutter::EncodableValue("platform")] = flutter::EncodableValue("windows");
    caps[flutter::EncodableValue("supportsRichStickers")] = flutter::EncodableValue(true);
    caps[flutter::EncodableValue("supportsStickerPacks")] = flutter::EncodableValue(true);
    caps[flutter::EncodableValue("googleMessagesAvailable")] = flutter::EncodableValue(false);
    caps[flutter::EncodableValue("iMessageExtensionAvailable")] = flutter::EncodableValue(false);
    caps[flutter::EncodableValue("stagingDir")] = flutter::EncodableValue(dirUtf8);
    result->Success(flutter::EncodableValue(caps));
    return;
  }

  if (method == "shareRichSticker") {
    std::string path;
    if (args) {
      auto it = args->find(flutter::EncodableValue("path"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) path = *s;
      }
    }
    if (path.empty()) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    const std::wstring wpath = Utf8ToWide(path);
    HINSTANCE res = ShellExecuteW(hwnd_, L"open", wpath.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    result->Success(flutter::EncodableValue(reinterpret_cast<INT_PTR>(res) > 32));
    return;
  }

  if (method == "detectCurrentLocation") {
    HWND target_msg_hwnd = msg_hwnd_;
    auto alive = alive_;
    if (target_msg_hwnd == nullptr) {
      flutter::EncodableMap tz_only;
      tz_only[flutter::EncodableValue("timezone")] =
          flutter::EncodableValue(DetectWindowsTimezoneKey());
      tz_only[flutter::EncodableValue("source")] =
          flutter::EncodableValue("timezone");
      result->Success(flutter::EncodableValue(std::move(tz_only)));
      return;
    }
    auto* raw_pending = new PendingLocationResult{std::move(result), {}};
    std::thread([target_msg_hwnd, alive, raw_pending]() {
      raw_pending->payload = QueryWindowsLocation();
      if (alive && *alive && IsWindow(target_msg_hwnd)) {
        if (!PostMessageW(target_msg_hwnd, kWmLocationReady, 0,
                          reinterpret_cast<LPARAM>(raw_pending))) {
          delete raw_pending;
        }
      } else {
        delete raw_pending;
      }
    }).detach();
    return;
  }

  if (method == "getPlatformSecurityCapabilities") {
    result->Success(flutter::EncodableValue(GetPlatformSecurityCapabilities()));
    return;
  }

  if (method == "authenticateAndGetPlatformKey") {
    std::string key_id = "parabola_vault_default";
    if (args) {
      auto it = args->find(flutter::EncodableValue("keyId"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second);
            s != nullptr && !s->empty()) {
          key_id = *s;
        }
      }
    }
    result->Success(AuthenticateAndGetPlatformKey(key_id));
    return;
  }

  if (method == "deletePlatformKey") {
    std::string key_id = "parabola_vault_default";
    if (args) {
      auto it = args->find(flutter::EncodableValue("keyId"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second);
            s != nullptr && !s->empty()) {
          key_id = *s;
        }
      }
    }
    result->Success(flutter::EncodableValue(DeletePlatformKey(key_id)));
    return;
  }

  if (method == "getWidgetCapabilities") {
    flutter::EncodableMap caps;
    caps[flutter::EncodableValue("supported")] = flutter::EncodableValue(true);
    caps[flutter::EncodableValue("canPinWidgets")] = flutter::EncodableValue(false);
    caps[flutter::EncodableValue("platformKind")] = flutter::EncodableValue("windows");
    caps[flutter::EncodableValue("supportsLockScreen")] = flutter::EncodableValue(false);
    caps[flutter::EncodableValue("setupSummary")] = flutter::EncodableValue(
        "Writes widget_timeline.json & Adaptive Card v1.5 JSON to %LOCALAPPDATA%\\PARABOLA\\widgets\\.");
    result->Success(flutter::EncodableValue(caps));
    return;
  }

  if (method == "syncWidgetTimeline") {
    result->Success(flutter::EncodableValue(WriteWindowsWidgetBundle(args)));
    return;
  }

  result->NotImplemented();
}

flutter::EncodableValue ParabolaWindowsPlugin::PickFiles(
    const flutter::EncodableMap* args) {
  bool allow_multiple = true;
  if (args) {
    auto it = args->find(flutter::EncodableValue("allowMultiple"));
    if (it != args->end()) {
      if (const auto* b = std::get_if<bool>(&it->second)) allow_multiple = *b;
    }
  }

  flutter::EncodableList picked;
  IFileOpenDialog* dialog = nullptr;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&dialog))) ||
      dialog == nullptr) {
    return flutter::EncodableValue(picked);
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    options |= FOS_FILEMUSTEXIST | FOS_PATHMUSTEXIST;
    if (allow_multiple) options |= FOS_ALLOWMULTISELECT;
    dialog->SetOptions(options);
  }

  if (SUCCEEDED(dialog->Show(hwnd_))) {
    IShellItemArray* items = nullptr;
    if (SUCCEEDED(dialog->GetResults(&items)) && items != nullptr) {
      DWORD count = 0;
      items->GetCount(&count);
      for (DWORD i = 0; i < count; ++i) {
        IShellItem* item = nullptr;
        if (SUCCEEDED(items->GetItemAt(i, &item)) && item != nullptr) {
          PWSTR wpath = nullptr;
          if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &wpath)) &&
              wpath != nullptr) {
            std::filesystem::path fs_path(wpath);
            CoTaskMemFree(wpath);
            std::error_code ec;
            const auto sz = std::filesystem::file_size(fs_path, ec);
            const std::string utf8_path = WideToUtf8(fs_path.wstring());
            const std::string name = WideToUtf8(fs_path.filename().wstring());
            flutter::EncodableMap entry;
            entry[flutter::EncodableValue("path")] = flutter::EncodableValue(utf8_path);
            entry[flutter::EncodableValue("name")] = flutter::EncodableValue(name);
            entry[flutter::EncodableValue("sizeBytes")] =
                flutter::EncodableValue(ec ? static_cast<int64_t>(0) : static_cast<int64_t>(sz));
            entry[flutter::EncodableValue("mimeType")] =
                flutter::EncodableValue(InferMimeType(name));
            picked.push_back(flutter::EncodableValue(std::move(entry)));
          }
          item->Release();
        }
      }
      items->Release();
    }
  }
  dialog->Release();
  return flutter::EncodableValue(picked);
}

bool ParabolaWindowsPlugin::ShareNearbyFile(const std::string& path) {
  if (path.empty()) return false;
  const std::filesystem::path fs_path(Utf8ToWide(path));
  std::error_code ec;
  if (!std::filesystem::exists(fs_path, ec)) return false;

  // Prefer Google Quick Share for Windows when installed on the machine.
  PWSTR pf = nullptr;
  std::vector<std::filesystem::path> nearby_candidates;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_ProgramFiles, 0, nullptr, &pf)) && pf) {
    nearby_candidates.push_back(
        std::filesystem::path(pf) / "Google" / "NearbyShare" / "nearby_share.exe");
    CoTaskMemFree(pf);
  }
  PWSTR lad = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &lad)) && lad) {
    nearby_candidates.push_back(
        std::filesystem::path(lad) / "Programs" / "Google" / "NearbyShare" / "nearby_share.exe");
    CoTaskMemFree(lad);
  }

  for (const auto& exe : nearby_candidates) {
    if (std::filesystem::exists(exe, ec)) {
      const std::wstring params = L"\"" + fs_path.wstring() + L"\"";
      const HINSTANCE h = ShellExecuteW(
          hwnd_, L"open", exe.wstring().c_str(), params.c_str(), nullptr, SW_SHOWNORMAL);
      if (reinterpret_cast<INT_PTR>(h) > 32) return true;
    }
  }

  // Fallback: open Windows Explorer highlighting the bundle/image for context-menu Nearby Sharing.
  const std::wstring explorer_args = L"/select,\"" + fs_path.wstring() + L"\"";
  const HINSTANCE h = ShellExecuteW(
      hwnd_, L"open", L"explorer.exe", explorer_args.c_str(), nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(h) > 32;
}

bool ParabolaWindowsPlugin::OpenCastSettingsPicker() {
  HINSTANCE h = ShellExecuteW(
      hwnd_, L"open", L"ms-settings-connectabledevices:devicediscovery",
      nullptr, nullptr, SW_SHOWNORMAL);
  if (reinterpret_cast<INT_PTR>(h) <= 32) {
    h = ShellExecuteW(
        hwnd_, L"open", L"ms-settings:connecteddevices",
        nullptr, nullptr, SW_SHOWNORMAL);
  }
  return reinterpret_cast<INT_PTR>(h) > 32;
}

flutter::EncodableMap ParabolaWindowsPlugin::CurrentExternalDisplayStatus() {
  MonitorEnumContext ctx;
  EnumDisplayMonitors(nullptr, nullptr, MonitorEnumCallback, reinterpret_cast<LPARAM>(&ctx));
  const bool has_external = ctx.count > 1;
  flutter::EncodableMap status;
  status[flutter::EncodableValue("connected")] = flutter::EncodableValue(has_external);
  status[flutter::EncodableValue("transport")] =
      flutter::EncodableValue(has_external ? "hdmi" : "none");
  status[flutter::EncodableValue("deviceName")] =
      flutter::EncodableValue(ctx.secondary_name);
  status[flutter::EncodableValue("width")] = flutter::EncodableValue(ctx.width);
  status[flutter::EncodableValue("height")] = flutter::EncodableValue(ctx.height);
  return status;
}

bool ParabolaWindowsPlugin::OpenExternalUrl(const std::string& url) {
  const std::string lower = ToLowerAscii(url);
  if (lower.rfind("https://", 0) != 0 && lower.rfind("http://", 0) != 0) {
    return false;
  }
  const HINSTANCE h = ShellExecuteW(
      hwnd_, L"open", Utf8ToWide(url).c_str(), nullptr, nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(h) > 32;
}

flutter::EncodableValue ParabolaWindowsPlugin::SaveDocument(
    const flutter::EncodableMap* args) {
  std::string source_path;
  std::string suggested_name = "parabola_backup.parabola-backup";
  if (args) {
    if (auto it = args->find(flutter::EncodableValue("sourcePath"));
        it != args->end()) {
      if (const auto* s = std::get_if<std::string>(&it->second)) {
        source_path = *s;
      }
    }
    if (auto it = args->find(flutter::EncodableValue("suggestedName"));
        it != args->end()) {
      if (const auto* s = std::get_if<std::string>(&it->second);
          s != nullptr && !s->empty()) {
        suggested_name = *s;
      }
    }
  }

  flutter::EncodableMap out;
  out[flutter::EncodableValue("saved")] = flutter::EncodableValue(false);

  const std::filesystem::path src(Utf8ToWide(source_path));
  std::error_code ec;
  if (source_path.empty() || !std::filesystem::is_regular_file(src, ec)) {
    return flutter::EncodableValue(out);
  }

  IFileSaveDialog* dialog = nullptr;
  if (FAILED(CoCreateInstance(CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&dialog))) ||
      dialog == nullptr) {
    return flutter::EncodableValue(out);
  }

  dialog->SetFileName(Utf8ToWide(suggested_name).c_str());
  if (SUCCEEDED(dialog->Show(hwnd_))) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dialog->GetResult(&item)) && item != nullptr) {
      PWSTR wpath = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &wpath)) &&
          wpath != nullptr) {
        const std::filesystem::path dest(wpath);
        CoTaskMemFree(wpath);
        if (std::filesystem::copy_file(
                src, dest, std::filesystem::copy_options::overwrite_existing, ec)) {
          out[flutter::EncodableValue("saved")] = flutter::EncodableValue(true);
          out[flutter::EncodableValue("path")] =
              flutter::EncodableValue(WideToUtf8(dest.wstring()));
          out[flutter::EncodableValue("name")] =
              flutter::EncodableValue(WideToUtf8(dest.filename().wstring()));
        }
      }
      item->Release();
    }
  }
  dialog->Release();
  return flutter::EncodableValue(out);
}

flutter::EncodableValue ParabolaWindowsPlugin::PickDirectory() {
  IFileOpenDialog* dialog = nullptr;
  if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&dialog))) ||
      dialog == nullptr) {
    return flutter::EncodableValue();
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_PATHMUSTEXIST);
  }

  flutter::EncodableValue result;
  if (SUCCEEDED(dialog->Show(hwnd_))) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dialog->GetResult(&item)) && item != nullptr) {
      PWSTR wpath = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &wpath)) &&
          wpath != nullptr) {
        std::wstring ws(wpath);
        CoTaskMemFree(wpath);
        result = flutter::EncodableValue(WideToUtf8(ws));
      }
      item->Release();
    }
  }
  dialog->Release();
  return result;
}

namespace {

std::string SanitizeKeyId(const std::string& raw) {
  std::string out;
  out.reserve(raw.size());
  for (unsigned char c : raw) {
    if (std::isalnum(c) || c == '_' || c == '-') {
      out.push_back(static_cast<char>(c));
    } else {
      out.push_back('_');
    }
  }
  return out.empty() ? std::string("parabola_vault_default") : out;
}

std::filesystem::path ResolveWindowsVaultKeyPath(const std::string& key_id) {
  std::filesystem::path base = std::filesystem::temp_directory_path();
  PWSTR localAppData = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &localAppData)) &&
      localAppData != nullptr) {
    base = std::filesystem::path(localAppData);
    CoTaskMemFree(localAppData);
  }
  return base / L"PARABOLA" / L"vault_keys" /
         Utf8ToWide(SanitizeKeyId(key_id) + ".dpapi");
}

std::string Base64EncodeBytes(const std::vector<BYTE>& bytes) {
  static constexpr char kAlphabet[] =
      "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string out;
  out.reserve(((bytes.size() + 2) / 3) * 4);
  size_t i = 0;
  while (i < bytes.size()) {
    const uint32_t b0 = bytes[i++];
    const bool has_b1 = i < bytes.size();
    const uint32_t b1 = has_b1 ? bytes[i++] : 0;
    const bool has_b2 = i < bytes.size();
    const uint32_t b2 = has_b2 ? bytes[i++] : 0;
    const uint32_t triple = (b0 << 16) | (b1 << 8) | b2;
    out.push_back(kAlphabet[(triple >> 18) & 0x3F]);
    out.push_back(kAlphabet[(triple >> 12) & 0x3F]);
    out.push_back(has_b1 ? kAlphabet[(triple >> 6) & 0x3F] : '=');
    out.push_back(has_b2 ? kAlphabet[triple & 0x3F] : '=');
  }
  return out;
}

}  // namespace

flutter::EncodableMap ParabolaWindowsPlugin::GetPlatformSecurityCapabilities() {
  flutter::EncodableMap map;
  map[flutter::EncodableValue("supported")] = flutter::EncodableValue(true);
  map[flutter::EncodableValue("isDeviceSecure")] = flutter::EncodableValue(true);
  map[flutter::EncodableValue("biometricAvailable")] = flutter::EncodableValue(false);
  map[flutter::EncodableValue("method")] = flutter::EncodableValue("windows_dpapi");
  map[flutter::EncodableValue("label")] =
      flutter::EncodableValue("Windows User Account Key (DPAPI)");
  return map;
}

flutter::EncodableValue ParabolaWindowsPlugin::AuthenticateAndGetPlatformKey(
    const std::string& key_id) {
  const std::filesystem::path key_path = ResolveWindowsVaultKeyPath(key_id);
  std::error_code ec;

  if (std::filesystem::is_regular_file(key_path, ec)) {
    std::ifstream ifs(key_path, std::ios::binary);
    if (ifs.good()) {
      std::vector<BYTE> enc(
          (std::istreambuf_iterator<char>(ifs)),
          std::istreambuf_iterator<char>());
      if (!enc.empty()) {
        DATA_BLOB in_blob{static_cast<DWORD>(enc.size()), enc.data()};
        DATA_BLOB out_blob{0, nullptr};
        if (CryptUnprotectData(&in_blob, nullptr, nullptr, nullptr, nullptr,
                               CRYPTPROTECT_UI_FORBIDDEN, &out_blob)) {
          std::vector<BYTE> plain(out_blob.pbData, out_blob.pbData + out_blob.cbData);
          LocalFree(out_blob.pbData);
          return flutter::EncodableValue(Base64EncodeBytes(plain));
        }
      }
    }
  }

  std::vector<BYTE> raw_key(32, 0);
  HCRYPTPROV hProv = 0;
  if (!CryptAcquireContextW(&hProv, nullptr, nullptr, PROV_RSA_FULL,
                            CRYPT_VERIFYCONTEXT | CRYPT_SILENT)) {
    return flutter::EncodableValue();
  }
  const BOOL rng_ok = CryptGenRandom(hProv, static_cast<DWORD>(raw_key.size()), raw_key.data());
  CryptReleaseContext(hProv, 0);
  if (!rng_ok) {
    return flutter::EncodableValue();
  }

  DATA_BLOB plain_blob{static_cast<DWORD>(raw_key.size()), raw_key.data()};
  DATA_BLOB enc_blob{0, nullptr};
  if (!CryptProtectData(&plain_blob, L"PARABOLA Vault Key", nullptr, nullptr,
                        nullptr, CRYPTPROTECT_UI_FORBIDDEN, &enc_blob)) {
    return flutter::EncodableValue();
  }

  std::filesystem::create_directories(key_path.parent_path(), ec);
  std::ofstream ofs(key_path, std::ios::binary | std::ios::trunc);
  if (ofs.good()) {
    ofs.write(reinterpret_cast<const char*>(enc_blob.pbData), enc_blob.cbData);
    ofs.close();
  }
  LocalFree(enc_blob.pbData);
  return flutter::EncodableValue(Base64EncodeBytes(raw_key));
}

bool ParabolaWindowsPlugin::DeletePlatformKey(const std::string& key_id) {
  std::error_code ec;
  const std::filesystem::path key_path = ResolveWindowsVaultKeyPath(key_id);
  if (!std::filesystem::exists(key_path, ec)) return true;
  return std::filesystem::remove(key_path, ec);
}
