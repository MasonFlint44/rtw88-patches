# rtw88-patches

A few patches for `rtw88`, the Linux driver for Realtek Wi-Fi 5 adapters, on
top of Ubuntu 26.04's version of it. They are about one failure on PCIe
adapters such as the RTL8821CE and RTL8822CE.

**Status: experimental. Tested in a virtual machine with a simulated adapter,
and each recovery step was run once on a working RTL8821CE. It hasn't met the
real failure yet.**

## The failure

Wi-Fi stops working but still looks connected. The adapter keeps receiving and
sends nothing. Turning Wi-Fi off and on doesn't help; a reboot does. It starts
with the adapter reading memory it has no access to. On Intel:

    DMAR: [DMA Read NO_PASID] Request device [03:00.0] fault addr 0xfeba6000 [fault reason 0x06] PTE Read access is not set

On AMD the message is `AMD-Vi: Event logged [IO_PAGE_FAULT ...]`.

Seen on an RTL8821CE (firmware 24.11.0, kernel 7.0.0-48). Similar reports for
the RTL8822CE:

- [lwfinger/rtw88#102](https://github.com/lwfinger/rtw88/issues/102)
- [kernel bug 214097](https://bugzilla.kernel.org/show_bug.cgi?id=214097)
- [linux-wireless, October 2022](https://lore.kernel.org/linux-wireless/CALgEgnfZGzfF5vx4GcV8AKMTJF0YeXS-vG1VEntgk=a9Oj3Paw@mail.gmail.com/)

**The root cause is not known.**

## The patches

Each is its own commit on top of the unmodified source.

1. **Wake the TX queues after restart_hw and interface up.** Taken from
   [mainline](https://github.com/torvalds/linux/commit/6ac7db1cea433674b62a856f65163e6cf9a1c239).
   Without it, a queue that filled up stays stopped after Wi-Fi is turned off
   and on. It doesn't prevent the failure.
2. **Hold irq_lock while filling a TX descriptor.** Closes a race in which two
   senders use the same descriptor and leave an old address in the next one.
   That could cause the error above, but nothing shows that it did.

3. **Recover when TX stalls.** A safety net, not a fix. If packets have been
   waiting for about 10 seconds and none has gone out, it logs the state of the
   queue and takes the next of these steps:

   1. Restart the adapter, as the driver does after a firmware crash.
   2. Unload the driver from the adapter and load it again.
   3. The same, with a PCI reset in between. Repeated every minute if needed.

   It also takes the next step if the adapter doesn't power on after one.
   Once packets have been going out for 10 seconds with no queue stuck, the
   stall is over and the next one starts at step 1 again. Intel's `iwlwifi`
   goes through similar steps. On a working RTL8821CE, step 1 took the
   connection down for 0.4 seconds and steps 2 and 3 for 5 to 6. It isn't
   known yet which step, if any, is enough after the error above.

4. **Smaller fixes for the restart and reload paths.** Unloading the driver
   during a restart could use freed memory, packets queued while the adapter
   is off could confuse the TX queue, and each restart leaked a little memory.

When the third one acts, the kernel log has lines like these:

    TX queue 1 stalled: 254 waiting, driver rp 17 wp 15, device rp 17 wp 15, stopped 1
    TX queue 1 next packet at 0x00000000feba6000, last finished at 0x00000000feba4000
    TX stall, step 1: restarting the device
    TX is moving again
    TX stall is over after step 1

If one of those addresses is on the same page as the one in the memory error,
that says which packet the adapter was reading. The driver's
`firmware crash, start reset and recover` warning comes with step 1; it is
part of the same recovery and doesn't mean that the firmware crashed.

To try a step on an adapter that works, write its number (1, 2 or 3) as root.
Wi-Fi drops while it runs:

    echo 1 > /sys/module/rtw88_pci/parameters/test_recovery

## Source

`rtw88/` is `drivers/net/wireless/realtek/rtw88` from the tag
`Ubuntu-7.0.0-56.56` in
[Ubuntu's kernel repository](https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/resolute).
To see everything that was changed:

    git diff $(git log --reverse --format=%h | head -1) -- rtw88

## Installing

For Ubuntu 26.04. Needs `dkms` and the headers of the running kernel:

    sudo apt install dkms
    sudo ./install.sh

Restart to use it. `rtw88-patches status` shows which driver each kernel uses,
and `sudo ./install.sh uninstall` goes back to Ubuntu's.

When a new kernel is installed, a hook compares the `srcversion` of its rtw88
modules with [those that these patches are based on](dkms/stock-srcversions).
If they are the same, the patched driver is built for that kernel too. If
Ubuntu changed the driver, or the build fails, that kernel uses Ubuntu's driver
and the kernel update goes on as usual. Either way it is logged:

    journalctl -t rtw88-patches

## Building

Needs the headers for the running kernel. This only builds the modules:

    make -C /lib/modules/$(uname -r)/build M=$PWD modules

## License

The same as the driver: GPL-2.0 or BSD-3-Clause, at your choice, except
`rtw88/Kconfig`, which is GPL-2.0 only. The texts are in [LICENSES](LICENSES).
