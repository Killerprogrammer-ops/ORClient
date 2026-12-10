#import "ORModelPickerViewController.h"
#import "ORSettings.h"
#import "OROpenRouterClient.h"

@implementation ORModelPickerViewController {
	NSArray<NSString *> *_recent;
	NSArray<NSString *> *_presets;
	NSArray<NSString *> *_remote;   // fetched from /models on demand
	BOOL _loading;
}

- (instancetype)init {
	return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"Model";
	_recent = [[ORSettings shared] recentModels];
	_presets = [ORSettings presetModels];
	_remote = @[];
	self.tableView.rowHeight = 44.0;
	self.navigationItem.rightBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:@"Custom" style:UIBarButtonItemStylePlain
		                                target:self action:@selector(enterCustom)];
}

- (void)enterCustom {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Model id"
	                                                              message:@"e.g. anthropic/claude-3.5-sonnet"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.text = self.selectedModel;
		tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
		tf.autocorrectionType = UITextAutocorrectionTypeNo;
		tf.keyboardType = UIKeyboardTypeURL;
	}];
	[alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"Use" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		NSString *value = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if (value.length) [self choose:value];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)choose:(NSString *)model {
	self.selectedModel = model;
	[[ORSettings shared] rememberModel:model];
	if (self.onSelect) self.onSelect(model);
	[self.navigationController popViewControllerAnimated:YES];
}

- (void)loadRemote {
	if (_loading) return;
	_loading = YES;
	[self.tableView reloadData];
	__weak typeof(self) weakSelf = self;
	[[OROpenRouterClient shared] fetchModelIds:^(NSArray<NSString *> *ids, NSError *error) {
		__strong typeof(weakSelf) self_ = weakSelf;
		if (!self_) return;
		self_->_loading = NO;
		self_->_remote = ids ?: @[];
		[self_.tableView reloadData];
		if (error) {
			UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Failed to load models"
			                                                          message:error.localizedDescription
			                                                   preferredStyle:UIAlertControllerStyleAlert];
			[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
			[self_ presentViewController:a animated:YES completion:nil];
		}
	}];
}

#pragma mark - Table

- (NSArray<NSString *> *)rowsForSection:(NSInteger)section {
	switch (section) {
		case 0: return _recent;
		case 1: return _presets;
		default: return _remote.count ? _remote : @[(_loading ? @"Loading…" : @"Fetch full model list")];
	}
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if (section == 0) return _recent.count ? @"Recent" : nil;
	if (section == 1) return @"Presets";
	return @"OpenRouter catalog";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[self rowsForSection:section].count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *const kCell = @"model";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCell];
	if (!cell) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:kCell];
		cell.textLabel.font = [UIFont systemFontOfSize:14.0];
		cell.textLabel.adjustsFontSizeToFitWidth = YES;
		cell.textLabel.minimumScaleFactor = 0.8;
	}
	NSString *value = [self rowsForSection:indexPath.section][(NSUInteger)indexPath.row];
	cell.textLabel.text = value;
	cell.accessoryType = [value isEqualToString:self.selectedModel] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	NSString *value = [self rowsForSection:indexPath.section][(NSUInteger)indexPath.row];
	if (indexPath.section == 2 && _remote.count == 0) { [self loadRemote]; return; }
	[self choose:value];
}

@end
