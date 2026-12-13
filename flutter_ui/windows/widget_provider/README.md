# PARABOLA Windows 11 Widgets Board Provider (Opt-In)

When PARABOLA runs on Windows, `ParabolaWindowsPlugin` automatically writes:
- `%LOCALAPPDATA%\PARABOLA\widgets\widget_timeline.json`
- `%LOCALAPPDATA%\PARABOLA\widgets\adaptive_card.json` (Adaptive Card v1.5 JSON)

## Enabling Windows 11 Widgets Board COM Registration
1. Install Microsoft Windows App SDK (`Microsoft.WindowsAppSDK`) NuGet in a packaged MSIX solution.
2. Compile `ParabolaWidgetProvider.cpp` alongside an `IWidgetProvider` (`winrt::Microsoft::Windows::Widgets::Providers::IWidgetProvider`) COM class factory.
3. Declare `<uap3:Extension Category="windows.appExtension">` with `<uap3:AppExtension Name="com.microsoft.windows.widgets" ...>` inside your packaged `AppxManifest.xml`.
4. Leave default CMake untouched for portable zero-NuGet builds.
