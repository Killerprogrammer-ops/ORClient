#import "ORSettingsViewController.h"
#import "ORSettings.h"
#import "ORStore.h"
#import "ORModelPickerViewController.h"
#import "OROpenRouterClient.h"

typedef NS_ENUM(NSInteger, ORSettingsRow) {
	ORRowApiKey = 0,
	ORRowModel,
	ORRowSystemPrompt,
	ORRowTemperature,
	ORRowMaxTokens,
	ORRowDepth,
	ORRowStreaming,
	ORRowTest,
	ORRowStorageInfo,
	ORRowCount
};

@implementation ORSettingsViewController {
	UITextField *_keyField;
	UITextField *_tempField;
	UITextField *_maxTokensField;
	UITextField *_depthField;
	UISwitch *_streamSwitch;
}

- (instancetype)init {
	return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"Settings";
	self.tableView.rowHeight = 44.0;
	self.navigationItem.rightBarButtonItem =
		[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
		                                              target:self action:@selector(saveAndClose)];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self commitFields];
}

- (void)saveAndClose {
	[self.view endEditing:YES];
	[self commitFields];
	[self.navigationController popViewControllerAnimated:YES];
}

- (void)commitFields {
	ORSettings *s = [ORSettings shared];
	if (_keyField.text) s.apiKey = _keyField.text;
	if (_tempField.text.length) s.temperature = [_tempField.text doubleValue];
	if (_maxTokensField.text.length) s.maxTokens = [_maxTokensField.text integerValue];
	if (_depthField.text.length) s.contextDepth = [_depthField.text integerValue];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - Building cells

- (UITextField *)fieldInCell:(UITableViewCell *)cell placeholder:(NSString *)placeholder value:(NSString *)value {
	UITextField *tf = [[UITextField alloc] initWithFrame:CGRectMake(120, 0, cell.contentView.bounds.size.width - 132, 44)];
	tf.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	tf.placeholder = placeholder;
	tf.text = value;
	tf.font = [UIFont systemFontOfSize:15.0];
	tf.textAlignment = NSTextAlignmentRight;
	tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
	tf.autocorrectionType = UITextAutocorrectionTypeNo;
	tf.clearButtonMode = UITextFieldViewModeWhileEditing;
	tf.delegate = self;
	[cell.contentView addSubview:tf];
	return tf;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return ORRowCount; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	ORSettings *s = [ORSettings shared];
	return s.keychainAvailable
		? @"API key is stored in the iOS Keychain (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly)."
		: @"Keychain is unavailable for this ad-hoc signed app; the key is stored in a 0600 file inside the app sandbox instead.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	ORSettings *s = [ORSettings shared];
	UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
	cell.textLabel.font = [UIFont systemFontOfSize:15.0];

	switch ((ORSettingsRow)indexPath.row) {
		case ORRowApiKey: {
			cell.textLabel.text = @"API key";
			_keyField = [self fieldInCell:cell placeholder:@"sk-or-v1-…" value:s.apiKey];
			_keyField.secureTextEntry = YES;
			break;
		}
		case ORRowModel: {
			cell.textLabel.text = @"Model";
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
			cell.selectionStyle = UITableViewCellSelectionStyleDefault;
			UILabel *v = [[UILabel alloc] initWithFrame:CGRectMake(100, 0, cell.contentView.bounds.size.width - 120, 44)];
			v.autoresizingMask = UIViewAutoresizingFlexibleWidth;
			v.textAlignment = NSTextAlignmentRight;
			v.font = [UIFont systemFontOfSize:13.0];
			v.textColor = [UIColor grayColor];
			v.adjustsFontSizeToFitWidth = YES;
			v.minimumScaleFactor = 0.7;
			v.text = s.model;
			[cell.contentView addSubview:v];
			break;
		}
		case ORRowSystemPrompt: {
			cell.textLabel.text = @"System prompt";
			[self fieldInCell:cell placeholder:@"optional" value:s.systemPrompt].tag = 100;
			break;
		}
		case ORRowTemperature: {
			cell.textLabel.text = @"Temperature";
			_tempField = [self fieldInCell:cell placeholder:@"0.7" value:[NSString stringWithFormat:@"%.2f", s.temperature]];
			_tempField.keyboardType = UIKeyboardTypeDecimalPad;
			break;
		}
		case ORRowMaxTokens: {
			cell.textLabel.text = @"Max tokens";
			_maxTokensField = [self fieldInCell:cell placeholder:@"1024" value:[NSString stringWithFormat:@"%ld", (long)s.maxTokens]];
			_maxTokensField.keyboardType = UIKeyboardTypeNumberPad;
			break;
		}
		case ORRowDepth: {
			cell.textLabel.text = @"Context messages";
			_depthField = [self fieldInCell:cell placeholder:@"20" value:[NSString stringWithFormat:@"%ld", (long)s.contextDepth]];
			_depthField.keyboardType = UIKeyboardTypeNumberPad;
			break;
		}
		case ORRowStreaming: {
			cell.textLabel.text = @"Stream tokens (SSE)";
			_streamSwitch = [[UISwitch alloc] init];
			_streamSwitch.on = s.streaming;
			[_streamSwitch addTarget:self action:@selector(toggleStreaming:) forControlEvents:UIControlEventValueChanged];
			cell.accessoryView = _streamSwitch;
			break;
		}
		case ORRowTest: {
			cell.textLabel.text = @"Test connection";
			cell.textLabel.textColor = [UIColor colorWithRed:0.0 green:0.36 blue:0.60 alpha:1.0];
			cell.selectionStyle = UITableViewCellSelectionStyleDefault;
			break;
		}
		case ORRowStorageInfo: {
			cell.textLabel.font = [UIFont systemFontOfSize:11.0];
			cell.textLabel.numberOfLines = 2;
			cell.textLabel.textColor = [UIColor grayColor];
			cell.textLabel.text = [NSString stringWithFormat:@"DB: %@", [[ORStore shared] databasePath]];
			break;
		}
		default: break;
	}
	return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	return indexPath.row == ORRowStorageInfo ? 52.0 : 44.0;
}

- (void)toggleStreaming:(UISwitch *)sender {
	[ORSettings shared].streaming = sender.on;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.row == ORRowModel) {
		[self commitFields];
		ORModelPickerViewController *vc = [[ORModelPickerViewController alloc] init];
		vc.selectedModel = [ORSettings shared].model;
		vc.onSelect = ^(NSString *model) { [ORSettings shared].model = model; };
		[self.navigationController pushViewController:vc animated:YES];
	} else if (indexPath.row == ORRowTest) {
		[self commitFields];
		[self runConnectionTest];
	}
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self.tableView reloadData];
}

- (void)runConnectionTest {
	[UIApplication sharedApplication].networkActivityIndicatorVisible = YES;
	NSArray *probe = @[@{@"role": @"user", @"content": @"ping"}];
	__weak typeof(self) weakSelf = self;
	[[OROpenRouterClient shared] sendMessages:probe model:[ORSettings shared].model completion:^(NSString *reply, NSError *error) {
		[UIApplication sharedApplication].networkActivityIndicatorVisible = NO;
		NSString *title = error ? @"Failed" : @"OK";
		NSString *msg = error ? [NSString stringWithFormat:@"%@ (%@ %ld)", error.localizedDescription, error.domain, (long)error.code] : [reply substringToIndex:MIN((NSUInteger)200, reply.length)];
		UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg
		                                                   preferredStyle:UIAlertControllerStyleAlert];
		[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
		[weakSelf presentViewController:a animated:YES completion:nil];
	}];
}

#pragma mark - UITextFieldDelegate

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
	[textField resignFirstResponder];
	return YES;
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
	if (textField.tag == 100) [ORSettings shared].systemPrompt = textField.text ?: @"";
	[self commitFields];
}

@end
