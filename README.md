# Omarchy on a Samsung Galaxy Tab S3

The experiment is finished. It was an attempt to wipe a 2017 Android tablet, give it a current Linux kernel, and run
[Omarchy](https://omarchy.org) on it. This page is the journal: what was done, what happened and
what we learned, in order, mistakes included.

> **Status: Omarchy is installed and works by touch, but the tablet hangs when it works hard for a few minutes.** It is
> a problem in the kernel or the hardware, not in Omarchy, and it isn't solved. Don't erase a tablet you depend on.

- **[guide.md](guide.md)**: the steps we took, each marked as worked or not tried.
- **[Hyprland test results](docs/results/07-gate.md)**: what worked and what the real install still needs.
- **[First real start](docs/results/08-trial.md)**: the complete system, checked on the tablet.
- **[scripts/](scripts)**: backup, restore, build and install for the SM-T825. All but the restore have run on a real one; that has only run in tests.

**The tablet:** SM-T825 (LTE), codename `gts3llte`, 4 GB RAM, 32 GB storage, with a plain magnetic cover
(no keyboard).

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
- Keyboard cover first, touch second. The S Pen may be lost. _(Wrong: there is no keyboard cover. See
  "A keyboard that wasn't there".)_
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

## 2026-12-26: Backing up the real tablet

**Did.** Restarted into the recovery already on the tablet (TWRP 3.7.0, with root access) and copied
36 of its 46 non-user partitions to the laptop: the IMEI, modem calibration, boot, recovery and
firmware. Every copy was checked against the tablet. Then checked that `heimdall` can talk to the
tablet in Samsung's Download mode. All of this only read from the tablet.

**Happened**
- The real tablet exposed two bugs that 20 passing tests had missed. Its shell calculates in 32
  bits, so the 4 GB system partition came out with a negative size. And Android lists mounted
  partitions by name, so the "is this partition in use?" check found nothing. Both are fixed and
  tested.
- We stopped before the largest partition. The owner didn't need a copy of the old system, only
  the parts that can't be replaced.

**Learned**
- A simulated device only proves what you thought to simulate.
- Decide what the backup is for. The IMEI and calibration partitions are unique to one tablet.
  The old system can be downloaded again.
- Save `bdwlan30.bin` from the old system first: Wi-Fi needs it, and the install erases it.

## 2026-12-26: LineageOS out, Linux 7.3.1 in

**Did.** Flashed the lk2nd boot menu with `heimdall`, then installed Nura (postmarketOS with Plasma)
over USB with the port's setup script. This erased the tablet.

**Happened**
- Flashing failed at first. An earlier read-only check had left Samsung's Download mode in a state
  where it no longer answered. Restarting the tablet into Download mode fixed it.
- The picture was visibly broken in OrangeFox, the temporary recovery that does the install. The
  install carried on regardless.
- We changed Nura before its first start so that it can never write to the partition holding the
  IMEI. The first version of that change would have broken the graphics: the option we added isn't
  accepted by the FAT partitions that hold the graphics firmware. Testing it first caught this.
- First start: Linux 7.3.1, no failed services. Wi-Fi connected by itself. Touch, pen digitizer,
  sound, sensors, Bluetooth and battery were all detected. Whether they work well is the next test.

**Learned**
- After a `heimdall ... --no-reboot` check, restart into Download mode before flashing.
- Answer **no** when the installer offers to restart, if you want to change anything first.

| Before: LineageOS 21, kernel 3.18 | After: Nura (Plasma), kernel 7.3.1 |
|---|---|
| ![LineageOS home screen](photos/01-before-lineageos-21.png) | ![Plasma desktop on the tablet](photos/02-after-nura-linux-7.3.1.png) |

The login screen and desktop look right: the broken picture was only in the installer's recovery.

## 2026-12-26: Preparing the Hyprland test

**Did.** Built an Omarchy 4.6.3 system for ARM on the laptop ([build-rootfs.sh](scripts/build-rootfs.sh)) and
copied it into a folder on the tablet. [gate.sh](scripts/gate.sh) will run it on the tablet's own screen, on top of
Nura's kernel, and bring Plasma back afterwards. Nothing gets erased for this test.

**Happened**
- The partition with the IMEI is still identical to how it was before the install.
- Touch, the on-screen keyboard and YouTube work in Plasma.
- The build works without root on the laptop. An early version tried to change the ownership of
  the laptop's own device files. It was refused, and the build now gets a private `/dev`.
- Copying failed once: Nura's `tar` is the small BusyBox one and doesn't know `--xattrs`.
- In a rehearsal without a desktop, the Omarchy system started in 3.6 seconds and shut down cleanly.
- One Omarchy package reported an error in its install step, about passwordless `sudo`. Still to
  be understood before the real install.

**Not tested yet:** whether Hyprland draws properly on this graphics chip.

## 2026-12-26: A keyboard that wasn't there

**Happened.** We had planned around a keyboard cover, with touch as an extra. "The keyboard works" turned
out to mean the one on the screen: the tablet's sensor saw no cover keyboard, and the owner confirmed
that the cover is a plain magnetic one.

**Changed**
- Omarchy is built around keyboard shortcuts, so this is now a harder project. Everything needed
  daily has to be reachable by touch.
- The on-screen keyboard is now part of the Hyprland test. If it doesn't work, neither does the plan.
- Closing the cover does nothing yet. The port lists that sensor as not supported.

**Learned.** Look at the actual accessory before designing around it.

## 2026-12-28: Omarchy on the tablet's screen

**Did.** Closed Plasma and started Omarchy's real desktop from its folder, for 14 minutes. Nothing was erased.
[Full results](docs/results/07-gate.md).

| Typing by touch | The browser |
|---|---|
| ![Omarchy with an on-screen keyboard](photos/03-omarchy-test-touch-keyboard.png) | ![Omarchy's website in Omarchy](photos/04-omarchy-test-browser.png) |

**Happened**
- **It works.** The 2017 graphics chip draws the full desktop, with no faults (but see the
  [harmless warnings](docs/results/07-gate.md) we first missed). Typing, the menu, switching
  desktops and video all work by touch, and feel smooth.
- **Apps can't be closed by touch.** Omarchy expects a keyboard shortcut for that. It's the first
  thing to build.
- The first start gave a black screen. The program that starts Omarchy's session looked for a
  console, which a test inside a container doesn't have. One setting fixed it.
- The on-screen keyboard didn't start either: it needs a library its package doesn't mention.
- Without a keyboard, any password prompt is a trap. We met two: Omarchy's idle lock, and
  Chromium's key storage on first start.
- We promised Plasma would be back "at 21:12". Then Wi-Fi connected, the tablet's clock corrected
  itself by several hours, and that time meant nothing. **Lesson:** say "in 10 minutes".

**Half the speakers.** In Plasma, sound comes from one side only. The port switches off the top two of the
four speakers on the LTE model: on some units their pins may belong to a protected part of the processor,
and touching those restarts the tablet. The top pair plays the left channel, so everything that was only on the
left was lost: of three test sounds (left, right, both), the owner heard two. A small
[PipeWire setting](packages/gts3-support/53-speaker-mono.conf) now mixes both channels, and all three can be heard, still from one
side of the tablet. Getting the top pair to play is a separate experiment.

**Learned.** Check that a fix is really running before asking someone to listen. Our first attempt hadn't loaded,
and the first measurement was taken at the wrong point.

**Decision: go.** Omarchy will replace Nura.

## 2026-12-28: Sleep

**Did.** Nothing on purpose. The tablet had already slept four times in Nura, once for almost four hours, so the
logs had the answer.

**Happened**
- All four sleeps ended with a normal wake-up.
- It spent 94% of its sleeping time in the processor's low-power state. We had worried it might never get there on the
  LTE model, because the port turns the modem off.
- The battery went from 69% to 63% in 3 hours 52 minutes: about 1.5% an hour, or two and a half days of
  standby from full. That is one measurement, and it includes a few minutes awake.

**Learned.** Look at what the logs already recorded before planning a long test.

## 2026-12-28: Omarchy starts on its own

**Did.** Built the complete system on the laptop, copied it into a folder on the tablet, and gave it an entry in the
boot menu. Nura is still there and still the default. [Full results](docs/results/08-trial.md).

![Omarchy's desktop on the tablet, just after its first start](photos/05-omarchy-first-start.png)

**Happened**
- **The desktop appeared on the first try,** 21 seconds after the kernel started, with nothing typed. Touch, rotation,
  Wi-Fi, video, sound and sleep work.
- The three buttons at the top right are ours: on-screen keyboard, rotation lock, and ✕ to close an app.
- **The laptop couldn't connect.** The firewall was refusing everything, even the USB cable we had set up for
  exactly this kind of trouble. The owner typed one command on the tablet's own on-screen keyboard and let us in.
- We blamed the order in which services start. The log said otherwise: Omarchy's firewall uses two features that
  this kernel doesn't have.
- We then called it fixed, and it wasn't. The tablet we tested on had already been changed by that one command, which
  hid a third rule with the same problem. Checking the newly built system found it.
- The video decoder failed on the first start and worked on the second, because its firmware is only copied during the first.

**Learned**
- Test a fix from the state a new user will be in, not on the machine you have been repairing.
- A rescue path is only worth something once it has been tried.

## 2026-12-28: The freeze

**Happened.** While the finished system was being copied to the laptop, the tablet froze. It still answered pings,
and nothing else. We repeated the same load (all four cores busy) with more and more measuring:

| Settings | Result |
|---|---|
| Normal, first time | Froze within a minute |
| Normal | Restarted by itself after about 2 minutes of load |
| Top speed limited to 1.4 and 1.55 GHz | Core 2 stopped after about 1.5 minutes |
| Deep idle state switched off | Core 2 stopped after about 5 minutes, then core 3 |
| Normal, recording every core | Core 2 stopped after about 2 minutes |

**What we know.** Core 2, one of the two fast ones, goes idle and never comes back: its timer stops, and it doesn't
answer the other cores. The rest of the system then waits for it until everything hangs. The kernel gives no warning,
because it believes the core has nothing to do. The battery voltage was steady.

**What we don't know:** the cause. The port runs the processor at one fixed voltage, which
[another owner measured in detail](https://github.com/wh1ter0z3/gts3lwifi-mainline/issues/37), but limiting the
speed didn't help us, so that is not proven to be it.

**Learned**
- Light use hid this for two days. Put a system under real load before trusting it.
- We were sure of the cause twice, and wrong twice. Recording what the cores were doing taught us more than two
  rounds of guessing.

## 2026-12-28: Installed

**Decision.** The owner chose to install anyway: Nura has the same kernel and the same problem.

**Happened**
- The first two attempts to write the image stopped early. The recovery's own `dd` can't take large blocks through the
  USB connection, and its `umount` also disconnects the partition underneath. Our tests hadn't imitated either.
  [restore.sh](scripts/restore.sh) had the first problem too, and we would have found out when we needed it.
- The third attempt wrote 5.3 GB in under nine minutes, read it back and found it identical.
- The tablet now starts Omarchy by itself, in 22 seconds, with no failed services.

**Not tested yet on the installed system:** an update, going back after a bad one, and a night on battery.

## 2026-12-28: The end of the experiment

**Did it work?** Yes, with one serious fault. A 2017 Android tablet now starts a current Linux kernel and Omarchy by
itself, and is used entirely by touch. But it hangs after minutes of heavy work, so we can't call it reliable.

**Left open,** for whoever goes on from here:
- **The freeze.** One test is still untried: a fixed, moderate speed and no deep idle states, both at once. If the tablet
  survives that, settings can fix it. If not, it needs a change in the kernel.
- A full update, and going back after a bad one.
- A night on battery with Omarchy.
- The other pair of speakers, sleep when the cover closes, and a lock screen that works by touch.
- An independent review of the code. Our tests imitate the tablet, and it has already shown twice where they fell short.

Thanks to the people behind the [kernel port](https://github.com/wh1ter0z3/gts3lwifi-mainline). None of this would
have started without it.
