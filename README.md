# Omarchy on a Samsung Galaxy Tab S3

An attempt to wipe a 2017 Android tablet, give it a current Linux kernel, and run
[Omarchy](https://omarchy.org) on it. This page is the journal: what was done, what happened and
what we learned, in order, mistakes included.

> **Status: in preparation.** Nothing has been installed on the tablet yet. Nobody should erase a
> tablet based on this page.

- **[guide.md](guide.md)**: the steps to follow. Each is marked as worked or only planned.
- **[scripts/](scripts)**: backup and restore for the SM-T825. Tested on a simulated tablet only.

**The tablet:** SM-T825 (LTE), codename `gts3llte`, 4 GB RAM, 32 GB storage, with a keyboard cover.

# Journal

## 2026-12-26: Can this work at all?

**Starting point.** A Samsung Galaxy Tab S3 with a custom OS whose name had been forgotten.
Goal: wipe it, give it a new kernel, run Omarchy.

**Identifying the tablet.** With USB debugging on, `adb` answered every question:

| | |
|---|---|
| Model | SM-T825 (LTE), codename `gts3llte`, board revision 5 |
| OS | LineageOS 21 (Android 14), unofficial build by Awesometic, March 2024 |
| Kernel | 3.18.140 |
| Memory / storage | 3.8 GB / 32 GB (about 28 GB usable for a new system) |

**What already exists**
- [wh1ter0z3/gts3lwifi-mainline](https://github.com/wh1ter0z3/gts3lwifi-mainline) runs Linux 7.3.1
  on this tablet, with its own ready-made system called Nura (postmarketOS with Plasma).
- Omarchy 4.6.3 has an ARM package repository.
- We found nobody who had combined the two on this tablet.

**Checked before touching anything**
- *Is the processor too old for Omarchy's ARM builds?* A scan of the program files suggested
  yes. That was a false alarm: Arch Linux ARM's builds, made for older processors, gave the
  same result. Running Omarchy's Hyprland and Quickshell under an emulated older CPU worked.
  **Lesson:** test the known-good version the same way before believing a bad result.
- *Is the graphics chip good enough?* It offers OpenGL ES 3.1. Hyprland asks for 3.2 and falls
  back to 3.0. Whether it draws properly is still unknown.

**What didn't work**
- Debugging over Wi-Fi. The phone hotspot kept the tablet and laptop from seeing each other,
  even on the same network. **Lesson:** use the USB cable. The install needs it anyway.
- The battery was at 5%, so nothing could start that day until it had charged.

**Decisions**
- Install Nura first, test Hyprland on it, then replace it with Omarchy.
- Keyboard cover first, touch second. The S Pen may be lost.
- No disk encryption and no lock screen for now. A lock screen with its own on-screen keyboard
  is a later project.
- Back up every partition except user storage, and prove the way back, before erasing anything.

**A design review caught**
- An ordinary Omarchy update could have left the tablet unable to start.
- One of the port's startup services could write to the partition that holds the IMEI.

**State at the end of this entry:** nothing on the tablet had been changed.

**Owner's impressions:** _to fill in: why this tablet, why Omarchy, what you expect to go wrong_

## 2026-12-26: Backup and restore scripts

**Did.** Wrote [backup.sh](scripts/backup.sh) and [restore.sh](scripts/restore.sh), with 20 tests that run against a
fake tablet. Neither has run on the real one yet.
- Backup keeps an image only if the tablet's checksum before, the file's, and the tablet's after
  all agree.
- Restore can write only `boot`, `recovery`, `system`, `cache` and `hidden`. It refuses everything
  else, including the partition with the IMEI.

**Happened.** The first version passed its tests but had a serious flaw: running it a second time,
after the install, would have replaced the only good copies of the IMEI and boot partitions.

**Learned.** For a backup script, "what if I run it twice?" matters as much as "does it copy?"

## 2026-12-26: Getting the installer ready without a microSD card

**Did.** Downloaded Nura (test5.3, about 1.5 GB) and the SM-T825 recovery image, and checked both
against the published checksums. Read the installer to see which parts of the tablet it writes.

**Happened.** The newest Nura is documented as a microSD install, but its zip also contains the
port's USB setup script. We prepared the files for that route: Nura's big image separate, and a
92 MB copy of the zip without it, so it fits in the tablet's memory during the install.

**Learned.** For a Nura-only install, the installer writes only the boot partition and the storage
from `system` to the end. It leaves the IMEI partition alone. Not tried on the tablet yet.
