#import "ORStore.h"
#import <sqlite3.h>

#define SQLITE_TRANSIENT_BRIDGE ((sqlite3_destructor_type)-1)

@implementation ORStore {
	sqlite3 *_db;
	dispatch_queue_t _queue;
}

+ (instancetype)shared {
	static ORStore *s = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ s = [[ORStore alloc] init]; });
	return s;
}

- (instancetype)init {
	if ((self = [super init])) {
		_queue = dispatch_queue_create("vip.encrize.orclient.db", DISPATCH_QUEUE_SERIAL);
	}
	return self;
}

- (NSString *)databasePath {
	NSString *dir = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
	if (dir.length == 0) dir = NSTemporaryDirectory();
	[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
	return [dir stringByAppendingPathComponent:@"orclient.sqlite"];
}

- (BOOL)open {
	__block BOOL ok = NO;
	dispatch_sync(_queue, ^{
		if (self->_db) { ok = YES; return; }
		int rc = sqlite3_open_v2([[self databasePath] UTF8String], &self->_db,
		                         SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, NULL);
		if (rc != SQLITE_OK) { self->_db = NULL; ok = NO; return; }

		// Small, predictable memory footprint. ~200 KB page cache instead of the 2 MB default.
		const char *pragmas =
			"PRAGMA journal_mode=WAL;"
			"PRAGMA synchronous=NORMAL;"
			"PRAGMA temp_store=FILE;"
			"PRAGMA cache_size=-200;"
			"PRAGMA foreign_keys=ON;";
		sqlite3_exec(self->_db, pragmas, NULL, NULL, NULL);

		const char *schema =
			"CREATE TABLE IF NOT EXISTS chats ("
			"  id INTEGER PRIMARY KEY AUTOINCREMENT,"
			"  title TEXT NOT NULL DEFAULT '',"
			"  model TEXT NOT NULL DEFAULT '',"
			"  created_at REAL NOT NULL,"
			"  updated_at REAL NOT NULL);"
			"CREATE TABLE IF NOT EXISTS messages ("
			"  id INTEGER PRIMARY KEY AUTOINCREMENT,"
			"  chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,"
			"  role TEXT NOT NULL,"
			"  content TEXT NOT NULL,"
			"  created_at REAL NOT NULL);"
			"CREATE INDEX IF NOT EXISTS idx_messages_chat ON messages(chat_id, id);";
		char *err = NULL;
		rc = sqlite3_exec(self->_db, schema, NULL, NULL, &err);
		if (err) sqlite3_free(err);
		ok = (rc == SQLITE_OK);
	});
	return ok;
}

- (void)close {
	dispatch_sync(_queue, ^{
		if (self->_db) { sqlite3_close_v2(self->_db); self->_db = NULL; }
	});
}

#pragma mark - Helpers

static void ORBindText(sqlite3_stmt *stmt, int idx, NSString *value) {
	sqlite3_bind_text(stmt, idx, [(value ?: @"") UTF8String], -1, SQLITE_TRANSIENT_BRIDGE);
}

static NSString *ORColumnText(sqlite3_stmt *stmt, int idx) {
	const unsigned char *t = sqlite3_column_text(stmt, idx);
	return t ? [NSString stringWithUTF8String:(const char *)t] : @"";
}

#pragma mark - Chats

- (NSArray<ORChat *> *)allChats {
	__block NSMutableArray *result = [NSMutableArray array];
	dispatch_sync(_queue, ^{
		if (!self->_db) return;
		const char *sql =
			"SELECT c.id, c.title, c.model, c.updated_at,"
			" (SELECT COUNT(*) FROM messages m WHERE m.chat_id = c.id),"
			" (SELECT substr(m2.content,1,120) FROM messages m2 WHERE m2.chat_id = c.id ORDER BY m2.id DESC LIMIT 1)"
			" FROM chats c ORDER BY c.updated_at DESC";
		sqlite3_stmt *stmt = NULL;
		if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
		while (sqlite3_step(stmt) == SQLITE_ROW) {
			ORChat *c = [[ORChat alloc] init];
			c.chatId = sqlite3_column_int64(stmt, 0);
			c.title = ORColumnText(stmt, 1);
			c.model = ORColumnText(stmt, 2);
			c.updatedAt = sqlite3_column_double(stmt, 3);
			c.messageCount = (NSInteger)sqlite3_column_int(stmt, 4);
			c.preview = ORColumnText(stmt, 5);
			[result addObject:c];
		}
		sqlite3_finalize(stmt);
	});
	return result;
}

- (ORChat *)createChatWithTitle:(NSString *)title model:(NSString *)model {
	__block ORChat *chat = nil;
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	dispatch_sync(_queue, ^{
		if (!self->_db) return;
		sqlite3_stmt *stmt = NULL;
		const char *sql = "INSERT INTO chats (title, model, created_at, updated_at) VALUES (?,?,?,?)";
		if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
		ORBindText(stmt, 1, title);
		ORBindText(stmt, 2, model);
		sqlite3_bind_double(stmt, 3, now);
		sqlite3_bind_double(stmt, 4, now);
		if (sqlite3_step(stmt) == SQLITE_DONE) {
			chat = [[ORChat alloc] init];
			chat.chatId = sqlite3_last_insert_rowid(self->_db);
			chat.title = title ?: @"";
			chat.model = model ?: @"";
			chat.updatedAt = now;
			chat.messageCount = 0;
			chat.preview = @"";
		}
		sqlite3_finalize(stmt);
	});
	return chat;
}

- (void)execSql:(const char *)sql binder:(void (^)(sqlite3_stmt *stmt))binder {
	dispatch_sync(_queue, ^{
		if (!self->_db) return;
		sqlite3_stmt *stmt = NULL;
		if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
		if (binder) binder(stmt);
		sqlite3_step(stmt);
		sqlite3_finalize(stmt);
	});
}

- (void)renameChat:(int64_t)chatId title:(NSString *)title {
	[self execSql:"UPDATE chats SET title = ? WHERE id = ?" binder:^(sqlite3_stmt *stmt) {
		ORBindText(stmt, 1, title);
		sqlite3_bind_int64(stmt, 2, chatId);
	}];
}

- (void)setModel:(NSString *)model forChat:(int64_t)chatId {
	[self execSql:"UPDATE chats SET model = ? WHERE id = ?" binder:^(sqlite3_stmt *stmt) {
		ORBindText(stmt, 1, model);
		sqlite3_bind_int64(stmt, 2, chatId);
	}];
}

- (void)deleteChat:(int64_t)chatId {
	[self execSql:"DELETE FROM messages WHERE chat_id = ?" binder:^(sqlite3_stmt *stmt) {
		sqlite3_bind_int64(stmt, 1, chatId);
	}];
	[self execSql:"DELETE FROM chats WHERE id = ?" binder:^(sqlite3_stmt *stmt) {
		sqlite3_bind_int64(stmt, 1, chatId);
	}];
}

#pragma mark - Messages

- (NSInteger)messageCountForChat:(int64_t)chatId {
	__block NSInteger count = 0;
	dispatch_sync(_queue, ^{
		if (!self->_db) return;
		sqlite3_stmt *stmt = NULL;
		if (sqlite3_prepare_v2(self->_db, "SELECT COUNT(*) FROM messages WHERE chat_id = ?", -1, &stmt, NULL) != SQLITE_OK) return;
		sqlite3_bind_int64(stmt, 1, chatId);
		if (sqlite3_step(stmt) == SQLITE_ROW) count = (NSInteger)sqlite3_column_int(stmt, 0);
		sqlite3_finalize(stmt);
	});
	return count;
}

- (NSArray<ORMessage *> *)messagesForChat:(int64_t)chatId limit:(NSInteger)limit beforeId:(int64_t)beforeId {
	if (limit <= 0) limit = 40;
	__block NSMutableArray *rows = [NSMutableArray arrayWithCapacity:limit];
	dispatch_sync(_queue, ^{
		if (!self->_db) return;
		const char *sql = beforeId > 0
			? "SELECT id, chat_id, role, content, created_at FROM messages WHERE chat_id = ? AND id < ? ORDER BY id DESC LIMIT ?"
			: "SELECT id, chat_id, role, content, created_at FROM messages WHERE chat_id = ? ORDER BY id DESC LIMIT ?";
		sqlite3_stmt *stmt = NULL;
		if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
		sqlite3_bind_int64(stmt, 1, chatId);
		if (beforeId > 0) {
			sqlite3_bind_int64(stmt, 2, beforeId);
			sqlite3_bind_int(stmt, 3, (int)limit);
		} else {
			sqlite3_bind_int(stmt, 2, (int)limit);
		}
		while (sqlite3_step(stmt) == SQLITE_ROW) {
			ORMessage *m = [[ORMessage alloc] init];
			m.messageId = sqlite3_column_int64(stmt, 0);
			m.chatId = sqlite3_column_int64(stmt, 1);
			m.role = ORColumnText(stmt, 2);
			m.content = ORColumnText(stmt, 3);
			m.createdAt = sqlite3_column_double(stmt, 4);
			[rows addObject:m];
		}
		sqlite3_finalize(stmt);
	});
	// DESC -> ASC without allocating a second array
	NSInteger i = 0, j = (NSInteger)rows.count - 1;
	while (i < j) { [rows exchangeObjectAtIndex:i withObjectAtIndex:j]; i++; j--; }
	return rows;
}

- (int64_t)appendMessageToChat:(int64_t)chatId role:(NSString *)role content:(NSString *)content {
	__block int64_t newId = 0;
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	dispatch_sync(_queue, ^{
		if (!self->_db) return;
		sqlite3_stmt *stmt = NULL;
		const char *sql = "INSERT INTO messages (chat_id, role, content, created_at) VALUES (?,?,?,?)";
		if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) != SQLITE_OK) return;
		sqlite3_bind_int64(stmt, 1, chatId);
		ORBindText(stmt, 2, role);
		ORBindText(stmt, 3, content);
		sqlite3_bind_double(stmt, 4, now);
		if (sqlite3_step(stmt) == SQLITE_DONE) newId = sqlite3_last_insert_rowid(self->_db);
		sqlite3_finalize(stmt);

		sqlite3_stmt *upd = NULL;
		if (sqlite3_prepare_v2(self->_db, "UPDATE chats SET updated_at = ? WHERE id = ?", -1, &upd, NULL) == SQLITE_OK) {
			sqlite3_bind_double(upd, 1, now);
			sqlite3_bind_int64(upd, 2, chatId);
			sqlite3_step(upd);
			sqlite3_finalize(upd);
		}
	});
	return newId;
}

- (void)updateMessage:(int64_t)messageId content:(NSString *)content {
	[self execSql:"UPDATE messages SET content = ? WHERE id = ?" binder:^(sqlite3_stmt *stmt) {
		ORBindText(stmt, 1, content);
		sqlite3_bind_int64(stmt, 2, messageId);
	}];
}

- (void)deleteMessage:(int64_t)messageId {
	[self execSql:"DELETE FROM messages WHERE id = ?" binder:^(sqlite3_stmt *stmt) {
		sqlite3_bind_int64(stmt, 1, messageId);
	}];
}

- (void)clearMessagesForChat:(int64_t)chatId {
	[self execSql:"DELETE FROM messages WHERE chat_id = ?" binder:^(sqlite3_stmt *stmt) {
		sqlite3_bind_int64(stmt, 1, chatId);
	}];
}

- (NSArray<NSDictionary *> *)contextForChat:(int64_t)chatId maxMessages:(NSInteger)maxMessages {
	NSArray<ORMessage *> *rows = [self messagesForChat:chatId limit:maxMessages beforeId:0];
	NSMutableArray *payload = [NSMutableArray arrayWithCapacity:rows.count];
	for (ORMessage *m in rows) {
		if (m.content.length == 0) continue;
		[payload addObject:@{@"role": m.role ?: ORRoleUser, @"content": m.content}];
	}
	return payload;
}

@end
