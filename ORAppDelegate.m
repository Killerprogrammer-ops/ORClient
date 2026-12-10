#import "ORAppDelegate.h"
#import "ORChatListViewController.h"
#import "ORStore.h"

@implementation ORAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	[[ORStore shared] open];

	ORChatListViewController *list = [[ORChatListViewController alloc] init];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:list];
	nav.navigationBar.translucent = NO;  // no live blur => no GPU cost on A8

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.backgroundColor = [UIColor whiteColor];
	self.window.rootViewController = nav;
	[self.window makeKeyAndVisible];
	return YES;
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
	[[NSNotificationCenter defaultCenter] postNotificationName:@"ORPurgeCaches" object:nil];
}

- (void)applicationWillTerminate:(UIApplication *)application {
	[[NSUserDefaults standardUserDefaults] synchronize];
	[[ORStore shared] close];
}

@end
