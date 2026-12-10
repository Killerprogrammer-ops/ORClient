#import <Foundation/Foundation.h>

extern NSString *const OROpenRouterErrorDomain;

/// Request handle so the UI can cancel an in-flight generation.
@interface ORRequestHandle : NSObject
@property (nonatomic, readonly) BOOL isCancelled;
- (void)cancel;
@end

/// Minimal OpenRouter chat-completions client on top of NSURLSession.
/// No third-party code, no reachability stack, no image loading, no WebView.
@interface OROpenRouterClient : NSObject

+ (instancetype)shared;

/// Non-streaming POST /chat/completions.
/// `messages` is an array of @{@"role": ..., @"content": ...} dictionaries.
/// Completion is always delivered on the main thread.
- (ORRequestHandle *)sendMessages:(NSArray<NSDictionary *> *)messages
                            model:(NSString *)model
                       completion:(void (^)(NSString *reply, NSError *error))completion;

/// Streaming (server-sent events) variant.
/// onDelta is called on the main thread for every token chunk;
/// onFinish is called once with the full text or an error.
- (ORRequestHandle *)streamMessages:(NSArray<NSDictionary *> *)messages
                              model:(NSString *)model
                            onDelta:(void (^)(NSString *delta))onDelta
                           onFinish:(void (^)(NSString *fullText, NSError *error))onFinish;

/// GET /models - used by the model picker (returns model id strings).
- (void)fetchModelIds:(void (^)(NSArray<NSString *> *ids, NSError *error))completion;

@end
