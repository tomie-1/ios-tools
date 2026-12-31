#include_next <os/availability.h>

#ifdef __API_UNAVAILABLE_PLATFORM_ios
#undef __API_UNAVAILABLE_PLATFORM_ios
#define __API_UNAVAILABLE_PLATFORM_ios macos,unavailable
#endif
