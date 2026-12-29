# rtw88-patches

A few patches for `rtw88`, the Linux driver for Realtek Wi-Fi 5 adapters, on
top of Ubuntu 26.04's version of it. They are about one failure on PCIe
adapters such as the RTL8821CE and RTL8822CE.

**Status: experimental. The patched driver builds, but has not been run on
hardware yet, and there is no installer.**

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

3. **Reset the device when TX stalls.** A safety net, not a fix. If packets
   have been waiting for 8 to 10 seconds and none has gone out, it logs the
   state of the queue and resets the adapter, at most three times in 10
   minutes. It isn't known yet whether this reset is enough after the error
   above.

When the third one acts, the kernel log has lines like these, with
`TX is moving again` once a packet goes out:

    TX queue 1 stalled: 254 waiting, driver rp 17 wp 15, device rp 17 wp 15, stopped 1
    TX queue 1 next packet at 0x00000000feba6000, last finished at 0x00000000feba4000
    resetting the device to get TX moving

If one of those addresses is on the same page as the one in the memory error,
that says which packet the adapter was reading. The driver's
`firmware crash, start reset and recover` warning comes right after; it is
part of the same recovery and doesn't mean that the firmware crashed.

## Source

`rtw88/` is `drivers/net/wireless/realtek/rtw88` from the tag
`Ubuntu-7.0.0-56.56` in
[Ubuntu's kernel repository](https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/resolute).
To see everything that was changed:

    git diff $(git log --reverse --format=%h | head -1) -- rtw88

## Building

Needs the headers for the running kernel. This only builds the modules:

    make -C /lib/modules/$(uname -r)/build M=$PWD modules

## License

The same as the driver: GPL-2.0 or BSD-3-Clause, at your choice, except
`rtw88/Kconfig`, which is GPL-2.0 only. The texts are in [LICENSES](LICENSES).
