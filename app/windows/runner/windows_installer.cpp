#include "windows_installer.h"

namespace windows_installer {
namespace {

constexpr wchar_t kRunKeyPath[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValueName[] = L"DSHGo";

std::wstring ParentDirectory(const std::wstring& path) {
  size_t pos = path.find_last_of(L"\\/");
  if (pos == std::wstring::npos) {
    return std::wstring();
  }
  if (pos == 2 && path[1] == L':') {
    return path.substr(0, 3);
  }
  return path.substr(0, pos);
}

bool FileExistsRegular(const std::wstring& path) {
  if (path.empty()) return false;
  DWORD attrs = ::GetFileAttributesW(path.c_str());
  return attrs != INVALID_FILE_ATTRIBUTES &&
         (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

}  // namespace

bool GetAutoStart() {
  HKEY key = nullptr;
  if (::RegOpenKeyExW(HKEY_CURRENT_USER, kRunKeyPath, 0, KEY_QUERY_VALUE,
                      &key) != ERROR_SUCCESS) {
    return false;
  }
  DWORD type = 0;
  DWORD size = 0;
  LONG query = ::RegQueryValueExW(key, kRunValueName, nullptr, &type, nullptr,
                                  &size);
  ::RegCloseKey(key);
  return query == ERROR_SUCCESS &&
         (type == REG_SZ || type == REG_EXPAND_SZ) &&
         size > sizeof(wchar_t);
}

bool SetAutoStart(bool enabled, const std::wstring& exe_path) {
  HKEY key = nullptr;
  LONG open = ::RegCreateKeyExW(HKEY_CURRENT_USER, kRunKeyPath, 0, nullptr,
                                REG_OPTION_NON_VOLATILE, KEY_SET_VALUE, nullptr,
                                &key, nullptr);
  if (open != ERROR_SUCCESS) {
    return false;
  }

  LONG status = ERROR_SUCCESS;
  if (enabled) {
    if (exe_path.empty()) {
      ::RegCloseKey(key);
      return false;
    }
    std::wstring command = L"\"" + exe_path + L"\" --minimized";
    DWORD bytes = static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t));
    status = ::RegSetValueExW(
        key, kRunValueName, 0, REG_SZ,
        reinterpret_cast<const BYTE*>(command.c_str()), bytes);
  } else {
    status = ::RegDeleteValueW(key, kRunValueName);
    if (status == ERROR_FILE_NOT_FOUND) {
      status = ERROR_SUCCESS;
    }
  }
  ::RegCloseKey(key);
  return status == ERROR_SUCCESS;
}

InstallInfo GetInstallInfo(const std::wstring& exe_path) {
  InstallInfo info;
  info.exe_path = exe_path;
  info.install_dir = ParentDirectory(exe_path);
  if (!info.install_dir.empty()) {
    std::wstring marker = info.install_dir + L"\\.installed";
    std::wstring uninstaller = info.install_dir + L"\\unins000.exe";
    info.installed =
        FileExistsRegular(marker) || FileExistsRegular(uninstaller);

    // Measure free space on the OS temp volume where downloads land (not installDir,
    // which may live on a separate drive). Fall back to installDir if unavailable.
    wchar_t temp_dir[MAX_PATH + 1] = {};
    DWORD temp_len = ::GetTempPathW(MAX_PATH, temp_dir);
    const wchar_t* space_path = (temp_len > 0 && temp_len < MAX_PATH)
                                    ? temp_dir
                                    : info.install_dir.c_str();
    ULARGE_INTEGER free_avail{};
    if (::GetDiskFreeSpaceExW(space_path, &free_avail, nullptr, nullptr)) {
      info.free_bytes = static_cast<int64_t>(free_avail.QuadPart);
    }
  }
  return info;
}

}  // namespace windows_installer
