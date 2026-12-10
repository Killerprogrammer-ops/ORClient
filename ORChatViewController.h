#import <UIKit/UIKit.h>
#import "ORModels.h"

@interface ORChatViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextViewDelegate>
- (instancetype)initWithChat:(ORChat *)chat;
@end
