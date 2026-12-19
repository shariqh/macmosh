# The Ubuntu sitting: results

On 2026-12-15 the remote Mac's script ran by hand on one Ubuntu server, desk commands only. This is task 0 of
the design for Ubuntu servers (issue #225). It ran twice: once with the script as released (0.15.0), and once
with the draft Linux branch of PR #409 (0.14.5 on that branch).

Every user name, host name and folder in this file is a placeholder: `alex`, `Den`, `Loft`, `Shed`, `Attic`,
`Spare` and `~/macmosh-sitting`. Times are Pacific Time.

## The server

Ubuntu 24.04.4 LTS on x86_64, with bash 5.2.21, tmux 3.4 from apt, mosh 1.4.0 and lingering turned on
(`loginctl show-user` printed `Linger=yes`). `uname -s` printed `Linux` and `id -un` printed the user name,
as the design assumed.

## How it ran

The agent copied the script over ssh into `~/macmosh-sitting` and ran it as `alex`, with
`MACMOSH_HOME=~/macmosh-sitting/home` and `MACMOSH_SOCKET=macmosh-sitting`. Those are a folder and a desk
server socket of its own, so the person's own tmux and any later real install were never touched. The
commands, in order:

1. `version`, `start`, `status`
2. `desk-new Den <folder>`, `desk-new Loft <folder> --no-reopen`, `desk-new Shed <folder> --command '…'`
3. `status`
4. `desk-rename Den Attic`, `window-new Attic`, `window-name Attic <window> Spare`, `keep Attic`
5. `folders <folder>`, `attach --dry-run Attic`, `attach --cc --dry-run Loft`
6. `desk-remove Shed --kill`, `status`

The clean-up after each run stopped the tmux server on that socket by name and moved the folder and the
socket file to the server's Trash.

## Results with the released script (0.15.0)

Every desk command worked: `start`, `version`, `folders`, `desk-new` in all three forms, `desk-rename`,
`desk-remove --kill`, `window-new`, `window-name`, `keep`, both `attach --dry-run` forms, and the `desk`,
`window`, `windowinfo` and `def` lines of `status`.

What broke, all of it in calls written for macOS:

1. **The `console` line.** `mm_console_user` runs `stat -f %Su /dev/console`. GNU `stat` reads `-f` as "file
   system status", so the line held file-system fields instead of a user name. `desk-closed` and
   `restart-server` ask the same helper whether anyone is at the screen.
2. **The lock's age check.** `mm_lock` reads the lock's age with `/usr/bin/stat -f %m`. On GNU `stat` that is
   not a modification time, so the value is thrown away. A lock left behind by a killed command would never be
   cleared. This was read from the code; no stale lock was made in the sitting.
3. **`os` had no version**, because `sw_vers` is missing.
4. **`home` was empty**: the address, mask and local name come from `route`, `ipconfig`, `ifconfig` and
   `scutil`.
5. **Lines for macOS settings** (`signins`, `filevault`, `authrestart`, `firewall`, `screensharing`, `power`,
   `battery`, `agent`) read `unknown`, `-` or `missing`. No command failed on them.

`desk-new` refused a folder that did not exist yet, as it does on a Mac.

One thing is not explained: two windows were named `[tmux]` instead of `bash` in `status`. One was `Shed`'s,
just after it was made with `--command`, and the other was `Loft`'s, after `attach --cc --dry-run` on it. Each
was seen once.

## Results with the Linux branch (PR #409)

Every command above exited 0. The status report read `os 24.04 x86_64`, `system linux ubuntu`, the user on
the `console` line and `linger yes`, with no lines for macOS settings. Every window was named `bash` or
the name given to it; `[tmux]` did not appear. The lock's age check (`stat -c %Y` on Linux) was not exercised, because no lock
was left behind.
