#import "ORModels.h"
#import <UIKit/UIKit.h>

NSString *const ORRoleUser = @"user";
NSString *const ORRoleAssistant = @"assistant";
NSString *const ORRoleSystem = @"system";

@implementation ORChat
@end

@implementation ORMessage
- (instancetype)init {
	if ((self = [super init])) {
		_cachedHeight = -1.0;
		_cachedHeightForWidth = -1.0;
	}
	return self;
}
- (void)setContent:(NSString *)content {
	_content = [content copy];
	_cachedHeight = -1.0; // invalidate on edit / streaming append
}
@end
