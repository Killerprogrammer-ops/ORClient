#import "OROpenRouterClient.h"
#import "ORSettings.h"

NSString *const OROpenRouterErrorDomain = @"vip.encrize.orclient.error";

static NSString *const kBaseURL = @"https://openrouter.ai/api/v1";
static NSString *const kReferer = @"https://github.com/encrize/orclient";
static NSString *const kTitle = @"ORClient";

#pragma mark - Handle

@interface ORRequestHandle ()
@property (nonatomic, weak) NSURLSessionTask *task;
@property (nonatomic, assign) BOOL isCancelled;
@end

@implementation ORRequestHandle
- (void)cancel {
	self.isCancelled = YES;
	[self.task cancel];
}
@end

#pragma mark - Stream context

@interface ORStreamContext : NSObject
@property (nonatomic, strong) NSMutableData *buffer;      // raw bytes not yet split into lines
@property (nonatomic, strong) NSMutableString *fullText;  // accumulated answer
@property (nonatomic, copy) void (^onDelta)(NSString *);
@property (nonatomic, copy) void (^onFinish)(NSString *, NSError *);
@property (nonatomic, strong) NSHTTPURLResponse *response;
@property (nonatomic, strong) NSMutableData *errorBody;   // body captured on non-200
@end

@implementation ORStreamContext
@end

#pragma mark - Client

@interface OROpenRouterClient () <NSURLSessionDataDelegate>
@end

@implementation OROpenRouterClient {
	NSURLSession *_plainSession;
	NSURLSession *_streamSession;
	NSMutableDictionary<NSNumber *, ORStreamContext *> *_contexts;
}

+ (instancetype)shared {
	static OROpenRouterClient *c = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ c = [[OROpenRouterClient alloc] init]; });
	return c;
}

- (instancetype)init {
	if ((self = [super init])) {
		_contexts = [NSMutableDictionary dictionary];

		NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
		cfg.timeoutIntervalForRequest = 60.0;
		cfg.timeoutIntervalForResource = 300.0;
		cfg.HTTPMaximumConnectionsPerHost = 2;
		cfg.URLCache = nil;                 // no response cache -> no RAM/disk growth
		cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
		_plainSession = [NSURLSession sessionWithConfiguration:cfg];

		NSOperationQueue *q = [[NSOperationQueue alloc] init];
		q.maxConcurrentOperationCount = 1;
		q.name = @"vip.encrize.orclient.stream";
		_streamSession = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:q];
	}
	return self;
}

#pragma mark - Request building

- (NSError *)missingKeyError {
	return [NSError errorWithDomain:OROpenRouterErrorDomain code:401
	                       userInfo:@{NSLocalizedDescriptionKey: @"API key is not set. Open Settings and paste your OpenRouter key."}];
}

- (NSMutableURLRequest *)requestForPath:(NSString *)path {
	NSURL *url = [NSURL URLWithString:[kBaseURL stringByAppendingString:path]];
	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
	NSString *key = [ORSettings shared].apiKey;
	[req setValue:[@"Bearer " stringByAppendingString:key ?: @""] forHTTPHeaderField:@"Authorization"];
	[req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
	[req setValue:kReferer forHTTPHeaderField:@"HTTP-Referer"];
	[req setValue:kTitle forHTTPHeaderField:@"X-Title"];
	return req;
}

- (NSData *)bodyForMessages:(NSArray<NSDictionary *> *)messages model:(NSString *)model stream:(BOOL)stream {
	ORSettings *s = [ORSettings shared];
	NSMutableArray *payload = [NSMutableArray arrayWithCapacity:messages.count + 1];
	if (s.systemPrompt.length > 0) {
		[payload addObject:@{@"role": @"system", @"content": s.systemPrompt}];
	}
	[payload addObjectsFromArray:messages];

	NSMutableDictionary *body = [NSMutableDictionary dictionary];
	body[@"model"] = model.length ? model : s.model;
	body[@"messages"] = payload;
	body[@"temperature"] = @(s.temperature);
	if (s.maxTokens > 0) body[@"max_tokens"] = @(s.maxTokens);
	if (stream) body[@"stream"] = @YES;

	return [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
}

- (NSError *)errorFromData:(NSData *)data statusCode:(NSInteger)code {
	NSString *message = nil;
	if (data.length) {
		id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if ([json isKindOfClass:[NSDictionary class]]) {
			id err = json[@"error"];
			if ([err isKindOfClass:[NSDictionary class]]) message = err[@"message"];
			else if ([err isKindOfClass:[NSString class]]) message = err;
		}
		if (message.length == 0) {
			message = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(0, MIN((NSUInteger)400, data.length))]
			                                encoding:NSUTF8StringEncoding];
		}
	}
	if (message.length == 0) message = [NSString stringWithFormat:@"HTTP %ld", (long)code];
	return [NSError errorWithDomain:OROpenRouterErrorDomain code:code
	                       userInfo:@{NSLocalizedDescriptionKey: message}];
}

static void ORMain(dispatch_block_t block) {
	if ([NSThread isMainThread]) block();
	else dispatch_async(dispatch_get_main_queue(), block);
}

#pragma mark - Plain request

- (ORRequestHandle *)sendMessages:(NSArray<NSDictionary *> *)messages
                            model:(NSString *)model
                       completion:(void (^)(NSString *, NSError *))completion {
	ORRequestHandle *handle = [[ORRequestHandle alloc] init];
	if ([ORSettings shared].apiKey.length == 0) {
		NSError *e = [self missingKeyError];
		ORMain(^{ if (completion) completion(nil, e); });
		return handle;
	}

	NSMutableURLRequest *req = [self requestForPath:@"/chat/completions"];
	req.HTTPMethod = @"POST";
	req.HTTPBody = [self bodyForMessages:messages model:model stream:NO];

	__weak typeof(self) weakSelf = self;
	NSURLSessionDataTask *task = [_plainSession dataTaskWithRequest:req
	                                              completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		if (handle.isCancelled) return;
		if (error) {
			ORMain(^{ if (completion) completion(nil, error); });
			return;
		}
		NSInteger code = [(NSHTTPURLResponse *)response statusCode];
		if (code < 200 || code >= 300) {
			NSError *e = [weakSelf errorFromData:data statusCode:code];
			ORMain(^{ if (completion) completion(nil, e); });
			return;
		}
		NSError *jsonError = nil;
		id json = [NSJSONSerialization JSONObjectWithData:data ?: [NSData data] options:0 error:&jsonError];
		if (![json isKindOfClass:[NSDictionary class]]) {
			NSError *e = jsonError ?: [NSError errorWithDomain:OROpenRouterErrorDomain code:-2
			                                          userInfo:@{NSLocalizedDescriptionKey: @"Malformed response"}];
			ORMain(^{ if (completion) completion(nil, e); });
			return;
		}
		NSString *text = nil;
		NSArray *choices = json[@"choices"];
		if ([choices isKindOfClass:[NSArray class]] && choices.count > 0) {
			NSDictionary *first = choices[0];
			NSDictionary *msg = [first isKindOfClass:[NSDictionary class]] ? first[@"message"] : nil;
			if ([msg isKindOfClass:[NSDictionary class]] && [msg[@"content"] isKindOfClass:[NSString class]]) {
				text = msg[@"content"];
			}
		}
		if (text == nil) {
			NSError *e = [self errorFromData:data statusCode:code];
			ORMain(^{ if (completion) completion(nil, e); });
			return;
		}
		ORMain(^{ if (completion) completion(text, nil); });
	}];
	handle.task = task;
	[task resume];
	return handle;
}

#pragma mark - Streaming request

- (ORRequestHandle *)streamMessages:(NSArray<NSDictionary *> *)messages
                              model:(NSString *)model
                            onDelta:(void (^)(NSString *))onDelta
                           onFinish:(void (^)(NSString *, NSError *))onFinish {
	ORRequestHandle *handle = [[ORRequestHandle alloc] init];
	if ([ORSettings shared].apiKey.length == 0) {
		NSError *e = [self missingKeyError];
		ORMain(^{ if (onFinish) onFinish(nil, e); });
		return handle;
	}

	NSMutableURLRequest *req = [self requestForPath:@"/chat/completions"];
	req.HTTPMethod = @"POST";
	[req setValue:@"text/event-stream" forHTTPHeaderField:@"Accept"];
	req.HTTPBody = [self bodyForMessages:messages model:model stream:YES];

	NSURLSessionDataTask *task = [_streamSession dataTaskWithRequest:req];

	ORStreamContext *ctx = [[ORStreamContext alloc] init];
	ctx.buffer = [NSMutableData dataWithCapacity:2048];
	ctx.fullText = [NSMutableString stringWithCapacity:1024];
	ctx.onDelta = onDelta;
	ctx.onFinish = onFinish;

	@synchronized (_contexts) {
		_contexts[@(task.taskIdentifier)] = ctx;
	}
	handle.task = task;
	[task resume];
	return handle;
}

- (ORStreamContext *)contextForTask:(NSURLSessionTask *)task {
	@synchronized (_contexts) { return _contexts[@(task.taskIdentifier)]; }
}

- (void)dropContextForTask:(NSURLSessionTask *)task {
	@synchronized (_contexts) { [_contexts removeObjectForKey:@(task.taskIdentifier)]; }
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
	ORStreamContext *ctx = [self contextForTask:dataTask];
	if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
		ctx.response = (NSHTTPURLResponse *)response;
		if (ctx.response.statusCode < 200 || ctx.response.statusCode >= 300) {
			ctx.errorBody = [NSMutableData data];
		}
	}
	completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
	ORStreamContext *ctx = [self contextForTask:dataTask];
	if (!ctx) return;

	if (ctx.errorBody) {                    // error path: just collect a small body
		if (ctx.errorBody.length < 4096) [ctx.errorBody appendData:data];
		return;
	}

	[ctx.buffer appendData:data];
	[self drainSSEBuffer:ctx];
}

/// Splits the byte buffer on "\n" and consumes complete `data: {...}` lines.
/// Incomplete tail bytes stay in the buffer until the next chunk arrives.
- (void)drainSSEBuffer:(ORStreamContext *)ctx {
	const char *bytes = (const char *)ctx.buffer.bytes;
	NSUInteger length = ctx.buffer.length;
	NSUInteger lineStart = 0;
	NSMutableString *batch = nil;   // coalesce deltas from one network chunk into one UI update

	for (NSUInteger i = 0; i < length; i++) {
		if (bytes[i] != '\n') continue;

		NSUInteger lineLength = i - lineStart;
		if (lineLength > 0 && bytes[i - 1] == '\r') lineLength--;

		if (lineLength > 6 && strncmp(bytes + lineStart, "data: ", 6) == 0) {
			const char *payload = bytes + lineStart + 6;
			NSUInteger payloadLength = lineLength - 6;
			if (payloadLength == 6 && strncmp(payload, "[DONE]", 6) == 0) {
				lineStart = i + 1;
				continue;
			}
			@autoreleasepool {
				NSData *jsonData = [NSData dataWithBytesNoCopy:(void *)payload length:payloadLength freeWhenDone:NO];
				id json = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:NULL];
				if ([json isKindOfClass:[NSDictionary class]]) {
					NSArray *choices = json[@"choices"];
					if ([choices isKindOfClass:[NSArray class]] && choices.count > 0) {
						NSDictionary *delta = [choices[0] isKindOfClass:[NSDictionary class]] ? choices[0][@"delta"] : nil;
						NSString *piece = [delta isKindOfClass:[NSDictionary class]] ? delta[@"content"] : nil;
						if ([piece isKindOfClass:[NSString class]] && piece.length > 0) {
							[ctx.fullText appendString:piece];
							if (!batch) batch = [NSMutableString string];
							[batch appendString:piece];
						}
					}
				}
			}
		}
		lineStart = i + 1;
	}

	if (lineStart > 0) {
		[ctx.buffer replaceBytesInRange:NSMakeRange(0, lineStart) withBytes:NULL length:0];
	}

	if (batch.length > 0 && ctx.onDelta) {
		NSString *chunk = [batch copy];
		void (^onDelta)(NSString *) = ctx.onDelta;
		dispatch_async(dispatch_get_main_queue(), ^{ onDelta(chunk); });
	}
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
	ORStreamContext *ctx = [self contextForTask:task];
	if (!ctx) return;
	[self dropContextForTask:task];

	void (^onFinish)(NSString *, NSError *) = ctx.onFinish;
	if (!onFinish) return;

	NSString *text = [ctx.fullText copy];
	NSError *finalError = error;
	if (!finalError && ctx.errorBody) {
		finalError = [self errorFromData:ctx.errorBody statusCode:ctx.response.statusCode];
	}
	if (!finalError && text.length == 0) {
		finalError = [NSError errorWithDomain:OROpenRouterErrorDomain code:-3
		                             userInfo:@{NSLocalizedDescriptionKey: @"Empty response from model"}];
	}
	dispatch_async(dispatch_get_main_queue(), ^{ onFinish(text, finalError); });
}

#pragma mark - Models

- (void)fetchModelIds:(void (^)(NSArray<NSString *> *, NSError *))completion {
	NSMutableURLRequest *req = [self requestForPath:@"/models"];
	req.HTTPMethod = @"GET";
	[[_plainSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
		if (error) { ORMain(^{ if (completion) completion(nil, error); }); return; }
		id json = [NSJSONSerialization JSONObjectWithData:data ?: [NSData data] options:0 error:NULL];
		NSMutableArray *ids = [NSMutableArray array];
		if ([json isKindOfClass:[NSDictionary class]]) {
			NSArray *list = json[@"data"];
			if ([list isKindOfClass:[NSArray class]]) {
				for (id item in list) {
					if ([item isKindOfClass:[NSDictionary class]] && [item[@"id"] isKindOfClass:[NSString class]]) {
						[ids addObject:item[@"id"]];
					}
				}
			}
		}
		[ids sortUsingSelector:@selector(compare:)];
		ORMain(^{ if (completion) completion(ids, nil); });
	}] resume];
}

@end
