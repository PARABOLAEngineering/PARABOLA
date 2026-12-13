#ifndef RUNNER_PARABOLA_NOTIFICATIONS_WIN_H_
#define RUNNER_PARABOLA_NOTIFICATIONS_WIN_H_

#include <string>

namespace parabola {

// Makes Windows accept PARABOLA's toast notifications.
//
// Toasts are only shown for an AppUserModelID the shell knows. MSIX installs
// get one from their package identity. Portable and installer builds do not,
// so this sets the process AUMID and keeps a Start-menu shortcut carrying it
// (the documented way for unpackaged desktop apps), and registers the
// per-user `parabola:` URL protocol so clicking a toast opens its deep link
// (the runner already routes `parabola://v1/...` arguments into the app).
// Safe to call on every start; it only rewrites what is missing or stale.
void EnsureToastIdentity();

// The AppUserModelID toasts must be posted under (UTF-8).
std::string ToastAppUserModelId();

}  // namespace parabola

#endif  // RUNNER_PARABOLA_NOTIFICATIONS_WIN_H_
