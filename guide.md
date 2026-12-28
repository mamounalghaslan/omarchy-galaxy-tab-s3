# Guide: Omarchy on a Samsung Galaxy Tab S3

> **Read this first.** We got to the end, but the result has a serious fault: **the tablet hangs after a few minutes of
> heavy work,** and we don't know why. Browsing, video and typing are fine. A system update might not be.
> Don't do this to a tablet you depend on.
>
> Each step is marked **[worked]**, done on our tablet, or **[not tried]**.

**For:** people comfortable with a Linux terminal who accept that this can go wrong. It erases
the tablet.

**Tested on:** one SM-T825 (LTE). The kernel port also supports the SM-T820 (Wi-Fi). The SM-T827
has never been tried by the port's developers.

## What you end up with

Omarchy 4.6.3 on kernel 7.3.1, starting by itself in about 22 seconds, used by touch.

| Works | Doesn't, or not known |
|---|---|
| Touch, rotation, on-screen keyboard, closing apps with ✕ | **Long heavy work: the tablet hangs** |
| Wi-Fi, video | One of the two pairs of speakers |
| Sound, from one side | Hands-free calls over Bluetooth (the kernel lacks RFCOMM) |
| Sleep and wake with the power button | Sleep when the cover closes |
| Bluetooth finds devices | Pairing: not tried |
| Installing a single package | A full update, and going back after a bad one: not tried |

There is no lock screen: Omarchy's needs a keyboard. Anyone who picks up the tablet can use it.

Details: [the freeze](README.md#2026-12-28-the-freeze), [first real start](docs/results/08-trial.md).

## What you need

- The tablet, charged to at least 50%, and a USB cable that carries data
- A Linux PC with `adb`, `fastboot` and `heimdall`. To build the system it must run Omarchy, or Arch with Omarchy's
  package, plus `base-devel`, `btrfs-progs` and `qemu-user-static-binfmt`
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
3. **[not tried] Prove you can get back** to your old system. We skipped this. `scripts/restore.sh` has only run in
   tests, and we fixed a fault in it that would have stopped it on a real tablet.
4. **[worked] Install the lk2nd boot menu and Nura.** Erases the tablet. Follow
   [the port's install guide](https://github.com/wh1ter0z3/gts3lwifi-mainline/blob/main/docs/install.md) and use the files
   for your exact model. If you check the connection with `heimdall ... --no-reboot` first, restart into Download mode
   again before you flash.
5. **[worked] Check the hardware:** touch, Wi-Fi, sound, sleep. Also **keep all four processor cores busy for 15
   minutes.** We didn't, and found the freeze much too late. If yours hangs, stop here.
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
7. **[worked] Build Omarchy for the tablet.** No root needed. Use your account name from Nura and your own time zone:

       scripts/build-packages.sh
       TAB_USER=name TAB_TZ=Area/City scripts/build-rootfs.sh downloads/omarchy/rootfs.tar.zst

8. **[worked] Try it before erasing anything.** With Nura running, set `SSH` to a script that runs its argument on the
   tablet, with a `sudo` that asks for no password, then:

       SSH=./my-ssh.sh scripts/trial.sh install

   Restart, hold Volume Down, choose `omarchy-trial`. Restart it once more after the first start: the video decoder and
   the Wi-Fi tuning file only work from the second. Check everything you care about.
9. **[worked] Make the final image.** Start Nura again, then:

       SSH=./my-ssh.sh scripts/trial.sh pack private/final/system.tar.zst
       scripts/make-image.sh private/final/system.tar.zst private/final/image

   **Never share these files:** they hold your password hash and saved Wi-Fi. The heavy work of `pack` is what froze our
   tablet. If that happens, restart it and run `pack` again.
10. **[worked] Replace Nura.** Erases Nura and everything in it. Choose `orangefox` in the boot menu; a black screen is
    fine if `adb devices` shows `recovery`. Then:

        scripts/install.sh private/final/image --yes-erase-nura

    Restart only when it says it is done and checked.
11. **[worked] Make the first restore point,** in the tablet's terminal. The `omarchy-undo` entry doesn't work before this:

        sudo gts3-undo take

## If something goes wrong

_Filled in from problems we actually hit._

- **The tablet doesn't show up over Wi-Fi debugging:** phone hotspots often keep devices apart.
  Use USB.
- **The tablet hangs:** hold Power + Volume Down until it goes off, then let go.
- **Omarchy doesn't start:** hold Volume Down at power-on and choose `omarchy-undo`, or `orangefox` to write the image
  again. We haven't needed `omarchy-undo` yet.
- **You can't get in over USB:** the tablet is at 172.16.42.1 and gives your PC an address. Don't turn on `ufw logging`:
  this kernel can't do it, and the firewall then refuses everything.

## Credits

- [wh1ter0z3 and contributors](https://github.com/wh1ter0z3/gts3lwifi-mainline): the kernel port,
  boot menu, installer and Nura
- [Omarchy](https://omarchy.org), [Arch Linux ARM](https://archlinuxarm.org),
  [postmarketOS](https://postmarketos.org) and the msm8996-mainline project
