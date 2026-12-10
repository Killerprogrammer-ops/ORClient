#import "ORChatListViewController.h"
#import "ORChatViewController.h"
#import "ORSettingsViewController.h"
#import "ORStore.h"
#import "ORSettings.h"

@implementation ORChatListViewController {
	UITableView *_tableView;
	NSArray<ORChat *> *_chats;
	NSDateFormatter *_dateFormatter;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"Chats";
	self.view.backgroundColor = [UIColor whiteColor];

	_dateFormatter = [[NSDateFormatter alloc] init];
	_dateFormatter.dateStyle = NSDateFormatterShortStyle;
	_dateFormatter.timeStyle = NSDateFormatterShortStyle;

	_tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 62.0;
	_tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	[self.view addSubview:_tableView];

	self.navigationItem.leftBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:@"Settings" style:UIBarButtonItemStylePlain
		                                target:self action:@selector(openSettings)];
	self.navigationItem.rightBarButtonItem =
		[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
		                                              target:self action:@selector(newChat)];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self reload];
}

- (void)reload {
	_chats = [[ORStore shared] allChats];
	[_tableView reloadData];
}

- (void)openSettings {
	ORSettingsViewController *vc = [[ORSettingsViewController alloc] init];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)newChat {
	NSString *title = [NSString stringWithFormat:@"Chat %lu", (unsigned long)(_chats.count + 1)];
	ORChat *chat = [[ORStore shared] createChatWithTitle:title model:[ORSettings shared].model];
	if (!chat) return;
	[self reload];
	[self openChat:chat];
}

- (void)openChat:(ORChat *)chat {
	ORChatViewController *vc = [[ORChatViewController alloc] initWithChat:chat];
	[self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)_chats.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *const kCell = @"chat";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCell];
	if (!cell) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:kCell];
		cell.textLabel.font = [UIFont systemFontOfSize:16.0];
		cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0];
		cell.detailTextLabel.textColor = [UIColor grayColor];
		cell.detailTextLabel.numberOfLines = 2;
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	}
	ORChat *chat = _chats[(NSUInteger)indexPath.row];
	cell.textLabel.text = chat.title.length ? chat.title : @"Untitled";
	NSString *preview = [chat.preview stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
	cell.detailTextLabel.text = preview.length
		? [NSString stringWithFormat:@"%ld msg · %@", (long)chat.messageCount, preview]
		: [NSString stringWithFormat:@"%@ · empty", chat.model.length ? chat.model : @"default model"];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	[self openChat:_chats[(NSUInteger)indexPath.row]];
}

- (NSArray<UITableViewRowAction *> *)tableView:(UITableView *)tableView
                  editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
	__weak typeof(self) weakSelf = self;
	UITableViewRowAction *del = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
	                                                              title:@"Delete"
	                                                            handler:^(UITableViewRowAction *action, NSIndexPath *ip) {
		ORChat *chat = self->_chats[(NSUInteger)ip.row];
		[[ORStore shared] deleteChat:chat.chatId];
		[weakSelf reload];
	}];
	UITableViewRowAction *rename = [UITableViewRowAction rowActionWithStyle:UITableViewRowActionStyleNormal
	                                                                 title:@"Rename"
	                                                               handler:^(UITableViewRowAction *action, NSIndexPath *ip) {
		ORChat *chat = self->_chats[(NSUInteger)ip.row];
		[weakSelf promptRenameChat:chat];
	}];
	return @[del, rename];
}

- (void)promptRenameChat:(ORChat *)chat {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Rename chat"
	                                                              message:nil
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = chat.title; }];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		NSString *name = alert.textFields.firstObject.text;
		[[ORStore shared] renameChat:chat.chatId title:name ?: @""];
		[weakSelf reload];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

@end
