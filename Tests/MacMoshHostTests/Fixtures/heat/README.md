# Stand-in text for the heat record (issue #91)

`HeatRecordTests.swift` serves these files through a stand-in `notifyutil`, so the script's `heat` record is checked
against what the tool prints. Every file here is built, not recorded: no thermal pressure level above 0 has been seen
on a Mac yet (#91), and the level read on a test Mac is not written into the repository.

| File | Built from |
|---|---|
| `notifyutil-g-level-0-built.txt` | The layout notifyutil(1) on macOS 27.3 gives for `-g`: the key, a space and the state value, as in its example "foo.bar 0". The key is `com.apple.system.thermalpressurelevel` and the level is 0, Nominal in the SDK header `libkern/OSThermalNotification.h`. |
| `notifyutil-g-level-2-built.txt` | The same layout with level 2, Heavy in that header for macOS. A made-up hot level. |
| `notifyutil-g-level-20-built.txt` | The same layout with 20, a value of the header's other numbering (0 to 50 in steps of 10). Which numbering a Mac publishes under this key is unverified; the script passes either through. |

When a reading is recorded on a Mac, its file goes beside these with its macOS version in the name.
