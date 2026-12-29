/* Allow POSIX process APIs (fork/vfork/system/popen) that exist in iOS 15
 * libSystem.B.dylib for jailbroken CLI builds while preserving iOS version
 * availability checks (API_AVAILABLE(ios(16.0+))). */
#include_next <Availability.h>

#ifdef __IOS_PROHIBITED
#undef __IOS_PROHIBITED
#define __IOS_PROHIBITED
#endif

#ifdef __API_UNAVAILABLE_PLATFORM_ios
#undef __API_UNAVAILABLE_PLATFORM_ios
#define __API_UNAVAILABLE_PLATFORM_ios macos,unavailable
#endif
