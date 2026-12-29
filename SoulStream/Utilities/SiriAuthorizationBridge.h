#import <Foundation/Foundation.h>
#import <Intents/Intents.h>

NS_ASSUME_NONNULL_BEGIN

/// Reads a signed entitlement for this process. Does not call Intents or Group Activities.
BOOL SoulStreamProcessHasEntitlement(NSString *entitlement);

/// `INPreferences` throws from `dispatch_once` when `com.apple.developer.siri` is
/// missing. That exception is not catchable with `@try`. These wrappers skip the
/// Intents call unless the signed entitlement is present.
INSiriAuthorizationStatus SoulStreamSiriAuthorizationStatus(void);
void SoulStreamRequestSiriAuthorization(void (^handler)(INSiriAuthorizationStatus status));
BOOL SoulStreamSiriEntitlementAvailable(void);

NS_ASSUME_NONNULL_END
