#import <Foundation/Foundation.h>

/// Minimal Keychain wrapper (kSecClassGenericPassword).
/// On jailbroken devices an unsigned/ad-hoc app can be denied keychain access;
/// ORSettings automatically falls back to an on-disk store in that case.
@interface ORKeychain : NSObject

+ (BOOL)setString:(NSString *)value forKey:(NSString *)key;
+ (NSString *)stringForKey:(NSString *)key;
+ (BOOL)removeKey:(NSString *)key;

@end
