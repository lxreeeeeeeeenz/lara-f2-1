<div align="center">
  <img src="lara.png" alt="Better lara-f2" width="180">
  <h1>Better lara-f2</h1>
  <p><b>Profile-driven ANE F2 plane-ID kernel R/W customization toolbox for iOS 27.</b><br>
  Maintained by <a href="https://github.com/Eld3rly">Eld3rly</a></p>
  <p><b>Latest Release</b> —
    <a href="https://github.com/Eld3rly/lara-f2/releases/latest/download/lara-f2.ipa"><code>lara-f2.ipa</code></a> ·
    <a href="https://github.com/Eld3rly/lara-f2/releases/latest/download/lara-f2.ipa.sha256"><code>lara-f2.ipa.sha256</code></a> ·
    <a href="https://github.com/Eld3rly/lara-f2/releases">All releases</a> ·
    <a href="https://github.com/Eld3rly/lara-f2/issues">Issues</a>
  </p>
  <p>
    <a href="https://github.com/Eld3rly/lara-f2">Source</a> •
    <a href="#build-from-source">Build</a> •
    <a href="#credits--licenses">Credits</a>
  </p>
</div>

> **Research / data-only kernel R/W.** Better lara-f2 is a **data-only** kernel read/write
> port: no read-only-zone writes, no kernel code execution, no persistence. Use it only on
> hardware you own or are explicitly authorized to test. Read the
> [disclaimer](#disclaimer--authorized-research) before building or running anything.

---

## What is Better lara-f2

**Better lara-f2** is a community-maintained fork of
[Ping-2o/lara-f2](https://github.com/Ping-2o/lara-f2), which itself is a fork of
[rooootdev/lara](https://github.com/rooootdev/lara). It turns the original lara customization
toolbox into a profile-driven, data-only ANE F2 plane-ID kernel R/W tool for iOS 27.

The project started from **Ping-2o's lara-f2 codebase** — huge thanks to Ping-2o for the
signed-profile architecture, the libkrw F2 backend integration, and the foundation this fork
builds on. **Better lara-f2 is maintained and integrated by
[Eld3rly](https://github.com/Eld3rly)**: he connected and unified the base lara-f2 project,
the Terminus runtime, device-support fixes, and the community fork patches credited below
into one build, and continues improving it from there — Terminus integration, MTE/wide-VA
hardening, device and tweak fixes, diagnostics, and release builds.

### What Better lara-f2 adds

- **Terminus Beta-5 runtime adapted to signed lara profiles** (`v2.0.x-terminus`):
  profile-driven carrier offsets, socket carrier, acknowledged bulk reads, and hybrid
  39-bit classic / 42-bit wide-VA selection.
- **iPhone18.x / iOS 27.0.1+ MTE fixes**: wide-VA aperture and SMR pointer handling,
  `IOMachPort` unwrap + vtable validation for the ANE engine-object scan, MTE-safe socket
  carrier path, and `aned` panic mitigations.
- **RemoteCall hardening**: LRU eviction for the shmem page cache, serialized Terminus
  session calls, bounded background-resume retries (no more infinite MTE retry loop),
  and A14/clone connection rotation.
- **3 App Bypass** that removes free-profile markers through `containermanagerd` using
  RemoteCall and its `com.apple.private.security.storage.AppBundles` entitlement.
- **Cyanide / customization polish**: live Gravity with shake/tilt, Home Screen Snow,
  Anime Clock, Dynamic Island Glow, status bar colors/time formats, Icon Shapes,
  SBCustomizer/Drag Coefficient/journal undo fixes.
- **Diagnostics & build quality**: signed-profile rejection reasons surfaced in logs/UI,
  permanent HomePreview Swift 6.2 type-check fix, APFS parent-namecache resolution,
  in-place VFS overwrite growth within a UBC page span, and safer profile/CI build scripts.
  Build 2.2.0 also stops the logger from dropping our own `[terminus]`/`[libkrw]`/`(offs)`/
  `[run]`/`[unblacklist]` lines when their error text contains `com.apple`,
  `Error Domain=` or `NSError` fragments.
- **ANE cache cleanup / storage growth fix (2.2.1)**: earlier lara-f2 and fork builds
  (including Better lara-f2 before build 147) generated a new compiler-clone package and
  compile key for every ANE model load. `aned`/`ANECompilerService` kept those compiled
  clone dirs under `Library/Caches/com.apple.aned/clones` and per-bundle
  `ModelAssetsCache` garbage in the protected DataVault, so System Data could grow by tens
  of GB. Fixed in build 147+ (four fixed package slots per architecture/operation, no
  retain-without-source-URL, container cleanup) and in 2.2.1 you can scan/clean old
  leftovers from **Tweaks → System → ANE Cache** (`Scan ANE Cache` → `Clean Lara ANE Cache`,
  live % + done/total, lara-owned entries only). iOS also reclaims old purgeable entries
  by itself after roughly 4–5 hours; manual cleanup is immediate and optional.
- **Unblacklist on iOS 26/27**: root-owned `MobileIdentityData` access ladder
  (`apfs_own`/`apfs_mod` with ownership/mode restore), legacy plist read/write, and `mis.db`
  ban-table clearing (`banned_profile_uuids`, `banned_cdhashes`, `online_auth` flags +
  WAL checkpoint).
- **Larp-iOS customization & saved profile** (integrated by Eld3rly from Lumid-Off/Larp-iOS):
  live Gravity with shake/tilt, Home Screen Snow, Anime Clock, Dynamic Island Glow, status
  bar colors/clock formats, Icon Shapes, Saved Tweaks profile with two-phase respring-aware
  restore, Panic Guard, Backup Manager, JSON export/import, and full Russian localization.
- **System maintenance & extra tweaks** (builds 112–113): Diagnostic Reports cleaner (`Tweaks → System`), Pullover Lite floating app host, Marketplace Enabler (3 App Bypass / EU region helper), App Switcher Grid controller refresh, iOS 27 Dock background/Dock grid fixes, and libkrw template-family fallback hardening.
- **Redesigned Liquid Glass UI** (builds 106–110): native iOS 26/27 tab bar and
  `.glassEffect`/`.glassProminent` controls, animated dark-purple aurora background,
  one-tap main screen running exploit → system → RemoteCall → saved tweaks with live
  progress and logs, persisted RemoteCall deactivate/restore state, unified translucent
  section blocks across all screens (opaque Files), and universal Saved Tweaks tracking
  for Larp effects, preference-domain tweaks, Liquid Glass, Fluidity and Cyanide tweaks.

**Verified locally on:** iPhone 17 Pro (`iPhone18,1`), iOS 27.0.1 (`24A446`) — exploit, System/sandbox, RemoteCall, ANE cache scan/clean and lifecycle resume.

---

## Releases & install

All IPA builds for this fork are published on the **fork's Releases page**:

- **Latest IPA:** https://github.com/Eld3rly/lara-f2/releases/latest/download/lara-f2.ipa
- **Latest SHA-256:** https://github.com/Eld3rly/lara-f2/releases/latest/download/lara-f2.ipa.sha256
- **All releases:** https://github.com/Eld3rly/lara-f2/releases

1. Download the latest `lara-f2.ipa` (and `lara-f2.ipa.sha256`) from the links above.
2. Verify the checksum.
3. Re-sign with your own Apple ID / development team if your device requires it.
4. Install with your sideloading tool of choice (Feather, AltStore/SideStore, Xcode,
   `devicectl`, etc.).

Do **not** use upstream Ping-2o release IPAs with this fork; they do not contain the
Better lara-f2 fixes.

---

## Supported iOS & devices

| | |
|---|---|
| **Supported iOS** | **27.0 – 27.2.1** (27.0 beta `24A5355q`, 27.0 `24A435`/`24A437`, 27.0.1 `24A446`, 27.2 `24B119`, 27.2.1 `24B156`, plus other 27.x builds covered by the profile DB) |
| **Verified device** | iPhone 17 Pro (`iPhone18,1`), iOS 27.0.1 (`24A446`) |
| **Profile source** | `https://lara-f2.pages.dev/v1/profile/<machine>/<build>.json` (Ed25519-signed, local cache) |
| **Slide leak** | LZFSE `bvxn` trigger on 27.0–27.2.1; decmpfs ResourceFork (CVE-2026-132412) where available. 27.3+ has neither leak and needs a seeded/cached slide — outside the supported range. |
| **Primitive** | Data-only arbitrary 64-bit kernel read/write (writable kernel memory only) |

Device-specific data comes from **signed offsets profiles** generated by
[Ping-2o/ios-offsets-db](https://github.com/Ping-2o/ios-offsets-db). The exploit verifies the
exact `hw.machine` + `kern.osversion` and fails closed when a profile is missing, invalid, or
incomplete. There are no hardcoded offset tables or machine/build compatibility gates in the
runtime path.

### Device support status

| Device / class | Status | Notes |
|---|---|---|
| iPhone 17 Pro (`iPhone18,1`), iOS 27.0.1 (`24A446`) | **Verified** | Maintainer device; build 95 tested end-to-end. |
| iPhone19,3 / arm64e.x1 / iPhone Duo | **Fork-tested, retest requested** | `CPU_SUBTYPE_ARM64E_X1` PAC detection, wide-VA IPC table handling, shared-cache slide translation, target-copy shared page for tagged heap pointers. |
| iPad 9 (`iPad12,1`, A13) | **Fork-tested, retest requested** | Transient `kread64` retries and OTA launchd RemoteCall fallback/retry ported from `cool3401`. |
| iPads (`iPad13,` M1 and `iPad16,10` M4, plus all other iPad models) | **Fork-tested / retest requested** | Build 2.2.0 disabled top-byte tag reinjection for `iPad13,*` M1 wide-VA models; build 2.2.1 (build 145+) extends that to **all iPad models** after an `iPad16,10 / 24A437` kernel data abort on a non-canonical `0xf5fffe...` pointer (Apple Silicon iPad 42-bit kernels carry no top-byte MTE tags; 39-bit iPads already have `preserve_tag=false`). `LARA_WIDE_PRESERVE_TAG=1/0` overrides. Also includes H13 compiler-clone fallback when a profile leaves `clone_architecture=null` (fixes aned code 57 / underlying `0x17` on M1 iPad `24B156`), physical-aperture normalization, 42-bit aperture checks, RemoteCall idle-thread selection and notification-driven iPadOS 27 lifecycle recovery from `Ammarrrrrrr` PR #286. |
| Other iOS 27.0–27.2.1 devices | **Profile-driven** | The signed profile index covers all iPhone machine IDs present in iOS 27 releases (`iPhone12,x` through `iPhone19,x`) plus iPad families; see [docs/PROFILE_COVERAGE.md](docs/PROFILE_COVERAGE.md). Use Settings → Device Report when reporting issues. |

---

## Features

### Exploit & runtime

- **ANE F2 plane-ID kernel R/W** — libkrw F2 backend plus the profile-driven Terminus
  runtime, socket carrier, and acknowledged bulk setup reads.
- **Initialize System** — hybrid VFS init + sandbox escape, with separate VFS-only and
  SBX-only modes.
- **RemoteCall** — SpringBoard and daemon sessions over the Terminus-style exception-reply
  path, with serialized calls, LRU shmem caching, and lifecycle-safe teardown/resume.
- **Guarded by design** — no read-only memory writes, no kernel code execution, no launchd
  persistence. Panic/ASLR/crashproc and launchd stash paths return errors or log only.

### Post-exploit & customization

- **File Manager** — VFS/namecache lookups, recursive search, file info, edit, upload,
  paste, and share.
- **Tweaks & theming** — SpringBoard Customizer, Liquid Glass, dirtyZero, Passcode Themes,
  Card Overwrite, Font Overwrite, MobileGestalt editor, SystemColor Patcher, Show Hidden
  Icons, App Decrypt, JIT Enabler.
- **Cyanide Home / Status / Tools ports** — Home Layout Extras, SBCustomizer extras, Gravity
  Lite, Dock/switcher tweaks, status bar and lock-screen tools, script runtime, cleaners,
  and more.
- **3 App Bypass, Unblacklist, VarClean, Custom Overwrite, OTA Updates, Screen Time,
  Extra Tools.**
- **Cylinder-Reborn / Fluidity ports** — bundled Lua effects and animation-speed tweaks.
- **Device Report** — Settings → Device Report builds a shareable diagnostic report with
  device/build identity, profile state/rejection reason, PAC/x1/wide-VA flags, runtime and
  RemoteCall state, and filtered `lara.log` excerpts.
- **Localization** — English, Russian (`ru`), Simplified Chinese (`zh-Hans`), Traditional
  Chinese (`zh-Hant`); selection in Settings → Language.

---

## Build from source

Requirements: macOS with **Xcode 26+** and the iOS 26+ SDK. The HomePreview Swift 6.2
type-check issue is fixed in-tree — no temporary source substitution is required.

```bash
# Unsigned/ad-hoc IPA via the repository script
chmod +x scripts/build_ipa.sh
./scripts/build_ipa.sh
# -> build/lara.ipa
```

Direct Release build:

```bash
xcodebuild \
  -project lara.xcodeproj \
  -scheme lara \
  -configuration Release \
  -sdk iphoneos \
  -arch arm64e \
  -derivedDataPath /tmp/lara_dd \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build
```

`scripts/build_ipa.sh` applies the app entitlements with `ldid`, packages `Payload/` into an
IPA, and validates the archive. Builds are local on macOS; this fork intentionally has no
GitHub Actions build workflow.

---

## Repository layout

```
lara/
  kexploit/
    libkrw.h/.m                 F2 backend + MTE/socket/clone/daemon carrier
    terminus_runtime/           Terminus Beta-5 core adapted to signed profiles
    offsets_profile.h/.m        signed profile verification, cache, validation
    offsets.m                   offsets apply, PAC/VA setup, profile init
    pe/sbx.m, pe/vfs.m, pe/vnode.m, pe/apfs.m   post-exploit SBX/VFS/namecache/APFS
    decrypt.h/.m, TaskRop/      App Decrypt, RemoteCall/session code
    ota.m, screentime.m         OTA/Screen Time support
  classes/
    laramgr.swift               exploit run, VFS/SBX/RemoteCall, lifecycle, host helpers
    RemoteProfileUpdater.swift  Worker fetch, Ed25519 verify, ETag cache
    Localization.swift          L()/LF() helpers and language picker
    Logger.swift, zipmgr.swift, tweaks/
    cyanide_*/ cylinder/ fluidity/   upstream tweak ports
  views/                        SwiftUI screens (app, tweaks, file manager, settings)
  PartyUI/                      reusable UI components
  en.lproj / ru.lproj / zh-Hans.lproj / zh-Hant.lproj   Localizable.strings
docs/                           EXPLOITATION, REMOTECALL, LIFECYCLE_FIX, PROFILE_COVERAGE, ...
scripts/, lara.xcodeproj        build files
```

---

## Documentation

| Document | Contents |
|---|---|
| [docs/EXPLOITATION.md](docs/EXPLOITATION.md) | ANE plane-ID bug, F2-A/F2-B, kernel R/W, KASLR slide pin, libkrw |
| [docs/POST_EXPLOIT_SBX_VFS.md](docs/POST_EXPLOIT_SBX_VFS.md) | SBX escape, VFS overwrite, namecache, APFS, App Decrypt, OTA/Screen Time |
| [docs/REMOTECALL.md](docs/REMOTECALL.md) | RemoteCall/Terminus session internals, exception handling, target selection |
| [docs/LIFECYCLE_FIX.md](docs/LIFECYCLE_FIX.md) | background/respring teardown, carrier suspend/resume, one-shot overlay |
| [docs/LIBKRW_API.md](docs/LIBKRW_API.md) | libkrw API and carrier context |
| [docs/SYSTEM_TWEAKS.md](docs/SYSTEM_TWEAKS.md) | preference tweaks and catalog |
| [docs/BUILD.md](docs/BUILD.md) | build/sign/install notes and CLI modes |

---

## Credits & licenses

### Better lara-f2

- **Eld3rly** — [github.com/Eld3rly](https://github.com/Eld3rly), **maintainer and integrator
  of Better lara-f2**: connected and unified the base lara-f2 project, Terminus Beta-5
  runtime, iPhone18.x / iOS 27.0.1 MTE and wide-VA carrier fixes, 3 App Bypass via
  `containermanagerd`, RemoteCall/LRU/serialization and lifecycle fixes,
  Cyanide/Cylinder/Gravity/IconShapes fixes, profile diagnostics, device-support
  fixes and community fork patches, build maintenance, and release builds.

### Base project & upstream

- **Ping-2o / lara-f2** — [github.com/Ping-2o/lara-f2](https://github.com/Ping-2o/lara-f2):
  **the base for this project**. Better lara-f2 started from Ping-2o's lara-f2 codebase and
  would not exist without it. Ping-2o's upstream work includes the signed-profile
  architecture, remote offsets, libkrw F2 backend integration, wide-VA/MTE pointer handling,
  profile-driven ANE templates/slide/leak fields, compiler-clone transport, lifecycle and
  respring fixes, and Chinese localization. This fork is maintained independently by Eld3rly
  with the goal of continuing to improve device support, stability, and the tweak experience.
- **Upstream lara** — [rooootdev/lara](https://github.com/rooootdev/lara) and contributors:
  roooot (main developer), wh1te4ever (kernel-exploit helper), Duy Tran (RemoteCall
  improvements), AppInstalleriOS (offsets), jailbreak.party (dirtyZero), lunginspector
  (frontend rewrite), Jurre (EditorView/PocketPoster Helper), neon (respring script, zipmgr,
  passcode themes, app decryption), Skadz (respring method), hxhlb (bug fixes), leminlimez
  (Cowabunga tweaks), and upstream credits including opa334 (ChOma/XPF), AlfieCG
  (`libgrabkernel2`), 0xjohnny (OTA blocker). See the lara repository for the full upstream
  history and license terms.
- **Terminus / Revealer team** — compiler-clone transport and profile field semantics adapted
  from Terminus; derived code is **GPL-3.0** (see
  [`lara/kexploit/LICENSE_Terminus.txt`](lara/kexploit/LICENSE_Terminus.txt)). Credits:
  0xjohnny (ANE exploit), ecc521 (freed-page KASLR resolver), forcequit (RemoteCall),
  htrowii (ANE research), weezerOSINT/Zword (tooling), Alfie CG (`libgrabkernel2`),
  opa334 (ChOma/XPF/Dopamine), wh1te4ever, Siguza (libkrw).
- **Cyanide** — feature/tweak logic and UI ports adapted from
  [kolbicz/Cyanide](https://github.com/kolbicz/Cyanide) (**AGPL-3.0**), with upstream credits
  opa334 (ChOma/XPF), wh1te4ever, rooootdev/lara, kolbicz, d1y/cyanide-ios, hxhlb (iPad Dock),
  tomt000 (Dynamic Stage inspiration), rpetrich (Powercuff), Julio Verne (Gravity), leminlimez
  (Nugget), and the Cyanide README credit list. License copies:
  `lara/classes/cyanide_{status,home,tools}/LICENSE_Cyanide_*_AGPL-3.0.txt`.
- **Fluidity** — animation-speed tweak logic and UI adapted from
  [RomashkaTea/Fluidity](https://github.com/RomashkaTea/Fluidity) (**GPL-3.0**), based on
  Terminus credits above. License: `lara/classes/fluidity/LICENSE_Fluidity_GPL-3.0.txt`;
  notice: `lara/classes/fluidity/NOTICE_Fluidity.txt`.
- **Cylinder-Reborn / Cylinder** — tweak logic, bundled Lua effect scripts and UI adapted
  from [ryannair05/Cylinder-Reborn](https://github.com/ryannair05/Cylinder-Reborn) (**MIT**),
  originally Cylinder by Reed Weichler (rweichler, MIT). Credits: Ryan Nair (ryannair05),
  Reed Weichler (rweichler), and bundled script contributors Beta382, JGTweaks, KnifeOfPi,
  Qaanol, ViktorX11, cylgom, gertab, r_idn, supermamon. Embedded Lua 5.5.1 is Copyright
  (c) 1994-2026 Lua.org, PUC-Rio (MIT). Licenses:
  `lara/classes/cylinder/LICENSE_Cylinder_MIT.txt`, `LICENSE_Lua_MIT.txt`;
  notice: `lara/classes/cylinder/NOTICE_Cylinder.txt`. Live SpringBoard per-frame Lua
  animation remains limited by the current RemoteCall-only primitives.
- **Community fork fixes** — thanks to the lara-f2 fork authors whose fixes were studied or
  adapted and unified into Better lara-f2:
  - `charlesqin7` — MTE IOMachPort unwrap / IOUserClient vtable guard;
  - `TomerGamerTV` — arm64e.x1 PAC / wide-VA IPC fixes, CpuDatap validation and shared-cache
    slide translation;
  - `ossieandco` — arm64e.x1 support, shared-page target copy and RemoteCall thread-exit
    safety;
  - `Ammarrrrrrr` — M1 iPad (`iPad13,4`, iPadOS 27.0.1 `24A446`) port: wide-VA pointer
    canonicalization, physical-aperture normalization, 42-bit aperture checks, RemoteCall
    idle-thread selection and notification-driven lifecycle recovery;
  - `Chromitsune` — iOS 26/27 offsets defaults and `iPhone18,3 / 24B156` `p_comm` (`0x55c`)
    override;
  - `Furiri443` — A14/39-bit clone rotation, PTOV cache, VFS overwrite growth and multi-session
    log history;
  - `cool3401` — iPad 9 / A13 `kread64` retries and OTA launchd RemoteCall fallback;
  - `lxreeeeeeeeenz` — bounded MTE resume retry and RemoteCall shmem cache work;
  - `remontsuri` — RemoteCall shmem page-cache LRU eviction;
  - `da-vinci-noob` — RemoteCall call serialization;
  - `IPPYZ` / `aidasjurk` — HomePreview Swift 6.2 type-check fixes; IPPYZ also contributed the MarketplaceEnabler port (original logic by `ichitaso` / `khanhduytran0` aintuitweaks);
  - `CHAMALY` — signed-profile rejection reason in UI/logs and libkrw template-family fallback fix;
  - `RyoKamui` — APFS parent-namecache path resolution and Diagnostic Reports cleaner;
  - `jacobyz211` — Pullover Lite floating app host, App Switcher controller refresh, iOS 27 Dock hide and Cyanide Beta 6 SBCustomizer, Drag Coefficient, journal undo and Dock grid fixes;
  - `cudatuda` — APFS immutable/internal flag clearing for 3 App Bypass;
  - **Lumid-Off / Larp-iOS** — customization suite (Gravity, Home Snow, Anime Clock, Dynamic Island Glow, status bar colors/clock, Icon Shapes), Saved Tweaks profile with two-phase restore / Panic Guard / Backup Manager / profile export-import, Russian localization base and runtime churn tuning; integrated and unified into Better lara-f2 by Eld3rly. Larp contributors: **rodrise1337** (runtime tuning, complete Russian localization) and **Mak5er** (Saved Tweaks profile / restore pipeline / backup manager / export-import). FlexClock anime clock artwork is credited to **tr3tol**.
- **libkrw** — libkrw-style kernel R/W API conventions.
- **CVE-2026-132412** — public decmpfs uninitialized-page leak writeup
  (<https://willenborg.dev/blog/missed-a-spot/>), used as a KASLR slide oracle where the
  signed profile enables the ResourceFork trigger.
- **ClearSword** — [TheRealClarity/ClearSword](https://github.com/TheRealClarity/ClearSword),
  style reference for documenting exploitation.
- **ios-offsets-db** — [Ping-2o/ios-offsets-db](https://github.com/Ping-2o/ios-offsets-db)
  (87 devices / 1557 profiles in the current index; Ed25519 signing; see [docs/PROFILE_COVERAGE.md](docs/PROFILE_COVERAGE.md)) and the read-only
  **https://lara-f2.pages.dev** Worker/Pages edge with D1 fetch stats.

**Licenses:** Better lara-f2 is distributed under the **GNU Affero General Public License
v3.0** (see [LICENSE](LICENSE)). The Terminus-derived compiler-clone transport is
**GPL-3.0** (`lara/kexploit/LICENSE_Terminus.txt`). The Cyanide ports are **AGPL-3.0**
(license copies in `lara/classes/cyanide_*/`), the Fluidity port is **GPL-3.0**
(`lara/classes/fluidity/LICENSE_Fluidity_GPL-3.0.txt`), and the Cylinder-Reborn/Cylinder
port plus embedded Lua 5.5.1 are **MIT** (`lara/classes/cylinder/LICENSE_Cylinder_MIT.txt`,
`LICENSE_Lua_MIT.txt`, `NOTICE_Cylinder.txt`); see `PORT_NOTES.md` for attribution.
Third-party components retain their licenses under `lara/licenses/`: ChOma (MIT), XPF
(MIT), `libgrabkernel2` (MIT), RootHideManagerApp (MIT).

---

## Current limitations

- **SPTM / TXM / AMFI are not bypassed.** Better lara-f2 provides data-only kernel R/W over
  writable kernel memory and userland root via existing primitives; it does not write
  protected read-only pages or inject unsigned code.
- **Profiles are exact-match and fail closed.** A missing, unsigned, tampered, or incomplete
  profile is rejected; check the `(offs)` log line for the verifier's reason.
- **iOS 27.3+ is unsupported** for this exploit chain: the ANE plane-ID bug is fixed in 27.3
  beta 1 and the slide-leak oracles are not available there.
- **3 App Bypass** needs `containermanagerd` RemoteCall access and the
  `com.apple.private.security.storage.AppBundles` entitlement; results depend on the active
  lifecycle session and are logged.
- **Unblacklist** clears legacy `MobileIdentityData` plists when they are regular files
  (`Rejections.plist`, `AuthListBannedUpps.plist`, `AuthListBannedCdHashes.plist`) and, on
  iOS 26+, clears local ban tables in `mis.db` (`banned_profile_uuids`, `banned_cdhashes`,
  rejected `online_auth` rows) after elevating ownership with `apfs_own`/`apfs_mod` and
  restoring it. It does **not** clear the OCSP cache (`ocspcache.sqlite3`) or bypass
  Apple's server-side PPQ/revocation checks; reboot after patching so
  `misagent`/`online-auth-agent`/`installd` reload the database. On iOS 27 the legacy plist
  paths may exist as empty directories — these are skipped and logged.
- **Some tweaks are experimental**: Gravity Lite, Cylinder live Lua animation, darkboard,
  and third-party Cyanide ports can behave differently between iOS builds. Always keep a
  recent backup and be ready to reboot after a panic.
- **Free Apple ID limits still apply** to sideloading: 10 App IDs per rolling 7 days, 3
  devices per 7 days, and 7-day provisioning profiles. The 3 App Bypass only removes the
  device-side simultaneous-app limit, not Apple's signing quotas.

---

## Disclaimer & authorized research

This is **AI-generated security research** for coordinated disclosure. It targets only the
project owner's devices and Apple's publicly shipped firmware. The code is a data-only kernel
read/write port; it does not implement read-only-zone writes, kernel code execution, or
persistence, and the guarded paths return errors or log only.

Do not run this on any device you do not own or lack explicit authorization to test. The
software is provided **as is**, without warranty of any kind; kernel R/W tooling can panic,
reboot, or corrupt a device. Re-verify every offset and profile against your own exact binary
before use — profiles are signed per `machine` + `build` and must never be assumed portable.

If you are an Apple security engineer or a researcher coordinating disclosure, the artifacts
in this repository (instruction offsets, model templates, and device receipts summarized in
the docs) are intended to make every claim checkable.

---

<div align="center">
  <sub>Better lara-f2 — maintained by <a href="https://github.com/Eld3rly">Eld3rly</a> · built on the shoulders of Ping-2o/lara-f2 and upstream lara.</sub>
</div>
