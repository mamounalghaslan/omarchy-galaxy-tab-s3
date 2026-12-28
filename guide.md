# Guide: Omarchy on a Samsung Galaxy Tab S3

> **Not ready to follow yet.** Each step is marked:
> **[worked]** done on our tablet, **[planned]** not tried yet.
> Don't erase your tablet based on a planned step.

**For:** people comfortable with a Linux terminal who accept that this can go wrong. It erases
the tablet.

**Tested on:** one SM-T825 (LTE). The kernel port also supports the SM-T820 (Wi-Fi). The SM-T827
has never been tried by the port's developers.

## What you end up with

_Written at the end, with a table of what works and what doesn't._

## What you need

- The tablet, charged to at least 50%, and a USB cable that carries data
- A Linux PC with `adb`, `fastboot` and `heimdall`
- No keyboard cover needed so far: ours has none. A USB or Bluetooth keyboard may still help if
  something goes wrong

## Steps

1. **[worked] Find out what you have.** Settings > About tablet: tap Build number seven times. In
   Developer options, turn on USB debugging. Plug in, accept the prompt, then run:

       adb shell getprop ro.product.model
       adb shell getprop ro.build.display.id

   Continue only with an SM-T820 or SM-T825, and use the files for that exact model.
2. **[worked] Back up what can't be replaced.** You need a root shell. TWRP gives one:

       adb reboot recovery
       bash scripts/backup.sh private/backup

   This copies everything except user storage, about 5 GB, and only reads from the tablet. We
   stopped ours before `system`, the old OS. Make sure you have at least `efs`, `modemst1`,
   `modemst2`, `fsg`, `persist`, `boot`, `recovery` and the Wi-Fi file `bdwlan30.bin`.
   **Never share these files:** `efs` holds your IMEI.
3. **[planned] Prove you can get back** to your old system.
4. **[planned] Install the lk2nd boot menu and Nura.** Erases the tablet.
5. **[planned] Check the hardware,** the battery under load, and sleep.
6. **[worked] Test Hyprland** and an on-screen keyboard on the tablet's screen, without erasing Nura.
   On the PC:

       bash scripts/build-rootfs.sh omarchy.tar.zst

   Unpack that as root into a folder on the tablet, for example `/var/lib/omarchy-gate`, and copy
   `scripts/gate.sh` over. Connect to the tablet over SSH, then run as root:

       sh gate.sh start /var/lib/omarchy-gate 20

   Plasma closes and comes back after 20 minutes, or after `sh gate.sh stop`. Turn off the idle
   lock during the test, or it may ask for a password you can't type:

       sh gate.sh run 'omarchy-toggle-idle stay-awake'
       sh gate.sh run 'gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true'
       sh gate.sh run 'systemd-run --user --collect squeekboard'
7. **[planned] Replace Nura with Omarchy.**
8. **[planned] Make it a tablet:** on-screen keyboard, rotation, scaling.

## If something goes wrong

_Filled in from problems we actually hit._

- **The tablet doesn't show up over Wi-Fi debugging:** phone hotspots often keep devices apart.
  Use USB.

## Credits

- [wh1ter0z3 and contributors](https://github.com/wh1ter0z3/gts3lwifi-mainline): the kernel port,
  boot menu, installer and Nura
- [Omarchy](https://omarchy.org), [Arch Linux ARM](https://archlinuxarm.org),
  [postmarketOS](https://postmarketos.org) and the msm8996-mainline project
