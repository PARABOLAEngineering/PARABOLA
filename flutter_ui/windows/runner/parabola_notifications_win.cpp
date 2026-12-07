#include "parabola_notifications_win.h"

#include <windows.h>
#include <appmodel.h>
#include <propvarutil.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <filesystem>
#include <vector>

namespace parabola {
namespace {

using Microsoft::WRL::ComPtr;

constexpr wchar_t kAumid[] = L"science.deptoftheunseen.parabola";
constexpr wchar_t kShortcutName[] = L"PARABOLA.lnk";

// System.AppUserModel.ID, defined here so no extra import library is needed.
const PROPERTYKEY kPkeyAppUserModelId = {
    {0x9F4C2855, 0x9F79, 0x4B39, {0xA8, 0xD0, 0xE1, 0xD4, 0x2D, 0xE1, 0xD5, 0xF3}},
    5};

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  const int needed = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                         static_cast<int>(wide.size()),
                                         nullptr, 0, nullptr, nullptr);
  if (needed <= 0) return std::string();
  std::string out(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), static_cast<int>(wide.size()),
                      out.data(), needed, nullptr, nullptr);
  return out;
}

bool IsPackaged() {
  UINT32 length = 0;
  return GetCurrentPackageFullName(&length, nullptr) !=
         APPMODEL_ERROR_NO_PACKAGE;
}

std::wstring PackagedAumid() {
  UINT32 length = 0;
  if (GetCurrentApplicationUserModelId(&length, nullptr) !=
          ERROR_INSUFFICIENT_BUFFER ||
      length == 0) {
    return std::wstring();
  }
  std::vector<wchar_t> buf(length);
  if (GetCurrentApplicationUserModelId(&length, buf.data()) != ERROR_SUCCESS) {
    return std::wstring();
  }
  return std::wstring(buf.data());
}

std::wstring ExePath() {
  std::vector<wchar_t> buf(MAX_PATH);
  for (;;) {
    const DWORD n = GetModuleFileNameW(nullptr, buf.data(),
                                       static_cast<DWORD>(buf.size()));
    if (n == 0) return std::wstring();
    if (n < buf.size()) return std::wstring(buf.data(), n);
    buf.resize(buf.size() * 2);
  }
}

std::filesystem::path ShortcutPath() {
  PWSTR programs = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_Programs, 0, nullptr, &programs)) ||
      programs == nullptr) {
    return {};
  }
  std::filesystem::path p(programs);
  CoTaskMemFree(programs);
  return p / kShortcutName;
}

// True when the shortcut at `path` already targets `exe` with our AUMID.
bool ShortcutIsCurrent(const std::filesystem::path& path,
                       const std::wstring& exe) {
  ComPtr<IShellLinkW> link;
  if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&link)))) {
    return false;
  }
  ComPtr<IPersistFile> file;
  if (FAILED(link.As(&file)) ||
      FAILED(file->Load(path.c_str(), STGM_READ))) {
    return false;
  }
  wchar_t target[MAX_PATH * 4] = {};
  if (FAILED(link->GetPath(target, ARRAYSIZE(target), nullptr,
                           SLGP_RAWPATH)) ||
      _wcsicmp(target, exe.c_str()) != 0) {
    return false;
  }
  ComPtr<IPropertyStore> store;
  if (FAILED(link.As(&store))) return false;
  PROPVARIANT value;
  PropVariantInit(&value);
  bool matches = false;
  if (SUCCEEDED(store->GetValue(kPkeyAppUserModelId, &value)) &&
      value.vt == VT_LPWSTR && value.pwszVal != nullptr) {
    matches = wcscmp(value.pwszVal, kAumid) == 0;
  }
  PropVariantClear(&value);
  return matches;
}

void WriteShortcut(const std::filesystem::path& path, const std::wstring& exe) {
  ComPtr<IShellLinkW> link;
  if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&link)))) {
    return;
  }
  link->SetPath(exe.c_str());
  link->SetWorkingDirectory(
      std::filesystem::path(exe).parent_path().c_str());
  link->SetDescription(L"PARABOLA");
  link->SetIconLocation(exe.c_str(), 0);

  ComPtr<IPropertyStore> store;
  if (FAILED(link.As(&store))) return;
  PROPVARIANT value;
  if (FAILED(InitPropVariantFromString(kAumid, &value))) return;
  const HRESULT set = store->SetValue(kPkeyAppUserModelId, value);
  PropVariantClear(&value);
  if (FAILED(set) || FAILED(store->Commit())) return;

  ComPtr<IPersistFile> file;
  if (SUCCEEDED(link.As(&file))) {
    file->Save(path.c_str(), TRUE);
  }
}

void SetUserString(const wchar_t* subkey, const wchar_t* name,
                   const std::wstring& value) {
  RegSetKeyValueW(HKEY_CURRENT_USER, subkey, name, REG_SZ, value.c_str(),
                  static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
}

// Per-user `parabola:` protocol -> this executable (matches the Linux
// desktop entry's x-scheme-handler/parabola). MSIX declares its own.
void RegisterProtocol(const std::wstring& exe) {
  const std::wstring command = L"\"" + exe + L"\" \"%1\"";
  wchar_t current[MAX_PATH * 4] = {};
  DWORD size = sizeof(current);
  if (RegGetValueW(HKEY_CURRENT_USER,
                   L"Software\\Classes\\parabola\\shell\\open\\command",
                   nullptr, RRF_RT_REG_SZ, nullptr, current,
                   &size) == ERROR_SUCCESS &&
      command == current) {
    return;
  }
  SetUserString(L"Software\\Classes\\parabola", nullptr, L"URL:PARABOLA");
  SetUserString(L"Software\\Classes\\parabola", L"URL Protocol", L"");
  SetUserString(L"Software\\Classes\\parabola\\DefaultIcon", nullptr,
                L"\"" + exe + L"\",0");
  SetUserString(L"Software\\Classes\\parabola\\shell\\open\\command", nullptr,
                command);
}

}  // namespace

void EnsureToastIdentity() {
  if (IsPackaged()) return;
  SetCurrentProcessExplicitAppUserModelID(kAumid);
  const std::wstring exe = ExePath();
  if (exe.empty()) return;
  const auto shortcut = ShortcutPath();
  if (!shortcut.empty() && !ShortcutIsCurrent(shortcut, exe)) {
    WriteShortcut(shortcut, exe);
  }
  RegisterProtocol(exe);
}

std::string ToastAppUserModelId() {
  if (IsPackaged()) {
    const std::wstring id = PackagedAumid();
    if (!id.empty()) return WideToUtf8(id);
  }
  return WideToUtf8(kAumid);
}

}  // namespace parabola
