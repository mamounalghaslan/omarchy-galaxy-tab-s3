# Hyprland test: GO

Omarchy 4.6.3 with Hyprland 0.57.2, started from a folder with [gate.sh](../../scripts/gate.sh) on Nura's
kernel (7.3.1), on the tablet's own screen. SM-T825, 2026-12-28. Nothing was installed or erased.

| Check | Result |
|---|---|
| Graphics | Drawn by the tablet's graphics chip (FD530, OpenGL ES 3.1, Mesa 26.3.1), full effects |
| Screen | 2048x1536 at 60 Hz, scale 2 |
| Run | 13.8 minutes, no crash, 0 graphics errors in the kernel log. Planned: 15; stopped early |
| Touch | Lands correctly in all four corners |
| On-screen keyboard | squeekboard: opens for text fields, windows make room, extra keys in the terminal |
| Omarchy menu, desktop switching | Work by touch, smooth |
| Browser and video | Work, video smooth. Processor load suggests it isn't using the video hardware |
| Heat, memory | Up to 82 C during video and steady; about 1.5 GB of 3.5 GB free |
| **Closing windows by touch** | **Not possible.** Omarchy expects a keyboard shortcut |
| Sound | Not tested: the test system had no access to the sound card |

"Smooth" is the owner's judgement, not a measurement.

## Needed for the real install

- A close button that works by touch
- Start `squeekboard` with the desktop, and install `libbsd` with it (its package doesn't ask for it)
- `DisableSandbox` in `pacman.conf`: this kernel has no Landlock, and `pacman` stops without it
- `pacman-key --init` and `--populate`
- No idle lock, and no password prompt from Chromium's key storage: both need typing at a bad moment
