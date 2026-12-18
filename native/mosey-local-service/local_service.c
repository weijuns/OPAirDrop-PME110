#include <dlfcn.h>
#include <stdint.h>
#include <string.h>
#include <android/log.h>
typedef struct AIBinder AIBinder;
int32_t AServiceManager_registerLazyService(AIBinder *binder, const char *name) {
    typedef int32_t (*register_fn)(AIBinder *, const char *);
    register_fn original = (register_fn)dlsym(RTLD_NEXT, "AServiceManager_registerLazyService");
    if (!original) return -1;
    if (name && strcmp(name, "com.google.android.moseyservice.IMoseyService/default") == 0) {
        typedef void (*downgrade_fn)(AIBinder *);
        downgrade_fn downgrade = (downgrade_fn)dlsym(RTLD_DEFAULT, "AIBinder_forceDowngradeToSystemStability");
        if (!downgrade) return -1;
        downgrade(binder);
        __android_log_print(ANDROID_LOG_INFO, "OPAirDropNative", "Registering local system service %s", name);
    }
    return original(binder, name);
}

