#import <UIKit/UIKit.h>

@interface ORModelPickerViewController : UITableViewController
@property (nonatomic, copy) NSString *selectedModel;
@property (nonatomic, copy) void (^onSelect)(NSString *model);
@end
