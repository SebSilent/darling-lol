# Vanguard on macOS — what we actually established

Investigation into the `UNSUPPORTED_THIRD_PARTY_TOOLS` warning received while
playing through Darling. Written down because the analysis previously existed
only in a chat transcript.

Everything below is either a measurement from this machine or a labelled
hypothesis. The false lead is recorded deliberately, so it is not re-chased.

---

## 1. What the binary is

`mvg.framework` ships **twice**, same size (39,053,216 bytes), **different md5**
— two builds:

- `LoL/LeagueClient.app/Contents/Frameworks/mvg.framework/mvg`
- `LoL/Game/LeagueofLegends.app/Contents/Frameworks/mvg.framework/mvg`

Each is universal (x86_64 19.7 MB + arm64 19.3 MB),
`CFBundleIdentifier=com.riotgames.mvg`, version `1.0 (1)`, signed
**`Developer ID Application: Riot Games (K832E2UXV7)`** — signature intact. We
never re-sign Riot's binaries, only Darling's own runtime.

**It is userspace. No kext, no `Riot Vanguard.app`, no daemon, no kernel
component anywhere in the prefix or the game bundle.** So the anti-cheat running
here is the same one a real Mac runs — there is nothing to "not be running".

## 2. Its API surface

11 exports: `MvgInit`, `MvgDC`, `MvgST`, `MvgRA`, `MvgRC`, `MvgRT`, `MvgGCK`,
`MvgGetMvgState`, `MvgIsConnected`, `MvgRegisterLogin`, `MvgRegisterLogout`,
plus `MvgRegisterAppEvent`.

Internal namespace: `Riot::Client::Vanguard::Api` with `VanguardSession`,
`VanguardMachineSpecs`, `VanguardSystemCheckTelemetryEvent`, `GameflowPhase`,
`LoginSessionState`.

Endpoints: `lol-vanguard`, `lol-vanguard.status`, `lol-vanguard.system-check`,
`/lol-gameflow/v1/game-exit-early-vanguard`,
`/lol-gameflow/v1/player-kicked-vanguard`,
`/lol-vanguard/v1/ack-notification/{mailId}`.
Config keys: `lol.client_settings.vanguard.{enabled,enabled_embedded,url,daysToReshowModal}`.

## 3. It ran during play, and succeeded

From `LoL/Logs/LeagueClient Logs/<session>_LeagueClient.log`:

```
000012.536  Initializing plugin rcp-be-lol-vanguard
000012.551  MvgInit returned 0
000012.557  BeginVanguardConnect init-status: in-progress ( Enabled VanguardUrl Puuid EnabledMac )
000012.632  MvgState: 7
000013.966  BeginVanguardConnect init-status: ready
000013.994  MvgRegisterLogin returned 0
000014.469  MvgState: 0
            MvgRA OK · MvgST OK x8 · Vanguard mailbox notification
000268.326  MvgDC on game termination · MvgRegisterLogout returned 0
```

**Every local call returns OK.** mvg is not locally flagging us.

## 4. The warning is a server-side verdict

Mail payload from `LeagueClient-tracing.json`:

```json
"penaltyNotificationDescriptionKey": "UNSUPPORTED_TOOLS_WARNING",
"transgressionCategory": "UNSUPPORTED_THIRD_PARTY_TOOLS",
"matchId": "", "penalties": [], "isUnread": true
```

Body: *"An automated service found that you used third-party tools to gain an
unfair advantage or manipulate game queue features..."*

Delivered via `gaps-mailbox` **at login** (t=12s), not mid-match. No timestamp,
no match association, no evidence field. So:

- the decision is made on Riot's backend from telemetry mvg uploads
- we **cannot** observe the trigger from the client side
- a warning seen at login may be **stale**, issued against an earlier session

## 5. What mvg can inspect (real imports, 743 total)

| Capability | Symbols |
|---|---|
| Code-signature validation | `SecStaticCodeCreateWithPath`, `SecStaticCodeCheckValidity`, `SecCodeCopySigningInformation`, `kSecCodeInfoCertificates`, `kSecCodeInfoEntitlementsDict`, `csops` |
| Loaded-image enumeration | `_dyld_image_count`, `_dyld_get_image_name`, `_dyld_get_image_header`, `_dyld_register_func_for_add_image` |
| Process inspection | `proc_listpids`, `proc_pidpath`, `proc_name`, `proc_pidinfo`, `proc_pidfdinfo`, `pid_for_task` |
| Memory | `mach_vm_read`, `mach_vm_read_overwrite`, `mach_vm_page_info`, `mach_vm_protect` |
| Window / screen | `CGWindowListCopyWindowInfo`, `kCGWindowOwnerPID`, `kCGWindowNumber`, `CGWindowListCreateImage` |
| Filesystem | `fts_open`, `fts_read`, `getfsstat`, `statfs`, `lstat`, `_fdopendir` |
| IOKit | `IOServiceMatching`, `IORegistryEntryCreateCFProperty`, `IORegistryEntryCreateIterator`, `IOCreatePlugInInterfaceForService` |
| Runtime linking | `dlopen`, `dlsym` |

**The shape is: enumerate windows → map to owner PIDs → inspect those processes
→ validate their signatures → walk the filesystem.** A "what else is running and
is any of it legitimately signed" scan.

### What it does NOT import

`CGEventTapCreate`, `CGEventPost`, `CGEventSourceCreate`,
`kCGEventSourceStateHIDSystemState`, `AXIsProcessTrusted`, `AXUIElement*`,
`IOHIDManagerCreate`, `IOHIDDeviceOpen` — **all zero**.

So mvg has **no local means to distinguish synthetic from physical input**. Input
provenance is not a demonstrated trigger. (Server-side input-pattern analysis
would need no local API, but we play with real hardware, so the timings are
genuine.)

### Sysctls it actually reads

`hw.physicalcpu_max`, `hw.logicalcpu_max`, `hw.packages`, `hw.cacheconfig`,
`net.hadess.PowerProfiles`. Plus from strings: `hw.machine`, `hw.cpufamily`,
`hw.optional.arm.*`.

## 6. The false lead — do not re-chase it

mvg contains the strings `/dev/hwrng`, `/dev/srandom`, `/dev/loop`, `/dev/cdrom`,
`/dev/floppy`, `/dev/acd`, `/dev/vn`, `/etc/machine-id`, `/etc/fstab`,
`/etc/timezone`, `/etc/xdg`, `/compat/linux/proc`, `/compat/linux/sys`,
`/dev/shm`, `/sys/`, `/proc/`.

**None of them is a detection probe.** They belong to statically-linked libraries:

| Strings | Owner | Neighbouring evidence |
|---|---|---|
| `/dev/hwrng`, `/dev/srandom` | **OpenSSL** | `crypto/rand/rand_lib.c`, `getentropy`, `unsupported drbg type` |
| `/etc/machine-id` | **GLib GDBus** | `gdbusprivate.c`, `Invalid machine ID in %s` |
| `/dev/shm` | **libffi** | `LIBFFI_TMPDIR`, `incompatible version` |
| `/compat/linux/*`, `/bin`, `/boot` | **GLib GIO** | `[gio] eject mount` |

A whole `/dev`-filtering design was built on this and was wrong. **mvg has no
evidence of a Linux-artifact probe.**

## 7. What is genuinely established about our environment

From the guest, verified:

- `/dev/hwrng`, `/dev/btrfs-control`, `/dev/gpiochip0`, `/dev/hidraw0`,
  `/dev/dri`, `/dev/shm`, `/proc` and `/etc/machine-id` are all **visible to
  guest processes**, because the guest's `/dev` is the host's and `/proc` is the
  host's. macOS has none of them.
- `net.hadess.PowerProfiles` correctly returns `unknown oid` — it is a
  **Linux-only** sysctl (power-profiles-daemon). A real Mac errors. Answering it
  would be a Linux tell.
- `/dev/shm` is used by **Darling's own code only** (10 references in
  `X11Window.m`, `CALayer.m`, `RemoteFrameSlot.m`, `WaylandWindow.m`,
  `darlingserver.cpp`). No guest application opens it, so it is relocatable if
  ever needed.

These are correctness gaps in the translation layer. They are **not** proven to
be what triggered the warning.

## 8. The documented causes are already fixed

Issue **#31** (open since 2026-10-17) is the canonical suspension report and lists
three concrete leaks. All three are closed in our current build, verified against
our own `r3dlog.txt`:

| Issue #31 reported | Our build now |
|---|---|
| `Metal Device GPU: Darling Indium Device` | `AMD Radeon Pro 5500M`, VRAM 4096mb |
| game engine read host `AMD Ryzen 5 5600X` while the client said `MacBookPro16,1` | `Intel(R) Core(TM) i7-9750H`, Family 0x06 Model 0x9e — consistent |
| `Unable to read system root certificates` / `Error -25263` | zero occurrences |

Related issues: **#330** (closed, new account banned 3 days), **#238** (open, EUNE
49-hour follow-up).

## 9. Open questions

1. **What actually triggers it.** Undetermined. The verdict is server-side and the
   mail carries no evidence, timestamp or match.
2. **Is our warning stale?** Plausible — delivered at login, `isUnread`, no date.
   The only clean test is to acknowledge it, play on the current build, and see
   whether a new one arrives.
3. **Does the `ats`/`gaps-mailbox` penalty correlate with any specific environment
   field?** Unknown.
4. **Would the process/signature chain flag Darling's self-signed dylibs?** mvg can
   see them, and they are not Apple-signed. Whether that is scored is unknown, and
   making it look signed would be forgery, not compatibility — out of scope.

## 10. Scope boundary

Recording environment facts and making Darling match macOS semantics is
compatibility work. Forging Apple signatures, hiding loaded modules from a scan,
or rotating machine identifiers to shed a penalty is not, and is out of scope for
this project and for upstream's `CONTRIBUTING.md`.
