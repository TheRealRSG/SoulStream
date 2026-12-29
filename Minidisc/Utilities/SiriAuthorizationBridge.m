#import "SiriAuthorizationBridge.h"

static BOOL MinidiscSiriUnavailable = NO;

INSiriAuthorizationStatus MinidiscSiriAuthorizationStatus(void) {
    @try {
        INSiriAuthorizationStatus status = [INPreferences siriAuthorizationStatus];
        MinidiscSiriUnavailable = NO;
        return status;
    } @catch (NSException *exception) {
        MinidiscSiriUnavailable = YES;
        return INSiriAuthorizationStatusDenied;
    }
}

void MinidiscRequestSiriAuthorization(void (^handler)(INSiriAuthorizationStatus status)) {
    @try {
        [INPreferences requestSiriAuthorization:handler];
    } @catch (NSException *exception) {
        MinidiscSiriUnavailable = YES;
        if (handler) {
            handler(INSiriAuthorizationStatusDenied);
        }
    }
}

BOOL MinidiscSiriEntitlementAvailable(void) {
    if (MinidiscSiriUnavailable) {
        return NO;
    }
    (void)MinidiscSiriAuthorizationStatus();
    return !MinidiscSiriUnavailable;
}
