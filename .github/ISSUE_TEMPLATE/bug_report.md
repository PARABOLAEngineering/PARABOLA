name: Bug Report
description: Report a bug or unexpected behavior in PARABOLA
title: "[Bug]: "
labels: ["bug"]
body:
  - type: markdown
    attributes:
      value: Thank you for taking the time to help improve PARABOLA!
  - type: dropdown
    id: platform
    attributes:
      label: Platform & Distribution
      options:
        - Android (sideloaded APK)
        - Android (GitHub Release / Google Play)
        - Linux Desktop
        - macOS
        - Windows
        - iOS
        - Standalone Rust CLI / apheliond
    validations:
      required: true
  - type: input
    id: version
    attributes:
      label: App Version
      placeholder: "e.g. 1.0.0"
    validations:
      required: true
  - type: textarea
    id: description
    attributes:
      label: What happened?
      description: Clear description of the bug and what you expected to see.
    validations:
      required: true
  - type: textarea
    id: repro
    attributes:
      label: Steps to Reproduce
      placeholder: |
        1. Open Case Vault...
        2. Tap...
  - type: textarea
    id: logs
    attributes:
      label: Relevant Logs or Diagnostics (optional)
      description: Do not include private personal birth data if undesired; Developer Options → System Diagnostics can inspect intent bus output.
