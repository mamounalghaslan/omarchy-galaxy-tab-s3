# Omarchy started from the boot menu: GO

The complete system, built with [build-rootfs.sh](../../scripts/build-rootfs.sh) and copied into a folder on Nura's
partition with [trial.sh](../../scripts/trial.sh). It has its own entry in the boot menu; Nura stays installed and stays
the default. SM-T825, kernel 7.3.1, 2026-12-28. Nothing was erased.

| Check | Result |
|---|---|
| Start | 21 seconds to the desktop, twice, with nothing typed |
| Failed services | 2 on the first start (the firewall, below), 0 after the fix and a restart |
| Wi-Fi | Joins a saved network by itself; about 47 Mbit/s through a phone |
| Bluetooth | On, finds devices. Pairing not tried |
| Video | Smooth |
| Sound | Works, from one side: the port leaves out the other pair of speakers |
| Rotation | Works, and so does the lock button |
| On-screen keyboard, its button, ✕ to close | Work |
| Power button | Sleeps and wakes, without a password. The log shows two sleeps; we had planned five |
| Wi-Fi after waking | Back in about 6 seconds |
| Screen off and on, brightness | Work |
| Installing a package | Works on this kernel with `DisableSandboxFilesystem` |
| USB rescue | The PC gets an address by itself, SSH works |
| IMEI partition (`efs`) | Identical to before |
| Memory | About 2 GB of 3.5 GB available |

"Smooth" is the owner's judgement, not a measurement.

## Two problems on the first start

**The firewall refused everything, the USB rescue included.** This kernel can't log blocked traffic (`xt_LOG`) or match
IPv6 routing headers (`ip6t_rt`). `ufw` uses both, stopped halfway, and was left refusing all incoming traffic.
[firewall-files.sh](../../scripts/firewall-files.sh) now takes those rules out when the system is built. Don't turn
`ufw logging` on.

**The video decoder and the Wi-Fi tuning file were missing.** The tablet's own firmware is copied from its Android
partitions during the first start, after the drivers have looked for it. One restart fixes both.

## Known limits

- One pair of speakers.
- Bluetooth headsets can play sound, but this kernel has no RFCOMM, which hands-free calls need.

## Not tested yet

An administrator password prompt on the desktop, `omarchy update`, going back after a bad update on the
real partition, and a night on battery.
