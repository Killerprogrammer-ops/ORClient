#import <Foundation/Foundation.h>
#import "ORModels.h"

/// Thin SQLite layer (libsqlite3, no ORM, no CoreData).
/// All calls are serialized on one internal queue; UI callers use the sync API
/// only for small, indexed queries (they are sub-millisecond on an A8).
@interface ORStore : NSObject

+ (instancetype)shared;

- (BOOL)open;
- (void)close;
- (NSString *)databasePath;

// Chats
- (NSArray<ORChat *> *)allChats;
- (ORChat *)createChatWithTitle:(NSString *)title model:(NSString *)model;
- (void)renameChat:(int64_t)chatId title:(NSString *)title;
- (void)setModel:(NSString *)model forChat:(int64_t)chatId;
- (void)deleteChat:(int64_t)chatId;

// Messages
- (NSInteger)messageCountForChat:(int64_t)chatId;
/// Returns up to `limit` messages ordered oldest -> newest.
/// Pass beforeId = 0 for the newest page, or the id of the oldest loaded row to page backwards.
- (NSArray<ORMessage *> *)messagesForChat:(int64_t)chatId limit:(NSInteger)limit beforeId:(int64_t)beforeId;
- (int64_t)appendMessageToChat:(int64_t)chatId role:(NSString *)role content:(NSString *)content;
- (void)updateMessage:(int64_t)messageId content:(NSString *)content;
- (void)deleteMessage:(int64_t)messageId;
- (void)clearMessagesForChat:(int64_t)chatId;

/// Chat-completions payload messages (role/content dicts), oldest -> newest,
/// limited to the last `maxMessages` rows so RAM/token use stays bounded.
- (NSArray<NSDictionary *> *)contextForChat:(int64_t)chatId maxMessages:(NSInteger)maxMessages;

@end
