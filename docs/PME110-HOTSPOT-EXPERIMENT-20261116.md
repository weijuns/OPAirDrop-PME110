# PME110 hotspot experiment, 2026-11-16

This is a local 1.1.5-test experiment, not a published stable release.

## Implemented

- `debug.opairshare.awdl_channel=6` selects channel 6 consistently in native
  lease startup, controller preparation and daemon startup. Default remains 149.
- With `debug.opairshare.hotspot_coex6=1`, an owned, live Ch6 lease registered
  with ConnectivityService and an active ap0 can pass the stock AP-down wait.
  Wi-Fi Aware/Direct readiness checks and real controller completion still run.
- In that same explicitly enabled session, the admitted OShare receiver remains
  available after BLE wakeup expires. Disabled/suspended advertising modes and
  receiver ownership/release continue through the stock implementation.
- The Android sender UI now shows “等待对方确认” after its bytes reach 100%,
  keeps the displayed percentage below 100, and marks completion on status 1006.
  This does not synchronize sender and receiver byte counters or change Mac UI.

## Observed on the device

- Phone AP: 5745 MHz; Mac associated on channel 149, 5 GHz, 80 MHz.
- Internet check through en0 returned HTTP 204 while AWDL used Ch6.
- Before the changes, controller startup waited with an active hotspot, and
  later BLE wakeup expiry stopped NSD advertising and emitted STOP_RECEIVE.
- After the receive change, all seven samples over two minutes reported actual
  NSD advertising true; AP frequency stayed 5745 MHz.
- User initiated both directions with an approximately 8 MB photo and reported
  success in about one minute each. Logs contain outgoing and incoming 1006.
- Throughput is still inadequate and variable. Generated 1 MiB baseline probes
  took 4.37 s and 2.19 s; a 4 MiB probe took 58.91 s. The original benchmark
  server's 10-second acknowledgement timeout expired in the latter run even
  though the receiver later validated all bytes. Receiver elapsed time is used.
- A bounded Ch149 comparison caused an Internet timeout; Ch6 recovery restored
  HTTP 204. This establishes a regression in that trial, not a hardware proof.
- Wonder rejects changing power save with EOPNOTSUPP. A wlan0 power comparison
  gave mixed small-probe results; the larger off trial stalled after 1.23 MB.
  Both interfaces were checked back at their original power-save-on state.
  No automatic power policy was deployed.

## Validation and remaining work

Source build, APK signature verification, final DEX runtime dependency check,
existing bridge regressions and the added sender-confirmation regression pass.
Final installed APK SHA256:
`2309ac10cad2f6e7855b49a678e258e02129d4effbe4f42a0e4e12191d0e58d7`.

The UI-only final rebuild still needs a user-visible transfer check. Long-term
stability, 2.4 GHz hotspot coexistence, automatic band selection, startup with
phone Wi-Fi disabled and improved throughput are not validated. The AP-ready
check deliberately remains behind the manual experiment flag; it does not
claim to detect AP frequency or provide an automatic band policy.

Session evidence is stored outside the repository under
`research/mtk-wonder/evidence/hotspot-session-20261116/`. It contains local device
information and is not release content. No reboot, driver unload, root/SELinux
change or automatic user-file transfer was performed.
