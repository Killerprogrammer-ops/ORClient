#import "ORKeychain.h"
#import <Security/Security.h>

static NSString *const kORKeychainService = @"vip.encrize.orclient";

@implementation ORKeychain

+ (NSMutableDictionary *)baseQueryForKey:(NSString *)key {
	NSMutableDictionary *q = [NSMutableDictionary dictionaryWithCapacity:4];
	q[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
	q[(__bridge id)kSecAttrService] = kORKeychainService;
	q[(__bridge id)kSecAttrAccount] = key ?: @"";
	return q;
}

+ (BOOL)setString:(NSString *)value forKey:(NSString *)key {
	if (key.length == 0) return NO;
	[self removeKey:key];
	if (value.length == 0) return YES;

	NSMutableDictionary *q = [self baseQueryForKey:key];
	q[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
	q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;

	OSStatus status = SecItemAdd((__bridge CFDictionaryRef)q, NULL);
	return status == errSecSuccess;
}

+ (NSString *)stringForKey:(NSString *)key {
	if (key.length == 0) return nil;
	NSMutableDictionary *q = [self baseQueryForKey:key];
	q[(__bridge id)kSecReturnData] = (__bridge id)kCFBooleanTrue;
	q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;

	CFTypeRef result = NULL;
	OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)q, &result);
	if (status != errSecSuccess || result == NULL) return nil;

	NSData *data = (__bridge_transfer NSData *)result;
	if (data.length == 0) return nil;
	return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

+ (BOOL)removeKey:(NSString *)key {
	if (key.length == 0) return NO;
	NSMutableDictionary *q = [self baseQueryForKey:key];
	OSStatus status = SecItemDelete((__bridge CFDictionaryRef)q);
	return status == errSecSuccess || status == errSecItemNotFound;
}

@end
