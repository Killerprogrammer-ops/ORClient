#import "ORSettings.h"
#import "ORKeychain.h"

static NSString *const kKeyModel = @"or.model";
static NSString *const kKeySystem = @"or.systemPrompt";
static NSString *const kKeyTemp = @"or.temperature";
static NSString *const kKeyMaxTokens = @"or.maxTokens";
static NSString *const kKeyDepth = @"or.contextDepth";
static NSString *const kKeyStream = @"or.streaming";
static NSString *const kKeyRecent = @"or.recentModels";
static NSString *const kKeychainAccount = @"openrouter.apiKey";

@implementation ORSettings {
	NSString *_cachedKey;
	BOOL _keychainAvailable;
}

+ (instancetype)shared {
	static ORSettings *s = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ s = [[ORSettings alloc] init]; });
	return s;
}

- (instancetype)init {
	if ((self = [super init])) {
		NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
		[d registerDefaults:@{
			kKeyModel: @"meta-llama/llama-3.1-8b-instruct",
			kKeySystem: @"",
			kKeyTemp: @(0.7),
			kKeyMaxTokens: @(1024),
			kKeyDepth: @(20),
			kKeyStream: @(YES)
		}];
		_keychainAvailable = [ORKeychain setString:@"probe" forKey:@"or.probe"];
		[ORKeychain removeKey:@"or.probe"];
	}
	return self;
}

#pragma mark - Fallback storage (used only when Keychain is unavailable)

- (NSString *)fallbackPath {
	NSString *dir = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES) firstObject];
	if (dir.length == 0) dir = NSTemporaryDirectory();
	[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
	return [dir stringByAppendingPathComponent:@"or.key"];
}

- (NSString *)readFallbackKey {
	NSData *data = [NSData dataWithContentsOfFile:[self fallbackPath]];
	if (data.length == 0) return nil;
	NSString *b64 = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
	NSData *raw = [[NSData alloc] initWithBase64EncodedString:b64 ?: @"" options:0];
	if (raw.length == 0) return nil;
	return [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding];
}

- (void)writeFallbackKey:(NSString *)value {
	NSString *path = [self fallbackPath];
	if (value.length == 0) {
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		return;
	}
	NSString *b64 = [[value dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
	[[b64 dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path atomically:YES];
	[[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @(0600)} ofItemAtPath:path error:NULL];
}

#pragma mark - API key

- (NSString *)apiKey {
	if (_cachedKey) return _cachedKey;
	_cachedKey = _keychainAvailable ? [ORKeychain stringForKey:kKeychainAccount] : [self readFallbackKey];
	if (!_cachedKey) _cachedKey = @"";
	return _cachedKey;
}

- (void)setApiKey:(NSString *)apiKey {
	NSString *value = [(apiKey ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	_cachedKey = value;
	if (_keychainAvailable) {
		if ([ORKeychain setString:value forKey:kKeychainAccount]) return;
		_keychainAvailable = NO;
	}
	[self writeFallbackKey:value];
}

- (BOOL)keychainAvailable { return _keychainAvailable; }

#pragma mark - Plain settings

- (NSString *)model { return [[NSUserDefaults standardUserDefaults] stringForKey:kKeyModel] ?: @""; }
- (void)setModel:(NSString *)model {
	[[NSUserDefaults standardUserDefaults] setObject:(model ?: @"") forKey:kKeyModel];
}

- (NSString *)systemPrompt { return [[NSUserDefaults standardUserDefaults] stringForKey:kKeySystem] ?: @""; }
- (void)setSystemPrompt:(NSString *)v { [[NSUserDefaults standardUserDefaults] setObject:(v ?: @"") forKey:kKeySystem]; }

- (double)temperature { return [[NSUserDefaults standardUserDefaults] doubleForKey:kKeyTemp]; }
- (void)setTemperature:(double)v {
	if (v < 0) v = 0; if (v > 2) v = 2;
	[[NSUserDefaults standardUserDefaults] setDouble:v forKey:kKeyTemp];
}

- (NSInteger)maxTokens { return [[NSUserDefaults standardUserDefaults] integerForKey:kKeyMaxTokens]; }
- (void)setMaxTokens:(NSInteger)v {
	if (v < 0) v = 0;
	[[NSUserDefaults standardUserDefaults] setInteger:v forKey:kKeyMaxTokens];
}

- (NSInteger)contextDepth {
	NSInteger v = [[NSUserDefaults standardUserDefaults] integerForKey:kKeyDepth];
	return v <= 0 ? 20 : v;
}
- (void)setContextDepth:(NSInteger)v {
	if (v < 2) v = 2; if (v > 200) v = 200;
	[[NSUserDefaults standardUserDefaults] setInteger:v forKey:kKeyDepth];
}

- (BOOL)streaming { return [[NSUserDefaults standardUserDefaults] boolForKey:kKeyStream]; }
- (void)setStreaming:(BOOL)v { [[NSUserDefaults standardUserDefaults] setBool:v forKey:kKeyStream]; }

#pragma mark - Models

+ (NSArray<NSString *> *)presetModels {
	return @[
		@"openai/gpt-4o-mini",
		@"openai/gpt-4.1-mini",
		@"anthropic/claude-3.5-sonnet",
		@"anthropic/claude-3.5-haiku",
		@"google/gemini-flash-1.5",
		@"meta-llama/llama-3.1-8b-instruct",
		@"meta-llama/llama-3.3-70b-instruct",
		@"mistralai/mistral-small",
		@"qwen/qwen-2.5-7b-instruct",
		@"deepseek/deepseek-chat"
	];
}

- (NSArray<NSString *> *)recentModels {
	return [[NSUserDefaults standardUserDefaults] stringArrayForKey:kKeyRecent] ?: @[];
}

- (void)rememberModel:(NSString *)model {
	if (model.length == 0) return;
	NSMutableArray *list = [[self recentModels] mutableCopy];
	[list removeObject:model];
	[list insertObject:model atIndex:0];
	while (list.count > 8) [list removeLastObject];
	[[NSUserDefaults standardUserDefaults] setObject:list forKey:kKeyRecent];
}

@end
