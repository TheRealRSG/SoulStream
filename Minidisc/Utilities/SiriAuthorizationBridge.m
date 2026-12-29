#import "SiriAuthorizationBridge.h"
#import <Security/Security.h>

// SecTask is exported by Security.framework on iOS but is not in the public SDK headers.
typedef struct CF_BRIDGED_TYPE(id) __SecTask *SecTaskRef;
extern SecTaskRef _Nullable SecTaskCreateFromSelf(CFAllocatorRef _Nullable allocator);
extern CFTypeRef _Nullable SecTaskCopyValueForEntitlement(
    SecTaskRef task,
    CFStringRef entitlement,
    CFErrorRef _Nullable * _Nullable error
);

BOOL MinidiscProcessHasEntitlement(NSString *entitlement) {
    if (entitlement.length == 0) {
        return NO;
    }
    SecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
    if (task == NULL) {
        return NO;
    }
    CFErrorRef error = NULL;
    CFTypeRef value = SecTaskCopyValueForEntitlement(task, (__bridge CFStringRef)entitlement, &error);
    CFRelease(task);
    if (error != NULL) {
        CFRelease(error);
        error = NULL;
    }
    if (value == NULL) {
        return NO;
    }
    BOOL present = NO;
    if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
        present = CFBooleanGetValue((CFBooleanRef)value);
    } else {
        present = YES;
    }
    CFRelease(value);
    return present;
}

BOOL MinidiscSiriEntitlementAvailable(void) {
    return MinidiscProcessHasEntitlement(@"com.apple.developer.siri");
}

INSiriAuthorizationStatus MinidiscSiriAuthorizationStatus(void) {
    if (!MinidiscSiriEntitlementAvailable()) {
        return INSiriAuthorizationStatusDenied;
    }
    // Entitlement is present, so this should not throw. Keep @try as a last resort
    // for unexpected Intents failures that are not thrown from dispatch_once.
    @try {
        return [INPreferences siriAuthorizationStatus];
    } @catch (NSException *exception) {
        return INSiriAuthorizationStatusDenied;
    }
}

void MinidiscRequestSiriAuthorization(void (^handler)(INSiriAuthorizationStatus status)) {
    if (!MinidiscSiriEntitlementAvailable()) {
        if (handler) {
            handler(INSiriAuthorizationStatusDenied);
        }
        return;
    }
    @try {
        [INPreferences requestSiriAuthorization:handler];
    } @catch (NSException *exception) {
        if (handler) {
            handler(INSiriAuthorizationStatusDenied);
        }
    }
}
