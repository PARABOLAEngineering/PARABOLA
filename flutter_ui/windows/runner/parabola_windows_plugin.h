#ifndef RUNNER_PARABOLA_WINDOWS_PLUGIN_H_
#define RUNNER_PARABOLA_WINDOWS_PLUGIN_H_

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>
#include <windows.h>

#include <atomic>
#include <memory>
#include <optional>
#include <string>
#include <vector>

// Native Windows platform channel integration for Quick Share / Nearby file
// sharing, File Picker (IFileOpenDialog), Windows Cast / external display detection,
// PARABOLA Vault directory setup, and CLI file/URL argument ingestion.
class ParabolaWindowsPlugin {
 public:
  explicit ParabolaWindowsPlugin(flutter::FlutterEngine* engine, HWND hwnd);
  ~ParabolaWindowsPlugin();

  void IngestCommandLineArgs(const std::vector<std::string>& args);
  void NotifyDisplayChanged();

 private:
  void ConfigureVaultDirectory();
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableValue PickFiles(const flutter::EncodableMap* args);
  flutter::EncodableValue SaveDocument(const flutter::EncodableMap* args);
  flutter::EncodableValue PickDirectory();
  bool ShareNearbyFile(const std::string& path);
  bool OpenCastSettingsPicker();
  bool OpenExternalUrl(const std::string& url);
  flutter::EncodableMap GetPlatformSecurityCapabilities();
  flutter::EncodableValue AuthenticateAndGetPlatformKey(const std::string& key_id);
  bool DeletePlatformKey(const std::string& key_id);
  flutter::EncodableMap CurrentExternalDisplayStatus();

  HWND hwnd_;
  HWND msg_hwnd_ = nullptr;
  std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::optional<flutter::EncodableMap> initial_incoming_payload_;
};

#endif  // RUNNER_PARABOLA_WINDOWS_PLUGIN_H_
