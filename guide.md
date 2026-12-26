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
- The keyboard cover, strongly recommended

## Steps

1. **[worked] Find out what you have.** Settings > About tablet: tap Build number seven times. In
   Developer options, turn on USB debugging. Plug in, accept the prompt, then run:

       adb shell getprop ro.product.model
       adb shell getprop ro.build.display.id

   Continue only with an SM-T820 or SM-T825, and use the files for that exact model.
2. **[planned] Back up every partition except user storage.** Includes the IMEI. Never share these files.
3. **[planned] Prove you can get back** to your old system.
4. **[planned] Install the lk2nd boot menu and Nura.** Erases the tablet.
5. **[planned] Check the hardware,** the battery under load, and sleep.
6. **[planned] Test Hyprland** on the tablet's screen.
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
