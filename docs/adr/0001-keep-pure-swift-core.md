# [0001] Keep Pure Swift Core Instead of Go or Rust

## Status

Accepted, 2027-01-02

## Context

ClipboardTyper is a macOS-only menu-bar utility. Its core is tightly coupled to macOS frameworks: `TypingEngine.swift`, `KeyMapping.swift`, `PermissionManager.swift`, `StalePermissionCleanup.swift`, and `Config.swift` use `NSAppleScript` and System Events, Carbon `RegisterEventHotKey`, `CGEventSource`, `AXIsProcessTrustedWithOptions`, `AEDeterminePermissionToAutomateTarget`, `Security.framework` `SecCodeCopySelf`, and `SMAppService.mainApp`.

Runtime throughput is intentionally throttled with `usleep` delays and cross-process AppleEvents to avoid dropped keys over RDP. The workload is not CPU-bound.

## Decision

Keep ClipboardTyper's core 100% pure Swift rather than splitting the UI into Swift and the core into Go or Rust.

## Consequences

- Positive:
  - One SwiftPM toolchain, defined by `Package.swift`.
  - No FFI/cgo or helper-subprocess boundary.
  - Straightforward whole-bundle ad-hoc signing through `build.sh`.
  - No split TCC attribution across helper binaries.
  - Low resident memory footprint of about 25 MB.
- Trade-offs and revisit triggers:
  - Revisit only if ClipboardTyper targets Windows or Linux for cross-platform core reuse, or introduces heavy protocol or compute workloads or non-Apple-ecosystem dependencies.

## References

- [`Package.swift`](../../Package.swift)
- [`build.sh`](../../build.sh)
- [`TypingEngine.swift`](../../Sources/TypingEngine.swift)
- [`PermissionManager.swift`](../../Sources/PermissionManager.swift)
- [`StalePermissionCleanup.swift`](../../Sources/StalePermissionCleanup.swift)
- [`Config.swift`](../../Sources/Config.swift)
