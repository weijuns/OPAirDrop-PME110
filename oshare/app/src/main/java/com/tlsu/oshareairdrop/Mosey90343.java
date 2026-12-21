package com.tlsu.oshareairdrop;

/** Feature detection for Mosey 1.0.1019059359 (versionCode 90343). */
final class Mosey90343 {
    private Mosey90343() {}

    static boolean supported(ClassLoader loader) {
        if (loader == null) return false;
        try {
            Class<?> client = loader.loadClass("bxh");
            Class<?> binder = Class.forName("android.os.IBinder");
            client.getDeclaredMethod("e", int[].class, binder, byte[].class);
            loader.loadClass("bzf");
            loader.loadClass("car");
            return true;
        } catch (Throwable ignored) {
            return false;
        }
    }
}
