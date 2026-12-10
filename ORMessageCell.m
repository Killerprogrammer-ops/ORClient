#import "ORMessageCell.h"

static const CGFloat kHPad = 12.0;
static const CGFloat kVPad = 8.0;
static const CGFloat kRoleHeight = 15.0;

@implementation ORMessageCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		self.contentView.opaque = YES;

		_roleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
		_roleLabel.font = [UIFont boldSystemFontOfSize:11.0];
		_roleLabel.textColor = [UIColor grayColor];
		_roleLabel.opaque = YES;
		_roleLabel.backgroundColor = [UIColor whiteColor];
		[self.contentView addSubview:_roleLabel];

		_bodyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
		_bodyLabel.font = [[self class] bodyFont];
		_bodyLabel.numberOfLines = 0;
		_bodyLabel.lineBreakMode = NSLineBreakByWordWrapping;
		_bodyLabel.textColor = [UIColor blackColor];
		_bodyLabel.opaque = YES;
		_bodyLabel.backgroundColor = [UIColor whiteColor];
		[self.contentView addSubview:_bodyLabel];
	}
	return self;
}

+ (UIFont *)bodyFont {
	static UIFont *font = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ font = [UIFont systemFontOfSize:15.0]; });
	return font;
}

- (void)configureWithMessage:(ORMessage *)message {
	BOOL isUser = [message.role isEqualToString:ORRoleUser];
	self.roleLabel.text = isUser ? @"YOU" : ([message.role isEqualToString:ORRoleSystem] ? @"SYSTEM" : @"ASSISTANT");
	self.roleLabel.textColor = isUser ? [UIColor colorWithWhite:0.35 alpha:1.0] : [UIColor colorWithRed:0.0 green:0.36 blue:0.60 alpha:1.0];
	self.bodyLabel.text = message.content ?: @"";

	UIColor *bg = isUser ? [UIColor colorWithWhite:0.96 alpha:1.0] : [UIColor whiteColor];
	self.contentView.backgroundColor = bg;
	self.backgroundColor = bg;
	self.roleLabel.backgroundColor = bg;
	self.bodyLabel.backgroundColor = bg;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGRect b = self.contentView.bounds;
	CGFloat w = b.size.width - kHPad * 2.0;
	self.roleLabel.frame = CGRectMake(kHPad, kVPad, w, kRoleHeight);
	self.bodyLabel.frame = CGRectMake(kHPad, kVPad + kRoleHeight + 2.0, w,
	                                  b.size.height - (kVPad * 2.0 + kRoleHeight + 2.0));
}

+ (CGFloat)heightForMessage:(ORMessage *)message width:(CGFloat)width {
	if (message.cachedHeight > 0 && fabs(message.cachedHeightForWidth - width) < 0.5) {
		return message.cachedHeight;
	}
	CGFloat textWidth = width - kHPad * 2.0;
	NSString *text = message.content.length ? message.content : @" ";
	CGRect rect = [text boundingRectWithSize:CGSizeMake(textWidth, CGFLOAT_MAX)
	                                 options:NSStringDrawingUsesLineFragmentOrigin
	                              attributes:@{NSFontAttributeName: [self bodyFont]}
	                                 context:nil];
	CGFloat height = ceil(rect.size.height) + kVPad * 2.0 + kRoleHeight + 2.0;
	if (height < 44.0) height = 44.0;
	message.cachedHeight = height;
	message.cachedHeightForWidth = width;
	return height;
}

@end
