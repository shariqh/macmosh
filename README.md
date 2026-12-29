<img src="App/AppIcon.iconset/icon_128x128@2x.png" width="96" height="96" alt="The MacMosh icon: a white letter M made of squares on a violet tile">

# MacMosh

MacMosh turns a spare Mac into a remote machine that stays on, stays reachable, and runs long jobs. You drive it from your daily Mac using a menu-bar icon instead of memorised commands.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/images/window-light.png">
  <img alt="The MacMosh window. The sidebar lists sample Macs in different states, among them Ready, Locked after a restart, Can't reach it and Checking…. The one called Workhorse is Ready and lists six desks, each with an Open button." src="docs/images/window-light.png">
</picture>

The pictures show made-up sample data. The menu under the M in the menu bar shows the same states and desks.

## Words used here

- **The remote Mac** is the spare Mac that stays on and runs your work.
- **The daily Mac** is the Mac you sit at. MacMosh runs here.
- **A desk** is one named terminal session on the remote Mac that keeps running when you disconnect. Each desk opens in a terminal tab (in Apple's Terminal, a window).

## What it does

- **Desks that keep running.** [mosh](https://mosh.org) (a replacement for ssh, the usual way to type commands on another Mac, that survives Wi-Fi drops and a closed lid) carries the connection. [tmux](https://github.com/tmux/tmux/wiki) (a program on the remote Mac that keeps each desk alive while nobody is connected) keeps the work going. A desk can come back by itself after the remote Mac restarts and someone logs in.
- **A desk from a repository.** `Clone Repository…` on a remote Mac's page takes a repository's address, the remote Mac and the folder, and makes a desk whose first window clones it there. The remote Mac signs in to the repository with its own saved sign-in; MacMosh never keeps a password, a token or the address.
- **The remote Mac's state in plain words**, in the menu and the window: `Ready`, `Ready, sign-ins off`, `Waiting for login`, `Locked after a restart`, `Can't verify it` or `Can't reach it`, and, while a Mac is being set up, states such as `Not paired` and `Needs setting up`.
- **Getting back in after a restart, on your home network.** With FileVault (macOS disk encryption) on, a restarted Mac waits at a locked disk. The `Unlock disk…` button opens a terminal tab where you type the Mac's password into ssh; MacMosh never sees it. Then `Log in…` opens Screen Sharing at the login window. Away from home, a restarted remote Mac is out of reach until someone logs in at it. A guide for unlocking it from anywhere is planned.
- **Lid-closed mode** for a remote Mac that is a laptop. It changes a power setting Apple doesn't document. The setting was tested by hand on one MacBook Pro: with the lid closed, on power and with no display, it stayed awake and reachable for 43 minutes. The menu button itself was not part of that test. Read [docs/lid-closed.md](docs/lid-closed.md) before you depend on it.
- **Adding a Mac, and a checklist that sets it up.** `Add a Mac…` pairs the daily Mac with the remote Mac. `Finish setting up…` installs what the remote Mac needs, and `Run the checklist…` checks both Macs again at any time. The steps are under [First use](#first-use).
- **Three ways to connect**, chosen per remote Mac in Settings under Connection.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/images/settings-light.png">
  <img alt="MacMosh's Settings page. The sample Mac called Attic has Connection set to Mosh, with the app's line about it underneath." src="docs/images/settings-light.png">
</picture>

### Which connection do I use?

The lines are shortened from the ones the app shows under Connection.

| Connection | What you get, and what happens when the Wi-Fi drops or the lid closes | Needs |
|---|---|---|
| **Mosh** (the default) | One terminal tab per desk. The tab picks up by itself when the network returns. | mosh on both Macs |
| **Tabs** | Every window of a desk as a real tab in iTerm2 (an optional terminal app). The tabs close; your work keeps running, and reconnecting brings the tabs back. | iTerm2. In Terminal, Mosh is used instead. |
| **Plain ssh** | One terminal tab per desk. The tab ends; your work keeps running. | Nothing extra |

In Apple's Terminal, each tab opens as a window. Use Mosh unless you have a reason not to. Use Plain ssh if mosh is blocked, for example by the remote Mac's firewall.

## What you need

- **Two Macs**: the daily Mac and the remote Mac.
- **The daily Mac**: macOS 15 or later on Apple silicon.
- **The remote Mac**: macOS 15 or later on Apple silicon. Unlocking its disk over ssh after a restart also needs macOS 26 or later; on an older macOS, MacMosh says so and you unlock it at the Mac.
- **[Homebrew](https://brew.sh)**, the package manager mosh and tmux come from. MacMosh uses it to install mosh on both Macs and tmux on the remote Mac. On the daily Mac you install Homebrew yourself; for the remote Mac, the checklist names a command that runs Homebrew's installer.
- **A terminal**: [iTerm2](https://iterm2.com) is optional; Apple's Terminal works.
- **[Tailscale](https://tailscale.com)** (a private network between your own devices) is optional: it lets you reach the remote Mac away from home. At home, MacMosh uses the home network.

## Install

MacMosh needs a Mac with Apple silicon and macOS 15 or later.

Download the disk image from the [latest release](https://github.com/shariqh/macmosh/releases/latest), open it and drag MacMosh to Applications. The app is signed and notarized.

Or install with Homebrew: `brew install --cask bundlellc/tap/macmosh`

To check a download first, put the release's `.sha256` file beside it and run `shasum -a 256 -c` on that file.

MacMosh checks GitHub once a day for a newer release; you can switch that off in Settings.

You can also build it from source.

## Build it from source

You need a Mac with Xcode and [Homebrew](https://brew.sh). The package asks for Swift 6 or later; CI builds it on macOS 15 and macOS 26.

1. **Install the two tools the checks use.** Run `brew install tmux shellcheck`. tmux runs in the tests; shellcheck checks the shell scripts.
2. **Clone the repository.** Run `git clone https://github.com/shariqh/macmosh.git`. Git makes a folder called `macmosh`.
3. **Go into it.** Run `cd macmosh`.
4. **Run the checks.** Run `scripts/check.sh`. It builds, runs the tests and checks the scripts, and stops at the first failure. It takes a while. The last line is `check.sh: all checks passed`.
5. **Build the app.** Run `scripts/build-app.sh --adhoc`. It signs the app ad hoc (with no developer certificate). The last line is `build-app.sh: built dist/MacMosh.app (ad hoc)`.
6. **Move it and open it.** Move `dist/MacMosh.app` to your Applications folder, so the command inside it is `/Applications/MacMosh.app/Contents/Helpers/macmosh`, as [docs/lid-closed.md](docs/lid-closed.md) expects. Open it. The MacMosh window opens, and the M appears in the menu bar. Its menu says `No remote Macs yet` and offers `Add a Mac…`. `Open MacMosh` opens the window.

## First use

MacMosh has two parts: the app on this Mac and a small script on the remote Mac. The app keeps the script up to date.

1. **At the remote Mac**, open System Settings > General > Sharing and turn on Remote Login and Screen Sharing.
2. **On the daily Mac**, choose `Add a Mac…` in the menu. A terminal tab opens.
3. **In the tab**, type the remote Mac's address and its user name. Compare the key fingerprint with the one at the remote Mac, type `yes`, then type the remote Mac's password into ssh. The tab says `Paired.`
4. **Choose `Finish setting up…`** while the remote Mac shows `Needs setting up`. Its tab installs mosh and tmux with Homebrew and puts MacMosh's small script and its login agent on the remote Mac.
5. **Run any `Fix: run macmosh …` line** the tab prints, using the full path `/Applications/MacMosh.app/Contents/Helpers/macmosh`. These fixes need a password, such as keeping the remote Mac awake on power: the command shows what it runs, and you type the password into ssh.
6. **When the remote Mac shows `Ready`**, `New desk…` makes your first desk. Or use `Clone Repository…` to clone a repository into a new desk.

macOS asks once per terminal app, the first time MacMosh opens a tab there, and once the first time MacMosh reaches the remote Mac on your home network. Choose Allow.

### Desks on this Mac

You can also keep desks on the Mac you sit at. Tick `Desks on this Mac` in Settings; it is off by default. This Mac then appears last in the window with its desks, like a remote Mac, and last in the menu unless it needs you. It needs tmux on this Mac. Without tmux it shows `Needs tmux`.

Unticking the box hides This Mac. Its desks keep running. On the command line, `connect`, `desk`, `desks`, `folders` and `status` with the name `This Mac` work whether the box is ticked or not. `status` and `list` with no name include This Mac only while the box is ticked.

### If something's off

- **`check.sh` stops at a `shellcheck` line**: shellcheck isn't installed. Run `brew install shellcheck`.
- **macOS asks for the permissions again**: `build-app.sh` warns that this happens after every rebuild. Choose Allow again.
- **A desk won't open with mosh** and the checklist says the firewall is on: switch that Mac to Plain ssh in Settings, or allow mosh-server in the firewall's options at the remote Mac.
- **Selecting text in a desk doesn't copy it**: in iTerm2, turn on "Applications in terminal may access clipboard" under Settings > General > Selection.
- **A tab stops answering after Ctrl-b then Ctrl-z**: those keys suspend tmux in the tab. Close the tab. The desk and its programs keep running, and the menu opens it again in a new tab.

## Let an AI agent manage your desks

An AI agent on the daily Mac can list your remote Macs and their desks. It can also make, rename and remove a desk and add a window to one. To connect Claude Code, run this once in Terminal:

```
claude mcp add --transport stdio --scope user macmosh -- /Applications/MacMosh.app/Contents/Helpers/macmosh mcp
```

This adds MacMosh to Claude Code for every project, not only the one you are in. It works only with an agent on the daily Mac. An agent running inside a desk on the remote Mac can't use it. Another agent app starts the same command: the path above followed by `mcp`.

In this section `macmosh` means `/Applications/MacMosh.app/Contents/Helpers/macmosh`. If you installed MacMosh with Homebrew, plain `macmosh` works.

Run by hand in Terminal, `macmosh mcp` prints the line above with its own path. If you installed MacMosh with Homebrew or keep the app somewhere else, run the line it prints instead. After you move the app, run `claude mcp remove macmosh --scope user`. Then run `macmosh mcp` by its new path and the line it prints.

A new desk goes in a folder that already exists on the remote Mac. `macmosh folders <mac> --json` lists the folders in the remote Mac's projects folder.

Claude Code asks you every time before `remove_desk`. Other agent apps may remove a desk without asking. Removing a desk closes its windows and stops whatever runs in them. The MacMosh window may then list the desk under Ended.

After MacMosh updates, restart Claude Code or whichever agent app you use.

### On the command line

`macmosh desk new`, `desk rename`, `desk remove` and `desk window` take `--json`. With it, the command asks nothing, prints one line of JSON and exits with a code that says what happened:

```
$ macmosh desk new Attic Loft --folder '~/code/Loft' --json
{"desk":"Loft","mac":"attic","message":"Created the desk Loft on Attic.","ok":true}
```

The quotes keep `~` for the remote Mac, where it means your home folder there. `desk remove` leaves what is running in the desk running unless you add `--kill`; `remove_desk` always closes its windows.

Success exits 0. A failure has `"ok":false`, a `cause` and a `message`. The `not-ready` cause also includes the remote Mac's `state` and `reason`. A mistake in the command itself, such as an unknown flag, prints its usage and exits 64 with no JSON. The causes and exit codes below keep their meaning in later releases.

| Cause | Exit |
|---|---|
| `failed` | 1 |
| `nobody-logged-in` | 3 |
| `another-account-at-screen` | 3 |
| `no-such-desk` | 4 |
| `server-did-not-start` | 5 |
| `bad-input` | 6 |
| `already-exists` | 7 |
| `not-ready` | 10 |
| `no-answer` | 11 |
| `unknown-mac` | 12 |
| `bad-name` | 13 |
| `ambiguous-mac` | 14 |
| `settings-unreadable` | 15 |
| `needs-newer-script` | 16 |

## Remove MacMosh

Remove it from each remote Mac first, while the app and its key are still on the daily Mac. Then remove it from the daily Mac.

Nobody has followed these steps from start to end yet.

### From a remote Mac

Before you start, remove the desks you no longer need with `Remove…` in each desk's details in the window. Once MacMosh is off the remote Mac, it can't list or close them.

1. **On the daily Mac**, choose `Open MacMosh` in the menu, then `Settings` in the sidebar.
2. **In the remote Mac's panel**, click `Remove MacMosh from this remote Mac…`. A terminal tab opens and lists what goes:
   - the MacMosh script, `~/.macmosh/macmosh-host`
   - its tmux settings, `~/.macmosh/tmux.conf`
   - your desk definitions, `~/.macmosh/desks.tsv`
   - its log, `~/.macmosh/host.log`
   - the login agent that starts the desk server, `~/Library/LaunchAgents/io.github.shariqh.macmosh.host.plist`
   - the one line in `~/.ssh/authorized_keys` that holds the daily Mac's MacMosh key. The rest of that file stays as it is.

   If you named your own key under `Advanced` > `ssh key file` in this panel, the line removed is the one for your key, so your key no longer signs you in to that remote Mac.
3. **Type `remove`** and press Return. The tab says MacMosh is off the remote Mac, and the remote Mac leaves your list.

What stays on the remote Mac: desks that are open keep running until you close them. mosh, tmux and Homebrew stay installed, and Remote Login and Screen Sharing stay on. Power settings changed through MacMosh stay as they are; the tab lists the commands MacMosh ran, in case you want to put them back.

### From the daily Mac

Removing the app leaves two things behind, whether you installed it from the disk image or with Homebrew: the folder `~/Library/Application Support/MacMosh`, which holds your list of remote Macs, their host keys and the app's settings, and MacMosh's ssh key, the two files `~/.ssh/macmosh_ed25519` and `~/.ssh/macmosh_ed25519.pub`.

If you kept desks on the daily Mac, untick `Desks on this Mac` in Settings, then click `Remove MacMosh from this Mac…` below it. Desks that are open keep running until you close them. If another Mac uses the daily Mac as its remote Mac, that Mac's MacMosh then shows the daily Mac as `Needs setting up`.

1. **Quit MacMosh.** Choose `Quit MacMosh` in the menu. The M leaves the menu bar.
2. **Remove the app.** If you installed it from the disk image, drag MacMosh from Applications to the Trash. If you installed it with Homebrew, run `brew uninstall --cask macmosh` in Terminal instead. Either way, MacMosh is no longer in your Applications folder.
3. **Remove its folder.** In Terminal, run `open -R ~/Library/Application\ Support/MacMosh`. Finder opens with the MacMosh folder selected. Drag it to the Trash.
4. **Remove its key.** Run `open -R ~/.ssh/macmosh_ed25519`. Finder opens with the key selected. Drag it and `macmosh_ed25519.pub` beside it to the Trash, and leave the other files in that folder alone. Then empty the Trash: until you do, the key is still on the Mac.

What stays on the daily Mac: mosh and Homebrew. If you installed MacMosh with Homebrew, `brew uninstall` may remove mosh too, when nothing else needs it.

### If something's off

- **The tab says MacMosh can't reach the remote Mac**: nothing was removed, and the remote Mac stays in your list. Try again when it shows `Ready`. If it stays out of reach, take it off your list alone:
  1. Note the id in the command the tab names, `macmosh remove <id> --forget-only`.
  2. In Terminal, run `/Applications/MacMosh.app/Contents/Helpers/macmosh remove <id> --forget-only`, with that id in place of `<id>`. It asks you to type `remove`.
  3. Type `remove` and press Return. Terminal says the remote Mac is no longer in your list.

  MacMosh's files stay on that remote Mac, and so does the line for your key in its `~/.ssh/authorized_keys`.
- **You named your own key under `ssh key file`**: MacMosh may never have made its own key, and then step 4 of From the daily Mac has nothing to remove. Leave your own key where it is.

## Security and privacy

- **MacMosh's own key.** MacMosh signs in to the remote Mac with an ssh key it makes when you pair, `~/.ssh/macmosh_ed25519`, unless you named your own key under `Advanced` > `ssh key file` in Settings. MacMosh's own ssh key has no passphrase, so anyone who can use your account on the daily Mac can open a shell on the remote Mac. Keep the daily Mac locked when you are away.
- **Passwords.** MacMosh keeps no passwords. Where macOS asks for one, you type it into ssh, `sudo` or Screen Sharing, and MacMosh can't see it.
- **The remote Mac's identity.** When you pair, MacMosh saves the remote Mac's host key, which ssh uses to tell that it is talking to the right Mac. Every ssh and mosh connection checks that key, and ssh refuses to connect if it has changed.
- **No root.** MacMosh itself never runs as root on either Mac. The few commands that need an administrator, such as power settings, a restart of the remote Mac and Homebrew's installer, run with `sudo` in a terminal tab, and you type the password into ssh.
- **What it keeps on the daily Mac.** The list of remote Macs (names, addresses, user names, host keys and settings), the app's settings and update downloads, all in `~/Library/Application Support/MacMosh`, and its key in `~/.ssh`.
- **What it keeps on the remote Mac.** The files listed under [Remove MacMosh](#remove-macmosh), all in your home folder. The script is plain shell, so you can read what it does: [host/macmosh-host](host/macmosh-host).
- **What it writes to the system log.** What the menu, the window and updates did, in short lines, under `io.github.shariqh.macmosh`. No names, addresses or user names of your Macs.
- **What it connects to.** Your remote Macs, with ssh and mosh, and Screen Sharing when you log in after a restart. GitHub, for the daily release check described under [Install](#install) and for an update you choose to download. To see whether a remote Mac is online, it also asks the `tailscale` command on the daily Mac. When you let the checklist install mosh, tmux or Homebrew, Homebrew downloads them from the internet, and Homebrew's installer comes from GitHub. `Clone Repository…` has the remote Mac clone from the repository's address.

## How it is built

MacMosh is built in the open: every change is a pull request, and most have their own GitHub issue. An AI coding agent does the building under the author's direction. [docs/build-log.md](docs/build-log.md) is the author's build diary. The design is [docs/superpowers/specs/2026-11-18-macmosh-v1-design.md](docs/superpowers/specs/2026-11-18-macmosh-v1-design.md). The landing page is [marketing/index.html](marketing/index.html); section 10 of [docs/releasing.md](docs/releasing.md) says how each release keeps it in step and how to preview it.

## Licence

MIT. See [LICENSE](LICENSE).

Mac and macOS are trademarks of Apple Inc., registered in the U.S. and other countries and regions.

MacMosh is an independent project, not affiliated with Apple or with the mosh project.
