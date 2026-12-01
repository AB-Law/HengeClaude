# Foundry 0.4.0 (101.207)

**Foundry** is a workshop for building iPhone apps **on your iPhone**, with Claude Code
doing the work. You say what you want ("port this open-source game"), Claude writes the code,
builds it on the phone and fixes the errors. You get an unsigned IPA to sideload.

**New? Read [docs/GETTING-STARTED.md](docs/GETTING-STARTED.md) first.** It takes you from
install to your first IPA.

## What's new
- New name and icon: **Foundry**. Updating from an older build? Install over it; your files stay.
- **Claude tab** is the first tab: the Claude Code terminal (bring your own `claude` program).
- **Screenshots and files for Claude:** attach a screenshot or any file in the Claude tab so
  Claude can see what went wrong.
- **Dev mode** on by default: clang, Swift, Rust, cmake, meson, GNU make and Python run inside the app.
- Rust works: rustc no longer crashes the app when it exits.
- Helper scripts (shims) for things the phone cannot do on its own: Windows resources
  (`henge-windres.py`), `llvm-readobj` (`readobj_shim.py`), `.a` archives (`ws-pack.py`),
  app icons (`henge-appicon.py`). See `tools/foundry/`.
- Guides: [GETTING-STARTED](docs/GETTING-STARTED.md), [BUILD-YOUR-TOOLCHAIN](docs/BUILD-YOUR-TOOLCHAIN.md),
  [BUILD-NOTES](docs/BUILD-NOTES.md) (every phone workaround we found).

## What you need
- iPhone/iPad with A14 or M1 or newer, iOS 17+, a sideloader and JIT.
- Your own Toolchain folder (not included: it contains Apple's SDK). Make it once with a Mac:
  see BUILD-YOUR-TOOLCHAIN.

## Known issues
- A tool exits with **127**: the code area is full. Close and reopen Foundry. Normal on long builds.
- Keep Foundry **on screen** while building; iOS pauses or drops GPU work in the background.
- Games using MoltenVK may crash when started a second time in one session: reopen Foundry.
- `./configure` scripts that run test programs can crash the app. Claude uses the recipes in BUILD-NOTES instead.
- One build job at a time (`make -j1`).

Foundry is built on the engine by Leviidev. Thank you.

# Henge 0.3.0 (101.153)

## Since 101.150
- Holding to select in the terminal works again with the new scrolling: drag to extend it, and the Copy menu shows when you let go
- Claude Code finds git: every Henge tool (git, clang, python3, grep...) is visible in /henge/bin to programs that look before they start one
- Saving to GitHub twice within a minute works (Henge no longer reuses GitHub's old answer)
- Review fixes: a tool starting a copy of itself can't hang; the reserve follows the code area's size; #! script options (-e, -u, env -S) kept; ignored signals stay ignored; Henge's own commands come before Toolkit ones of the same name; selection picks the row under the finger

# Henge 0.3.0 (101.150)

Built and tested on an iPhone, in Henge itself.

## What's new

### Terminal
- History scrolls with iOS's own scrolling: it follows your finger, flicks glide, and it bounces at the top and bottom with the usual scroll bar
- pg↑ and pg↓ keys in the row above the keyboard
- Hardware keyboards: Page Up/Down, Shift+↑/↓ and Fn+↑/↓ scroll a screen at a time
- Full-screen programs still get Page Up/Down and scroll themselves

### Running programs and tools
- Tools such as clang and sh stay loaded and are reused, so long builds no longer use up the code area
- 512 MB of the code area is kept back so a build can still run after a big program
- Commands in Projects/Toolkit/bin work by name, and `#!` scripts run by name
- Each tool load is logged with its full path and how much of the code area is in use

### Crashes and diagnosis
- Crash logger: when a program crashes, Henge's log shows the signal, the thread and the call frames (image + offset), and then the program's own handler runs as before
- program_command and stop_program say when Henge went to the background during a run, since iOS can drop GPU work then

## Known issues
- The 1.5 GB code area is never given back while Henge is open (iOS won't make memory runnable again once it's been writable). After a long session, restart Henge.
- Starting a MoltenVK (Vulkan) program a second time in one launch can end the terminal. Programs that use Metal directly are not affected.
- Keep Henge on screen while a program draws with the GPU.

## Installation
Sideload Henge.ipa with SideStore or AltStore over your current Henge.
