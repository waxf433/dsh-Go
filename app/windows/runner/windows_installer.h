#ifndef RUNNER_WINDOWS_INSTALLER_H_
#define RUNNER_WINDOWS_INSTALLER_H_

#include <windows.h>

#include <cstdint>
#include <string>

namespace windows_installer {

struct InstallInfo {
  bool installed = false;
  std::wstring exe_path;
  std::wstring install_dir;
  int64_t free_bytes = 0;
};

// Reads HKCU\Software\Microsoft\Windows\CurrentVersion\Run\DSHGo.
bool GetAutoStart();

// Writes or removes HKCU\Software\Microsoft\Windows\CurrentVersion\Run\DSHGo.
bool SetAutoStart(bool enabled, const std::wstring& exe_path);

// Resolves install directory, marker presence, and available disk space.
InstallInfo GetInstallInfo(const std::wstring& exe_path);

}  // namespace windows_installer

#endif  // RUNNER_WINDOWS_INSTALLER_H_
