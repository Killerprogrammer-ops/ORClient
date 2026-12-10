#import <UIKit/UIKit.h>
#import "ORModels.h"

/// Plain, manually laid out cell. No Auto Layout, no attributed strings,
/// no bubbles with shadows - just two UILabels and a hairline.
@interface ORMessageCell : UITableViewCell

@property (nonatomic, readonly) UILabel *roleLabel;
@property (nonatomic, readonly) UILabel *bodyLabel;

- (void)configureWithMessage:(ORMessage *)message;

+ (UIFont *)bodyFont;
+ (CGFloat)heightForMessage:(ORMessage *)message width:(CGFloat)width;

@end
