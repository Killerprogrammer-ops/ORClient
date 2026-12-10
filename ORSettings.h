#import <Foundation/Foundation.h>

/// Global, tiny settings store.
/// API key -> Keychain (with encrypted-ish file fallback), everything else -> NSUserDefaults.
@interface ORSettings : NSObject

+ (instancetype)shared;

@property (nonatomic, copy) NSString *apiKey;        // never written to NSUserDefaults
@property (nonatomic, copy) NSString *model;         // e.g. anthropic/claude-3.5-sonnet
@property (nonatomic, copy) NSString *systemPrompt;  // optional
@property (nonatomic, assign) double temperature;    // 0.0 ... 2.0
@property (nonatomic, assign) NSInteger maxTokens;   // 0 = do not send
@property (nonatomic, assign) NSInteger contextDepth;// how many past messages are sent
@property (nonatomic, assign) BOOL streaming;        // SSE token streaming

@property (nonatomic, readonly) BOOL keychainAvailable;

/// Recently used / suggested models shown in the picker.
+ (NSArray<NSString *> *)presetModels;
- (NSArray<NSString *> *)recentModels;
- (void)rememberModel:(NSString *)model;

@end
