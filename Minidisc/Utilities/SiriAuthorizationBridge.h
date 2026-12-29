#import <Foundation/Foundation.h>
#import <Intents/Intents.h>

NS_ASSUME_NONNULL_BEGIN

/// Reads a signed entitlement for this process. Does not call Intents or Group Activities.
BOOL MinidiscProcessHasEntitlement(NSString *entitlement);

/// `INPreferences` throws from `dispatch_once` when `com.apple.developer.siri` is
/// missing. That exception is not catchable with `@try`. These wrappers skip the
/// Intents call unless the signed entitlement is present.
INSiriAuthorizationStatus MinidiscSiriAuthorizationStatus(void);
void MinidiscRequestSiriAuthorization(void (^handler)(INSiriAuthorizationStatus status));
BOOL MinidiscSiriEntitlementAvailable(void);

NS_ASSUME_NONNULL_END
