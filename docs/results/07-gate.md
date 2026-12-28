# Hyprland test: GO

Omarchy 4.6.3 with Hyprland 0.57.2, started from a folder with [gate.sh](../../scripts/gate.sh) on Nura's
kernel (7.3.1), on the tablet's own screen. SM-T825, 2026-12-28. Nothing was installed or erased.

| Check | Result |
|---|---|
| Graphics | Drawn by the tablet's graphics chip (FD530, OpenGL ES 3.1, Mesa 26.3.1), full effects |
| Screen | 2048x1536 at 60 Hz, scale 2 |
| Run | 13.8 minutes, no crash, no GPU faults or hangs. Planned: 15; stopped early |
| Kernel warnings | 1,069, all the same one (below) |
| Touch | Lands correctly in all four corners |
| On-screen keyboard | squeekboard: opens for text fields, windows make room, extra keys in the terminal |
| Omarchy menu, desktop switching | Work by touch, smooth |
| Browser and video | Work, video smooth. Processor load suggests it isn't using the video hardware |
| Heat, memory | Up to 82 C during video and steady; about 1.5 GB of 3.5 GB free |
| **Closing windows by touch** | **Not possible.** Omarchy expects a keyboard shortcut |
| Sound | Not tested: the test system had no access to the sound card |

"Smooth" is the owner's judgement, not a measurement.

## The kernel warnings

All came from `mdp5_crtc.c:789` in the display driver, about six a second for a little over three minutes. That line
warns when the mouse pointer isn't the topmost layer on the screen. The picture was fine, and the warnings stopped
once the tablet was used by touch, which hides the pointer. They do fill the log, so the plan is to let Hyprland
draw the pointer itself (`cursor.no_hardware_cursors`). Not tried yet.

We first published "0 graphics errors": our check only looked for GPU faults and hangs. It now counts
kernel warnings too.

## Needed for the real install

- A close button that works by touch
- Start `squeekboard` with the desktop, and install `libbsd` with it (its package doesn't ask for it)
- `DisableSandbox` in `pacman.conf`: this kernel has no Landlock, and `pacman` stops without it
- `pacman-key --init` and `--populate`
- No idle lock, and no password prompt from Chromium's key storage: both need typing at a bad moment
