#import "ORChatViewController.h"
#import "ORMessageCell.h"
#import "ORStore.h"
#import "ORSettings.h"
#import "OROpenRouterClient.h"
#import "ORModelPickerViewController.h"

static const NSInteger kPageSize = 40;
static const NSInteger kMaxRowsInMemory = 120;  // hard cap on rows held in RAM

@implementation ORChatViewController {
	ORChat *_chat;
	UITableView *_tableView;
	NSMutableArray<ORMessage *> *_messages;

	UIView *_inputBar;
	UITextView *_textView;
	UIButton *_sendButton;
	UILabel *_placeholder;
	CGFloat _inputBarHeight;
	CGFloat _keyboardHeight;

	ORRequestHandle *_request;
	ORMessage *_streamingMessage;
	BOOL _hasMoreHistory;
	BOOL _pendingScroll;
	NSTimer *_streamTimer;
	BOOL _streamDirty;
}

- (instancetype)initWithChat:(ORChat *)chat {
	if ((self = [super initWithNibName:nil bundle:nil])) {
		_chat = chat;
		_messages = [NSMutableArray arrayWithCapacity:kPageSize];
		_inputBarHeight = 46.0;
	}
	return self;
}

- (void)dealloc {
	[_request cancel];
	[_streamTimer invalidate];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Lifecycle

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor whiteColor];
	self.title = _chat.title.length ? _chat.title : @"Chat";
	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)]) {
		self.edgesForExtendedLayout = UIRectEdgeNone;
	}

	_tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
	_tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	_tableView.estimatedRowHeight = 0;            // disable estimation -> no layout thrash
	_tableView.estimatedSectionHeaderHeight = 0;
	_tableView.estimatedSectionFooterHeight = 0;
	_tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
	[_tableView registerClass:[ORMessageCell class] forCellReuseIdentifier:@"msg"];
	[self.view addSubview:_tableView];

	[self buildInputBar];

	self.navigationItem.rightBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:@"Model" style:UIBarButtonItemStylePlain
		                                target:self action:@selector(pickModel)];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillChange:)
	                                             name:UIKeyboardWillChangeFrameNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(purgeCaches)
	                                             name:@"ORPurgeCaches" object:nil];

	[self loadLatestPage];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGRect b = self.view.bounds;
	CGFloat barY = b.size.height - _inputBarHeight - _keyboardHeight;
	_inputBar.frame = CGRectMake(0, barY, b.size.width, _inputBarHeight);
	_tableView.frame = CGRectMake(0, 0, b.size.width, barY);
}

- (void)buildInputBar {
	_inputBar = [[UIView alloc] initWithFrame:CGRectZero];
	_inputBar.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
	_inputBar.opaque = YES;

	UIView *hairline = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1000, 0.5)];
	hairline.backgroundColor = [UIColor colorWithWhite:0.75 alpha:1.0];
	hairline.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_inputBar addSubview:hairline];

	_textView = [[UITextView alloc] initWithFrame:CGRectZero];
	_textView.font = [UIFont systemFontOfSize:15.0];
	_textView.delegate = self;
	_textView.backgroundColor = [UIColor whiteColor];
	_textView.layer.cornerRadius = 4.0;
	_textView.layer.borderWidth = 0.5;
	_textView.layer.borderColor = [UIColor colorWithWhite:0.75 alpha:1.0].CGColor;
	_textView.textContainerInset = UIEdgeInsetsMake(6, 4, 6, 4);
	_textView.scrollsToTop = NO;
	[_inputBar addSubview:_textView];

	_placeholder = [[UILabel alloc] initWithFrame:CGRectZero];
	_placeholder.text = @"Message";
	_placeholder.font = [UIFont systemFontOfSize:15.0];
	_placeholder.textColor = [UIColor colorWithWhite:0.7 alpha:1.0];
	[_textView addSubview:_placeholder];

	_sendButton = [UIButton buttonWithType:UIButtonTypeSystem];
	[_sendButton setTitle:@"Send" forState:UIControlStateNormal];
	_sendButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
	[_sendButton addTarget:self action:@selector(sendTapped) forControlEvents:UIControlEventTouchUpInside];
	[_inputBar addSubview:_sendButton];

	[self.view addSubview:_inputBar];
	[self layoutInputBarSubviews];
}

- (void)layoutInputBarSubviews {
	CGFloat w = self.view.bounds.size.width;
	CGFloat buttonWidth = 58.0;
	_textView.frame = CGRectMake(8, 6, w - buttonWidth - 16, _inputBarHeight - 12);
	_placeholder.frame = CGRectMake(9, 6, 120, 20);
	_sendButton.frame = CGRectMake(w - buttonWidth - 4, 4, buttonWidth, _inputBarHeight - 8);
}

#pragma mark - Keyboard

- (void)keyboardWillChange:(NSNotification *)note {
	CGRect end = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
	CGRect local = [self.view convertRect:end fromView:nil];
	CGFloat overlap = CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(local);
	_keyboardHeight = MAX(0.0, overlap);
	[self.view setNeedsLayout];
	[self.view layoutIfNeeded];
	[self layoutInputBarSubviews];
	[self scrollToBottomAnimated:NO];
}

#pragma mark - Data

- (void)loadLatestPage {
	NSArray<ORMessage *> *page = [[ORStore shared] messagesForChat:_chat.chatId limit:kPageSize beforeId:0];
	[_messages setArray:page];
	_hasMoreHistory = (page.count == kPageSize);
	[_tableView reloadData];
	[self scrollToBottomAnimated:NO];
}

- (void)loadOlderPage {
	if (!_hasMoreHistory || _messages.count == 0) return;
	int64_t oldestId = _messages.firstObject.messageId;
	NSArray<ORMessage *> *page = [[ORStore shared] messagesForChat:_chat.chatId limit:kPageSize beforeId:oldestId];
	if (page.count == 0) { _hasMoreHistory = NO; [_tableView reloadData]; return; }
	_hasMoreHistory = (page.count == kPageSize);

	CGFloat before = _tableView.contentSize.height;
	CGPoint offset = _tableView.contentOffset;
	[_messages insertObjects:page atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, page.count)]];
	[_tableView reloadData];
	[_tableView layoutIfNeeded];
	offset.y += (_tableView.contentSize.height - before);
	_tableView.contentOffset = offset;
}

/// Keeps memory bounded: drop the oldest rows once the window grows too large.
- (void)trimMemoryWindow {
	if (_messages.count <= (NSUInteger)kMaxRowsInMemory) return;
	NSUInteger excess = _messages.count - (NSUInteger)kMaxRowsInMemory;
	[_messages removeObjectsInRange:NSMakeRange(0, excess)];
	_hasMoreHistory = YES;
	[_tableView reloadData];
}

- (void)purgeCaches {
	for (ORMessage *m in _messages) { m.cachedHeight = -1.0; }
	[self trimMemoryWindow];
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)_messages.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	ORMessageCell *cell = [tableView dequeueReusableCellWithIdentifier:@"msg" forIndexPath:indexPath];
	[cell configureWithMessage:_messages[(NSUInteger)indexPath.row]];
	return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	return [ORMessageCell heightForMessage:_messages[(NSUInteger)indexPath.row]
	                                 width:tableView.bounds.size.width];
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
	if (!_hasMoreHistory) return nil;
	UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
	b.frame = CGRectMake(0, 0, tableView.bounds.size.width, 36);
	[b setTitle:@"Load earlier messages" forState:UIControlStateNormal];
	b.titleLabel.font = [UIFont systemFontOfSize:13.0];
	[b addTarget:self action:@selector(loadOlderPage) forControlEvents:UIControlEventTouchUpInside];
	return b;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
	return _hasMoreHistory ? 36.0 : 0.0;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	ORMessage *m = _messages[(NSUInteger)indexPath.row];
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil
	                                                       preferredStyle:UIAlertControllerStyleActionSheet];
	[sheet addAction:[UIAlertAction actionWithTitle:@"Copy" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		[UIPasteboard generalPasteboard].string = m.content ?: @"";
	}]];
	[sheet addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[[ORStore shared] deleteMessage:m.messageId];
		[self->_messages removeObject:m];
		[self->_tableView reloadData];
	}]];
	[sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)scrollToBottomAnimated:(BOOL)animated {
	if (_messages.count == 0) return;
	NSIndexPath *last = [NSIndexPath indexPathForRow:(NSInteger)_messages.count - 1 inSection:0];
	[_tableView scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:animated];
}

#pragma mark - Text view

- (void)textViewDidChange:(UITextView *)textView {
	_placeholder.hidden = textView.text.length > 0;
	CGFloat fit = ceil([textView sizeThatFits:CGSizeMake(textView.bounds.size.width, CGFLOAT_MAX)].height);
	CGFloat target = MIN(MAX(fit + 12.0, 46.0), 120.0);
	if (fabs(target - _inputBarHeight) > 0.5) {
		_inputBarHeight = target;
		[self.view setNeedsLayout];
		[self.view layoutIfNeeded];
		[self layoutInputBarSubviews];
	}
}

#pragma mark - Sending

- (void)pickModel {
	ORModelPickerViewController *vc = [[ORModelPickerViewController alloc] init];
	vc.selectedModel = _chat.model.length ? _chat.model : [ORSettings shared].model;
	__weak typeof(self) weakSelf = self;
	vc.onSelect = ^(NSString *model) {
		__strong typeof(weakSelf) self_ = weakSelf;
		if (!self_) return;
		self_->_chat.model = model;
		[[ORStore shared] setModel:model forChat:self_->_chat.chatId];
		[[ORSettings shared] rememberModel:model];
	};
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)sendTapped {
	if (_request) { [self cancelRequest]; return; }

	NSString *text = [_textView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (text.length == 0) return;

	_textView.text = @"";
	[self textViewDidChange:_textView];

	[self appendLocalMessageWithRole:ORRoleUser content:text];

	// Rename an untitled chat after the first message
	if ([_chat.title hasPrefix:@"Chat "] && _messages.count <= 1) {
		NSString *newTitle = [text substringToIndex:MIN((NSUInteger)28, text.length)];
		_chat.title = newTitle;
		self.title = newTitle;
		[[ORStore shared] renameChat:_chat.chatId title:newTitle];
	}

	NSString *model = _chat.model.length ? _chat.model : [ORSettings shared].model;
	NSArray *context = [[ORStore shared] contextForChat:_chat.chatId maxMessages:[ORSettings shared].contextDepth];

	[self setSending:YES];

	if ([ORSettings shared].streaming) {
		_streamingMessage = [self appendLocalMessageWithRole:ORRoleAssistant content:@""];
		__weak typeof(self) weakSelf = self;
		_streamTimer = [NSTimer scheduledTimerWithTimeInterval:0.12 target:self
		                                              selector:@selector(flushStreamUI)
		                                              userInfo:nil repeats:YES];
		_request = [[OROpenRouterClient shared] streamMessages:context model:model onDelta:^(NSString *delta) {
			__strong typeof(weakSelf) self_ = weakSelf;
			if (!self_ || !self_->_streamingMessage) return;
			self_->_streamingMessage.content = [(self_->_streamingMessage.content ?: @"") stringByAppendingString:delta];
			self_->_streamDirty = YES;
		} onFinish:^(NSString *fullText, NSError *error) {
			__strong typeof(weakSelf) self_ = weakSelf;
			if (!self_) return;
			[self_ finishStreamWithText:fullText error:error];
		}];
	} else {
		__weak typeof(self) weakSelf = self;
		_request = [[OROpenRouterClient shared] sendMessages:context model:model completion:^(NSString *reply, NSError *error) {
			__strong typeof(weakSelf) self_ = weakSelf;
			if (!self_) return;
			[self_ setSending:NO];
			self_->_request = nil;
			if (error) { [self_ showError:error]; return; }
			[self_ appendLocalMessageWithRole:ORRoleAssistant content:reply];
		}];
	}
}

- (void)flushStreamUI {
	if (!_streamDirty || !_streamingMessage) return;
	_streamDirty = NO;
	NSUInteger index = [_messages indexOfObjectIdenticalTo:_streamingMessage];
	if (index == NSNotFound) return;
	_streamingMessage.cachedHeight = -1.0;
	[UIView performWithoutAnimation:^{
		[self->_tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:(NSInteger)index inSection:0]]
		                        withRowAnimation:UITableViewRowAnimationNone];
	}];
	[self scrollToBottomAnimated:NO];
}

- (void)finishStreamWithText:(NSString *)fullText error:(NSError *)error {
	[_streamTimer invalidate];
	_streamTimer = nil;
	_streamDirty = NO;
	_request = nil;
	[self setSending:NO];

	ORMessage *message = _streamingMessage;
	_streamingMessage = nil;
	if (!message) return;

	if (fullText.length > 0) message.content = fullText;

	if (message.content.length == 0) {
		[[ORStore shared] deleteMessage:message.messageId];
		[_messages removeObjectIdenticalTo:message];
	} else {
		[[ORStore shared] updateMessage:message.messageId content:message.content];
	}
	[_tableView reloadData];
	[self scrollToBottomAnimated:NO];
	if (error && error.code != NSURLErrorCancelled) [self showError:error];
}

- (void)cancelRequest {
	[_request cancel];
	_request = nil;
	[_streamTimer invalidate];
	_streamTimer = nil;
	if (_streamingMessage) [self finishStreamWithText:_streamingMessage.content error:nil];
	[self setSending:NO];
}

- (ORMessage *)appendLocalMessageWithRole:(NSString *)role content:(NSString *)content {
	int64_t newId = [[ORStore shared] appendMessageToChat:_chat.chatId role:role content:content ?: @""];
	ORMessage *m = [[ORMessage alloc] init];
	m.messageId = newId;
	m.chatId = _chat.chatId;
	m.role = role;
	m.content = content ?: @"";
	m.createdAt = [[NSDate date] timeIntervalSince1970];
	[_messages addObject:m];
	[self trimMemoryWindow];
	[_tableView reloadData];
	[self scrollToBottomAnimated:NO];
	return m;
}

- (void)setSending:(BOOL)sending {
	[_sendButton setTitle:(sending ? @"Stop" : @"Send") forState:UIControlStateNormal];
	[UIApplication sharedApplication].networkActivityIndicatorVisible = sending;
}

- (void)showError:(NSError *)error {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Request failed"
	                                                              message:[NSString stringWithFormat:@"%@ (%@ %ld)", error.localizedDescription, error.domain, (long)error.code]
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

@end

