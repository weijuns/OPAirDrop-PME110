# Mosey 60715 on PME110 build 17.0.2.300

Build with `sh native/mosey-local-service/build.sh`. The default toolchain is Android NDK 27.1.12297006. `ANDROID_NDK_HOME` overrides it.

The loader intercepts `AServiceManager_registerLazyService` inside the MTK daemon process. For the exact `com.google.android.moseyservice.IMoseyService/default` instance it calls `AIBinder_forceDowngradeToSystemStability` before registration. This allows the local service to register when servicemanager rejects its VINTF declaration. Mosey 60715 resolves this instance using `checkService`. The process preload changes the stability contract of that local Binder instance.

The new binding uses the phone's exact `6.12.69-android16-6-gb1d12d482d76-ab16966461-4k` headers. `kernel/mtk-pme110/import-crcs-16966461.json` records CRCs from the matching vendor modules and boot image. The boot image export arrays supplied `of_add_property` and `of_remove_property`, both `0x4f29fec3`. The binding SHA-256 is `83fd7c8c2bef8349625aa21b09bf18940272197131cb031d89fc0a07241cbe00`. Build it with the existing `kernel/mtk-pme110/build_module.py`, matching headers and the recorded CRC file, then place it at `module/kernel/16966461/mtk_wonder_bind.ko`.

On-device checks on 2026-12-18 passed module loading, driver binding, service registration, AWDL HTTPS access, native OShare peer discovery and real transfers in both directions. Generated 1 MiB and 128 MiB files matched SHA-256 at the receiver. Phone-to-Mac upload reached 12.27 MB/s in the Mosey log; a Mac-to-phone 128 MiB transfer also completed. Receiver mDNS remained active after BLE wakeup expiry. The phone's VPN HTTP proxy required a direct ProxySelector for IPv6 link-local AirDrop peers.

Cold-boot recovery through a persistent root installation remains pending. The temporary root session used for these checks disappears on reboot.
