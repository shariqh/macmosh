# Stand-in text for the glance record (issue #135)

`GlanceRecordTests.swift` serves these files through stand-in tools, so the script's `glance` record is checked against
what the tools print. Each file is either recorded or built.

Recorded on 15 December 2026 on macOS 27.3, as a normal user, with exactly these commands. The layout of each file
is as recorded. Every number in it was then replaced by a made-up one of the same length, except the page size and
the block size, and the two `sysctl` values are made up outright:

| File | Command |
|---|---|
| `uptime-macos-27.3.txt` | `uptime` |
| `sysctl-hw.logicalcpu-macos-27.3.txt` | `sysctl -n hw.logicalcpu` |
| `sysctl-hw.memsize-macos-27.3.txt` | `sysctl -n hw.memsize` |
| `vm_stat-macos-27.3.txt` | `vm_stat` |
| `df-k-I-macos-27.3.txt` | `df -k -I ~` |

Nothing in them names a person or a machine. The recorded `uptime` prints its load averages with no commas, unlike
the example in uptime(1).

Built, not recorded:

| File | Built from |
|---|---|
| `uptime-manual-page.txt` | The example under EXAMPLES in uptime(1) on macOS 27.3: "11:23AM up 3:01, 8 users, load averages: 21.09, 15.43, 12.79", with commas. |
| `uptime-load-average-built.txt` | The shape of the recorded file, with "load average:" (one word "average") and no commas. Whether any macOS prints it: unverified. The script takes it so that the load is not lost if one does. |

When macOS 15 or 26 is recorded, add its files beside these with its version in the name.
