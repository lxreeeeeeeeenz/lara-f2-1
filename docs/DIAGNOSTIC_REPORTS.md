# Diagnostic Reports Cleaner

`lara` can empty the system `DiagnosticReports`, CrashReporter, Analytics,
analytics database and RTCReporting folders that back
**Settings → Privacy & Security → Analytics & Improvements → Analytics Logs**
and the system diagnostic caches.

On iOS 27 the directory

```
/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.osanalytics/DiagnosticReports
```

is protected by the platform sandbox **storage class** `DiagnosticReports`.
A normal root file extension (the one `sbx_escape()` installs) is not enough:
the platform profile denies file access to that storage class unless the
process holds the matching private entitlement or a matching storage-class
sandbox extension.

The cleaner temporarily adds a file extension owned by `lara` to the target's
storage-class bucket, discovers the numeric storage-class id with
`sandbox_check()`, deletes the folder contents, then restores every kernel
field and bucket head it changed.

`rtcreportingd` watches its log folder with a vnode path monitor and recreates
an empty `RTCReporting_messageLog_*.txt` immediately after the active log is
deleted. While clearing that folder the cleaner briefly removes write
permission from `/private/var/mobile/Library/Logs/RTCReporting` so the refresh
fails, then restores the original mode; the folder stays empty until a real
new RTC event arrives.

## Requirements

1. Kernel R/W is ready (`Run Exploit`).
2. The sandbox escape has run (`Initialize System`, or run the autorun command
   below). The cleaner initializes VFS itself if needed.

## Usage

### App

`Tweaks → System → Diagnostic Reports → Clear Diagnostic Reports`

The entry is only enabled while the sandbox escape is active. The folders
themselves are left in place; ownership and modes changed temporarily to remove
root-owned children are restored.

### Scripted autorun

```sh
xcrun devicectl device process launch --console --terminate-existing \
  --device <UDID> <bundle-id> -- -clear-diagreports
```

The app logs to `Documents/lara_autorun.log` inside its data container. A
successful run ends with:

```
[diag] diagnostic reports cleanup done removed=<n> failed=0 ok=1
```

## Files

- `lara/kexploit/diagclean.{h,m}` — storage-class bypass and folder cleanup.
- `lara/kexploit/pe/apfs.m` — parent-namecache vnode lookup fallback for
  root-owned folders.
- `lara/views/tweaks/DiagReportsView.swift` — `Tweaks → System` UI.
- `lara/lara.swift` — `-clear-diagreports` autorun flag.

The cleanup requires the existing sandbox escape (`sbx_escape()`) to be active;
`-clear-diagreports` runs it before clearing.
