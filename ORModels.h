#import <Foundation/Foundation.h>

extern NSString *const ORRoleUser;
extern NSString *const ORRoleAssistant;
extern NSString *const ORRoleSystem;

@interface ORChat : NSObject
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *model;
@property (nonatomic, copy) NSString *preview;
@property (nonatomic, assign) NSTimeInterval updatedAt;
@property (nonatomic, assign) NSInteger messageCount;
@end

@interface ORMessage : NSObject
@property (nonatomic, assign) int64_t messageId;
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy) NSString *role;
@property (nonatomic, copy) NSString *content;
@property (nonatomic, assign) NSTimeInterval createdAt;
/// Cached layout height; -1 means "not measured yet". Kept on the object so the
/// table view never re-measures the same row twice.
@property (nonatomic, assign) CGFloat cachedHeight;
@property (nonatomic, assign) CGFloat cachedHeightForWidth;
@end
