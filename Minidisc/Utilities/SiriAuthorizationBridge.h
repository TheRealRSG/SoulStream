#import <Foundation/Foundation.h>
#import <Intents/Intents.h>

NS_ASSUME_NONNULL_BEGIN

/// `INPreferences` raises if the process lacks `com.apple.developer.siri`.
/// These wrappers catch that exception so Settings > Application cannot crash.
INSiriAuthorizationStatus MinidiscSiriAuthorizationStatus(void);
void MinidiscRequestSiriAuthorization(void (^handler)(INSiriAuthorizationStatus status));
BOOL MinidiscSiriEntitlementAvailable(void);

NS_ASSUME_NONNULL_END
