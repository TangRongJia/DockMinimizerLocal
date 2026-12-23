#import <Cocoa/Cocoa.h>
@interface Fixture : NSObject <NSApplicationDelegate>
@property(nonatomic, strong) NSMutableArray *all;
@end
@implementation Fixture
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.all = [NSMutableArray array];
    for (int i = 0; i < 2; i++) {
        NSWindow *window =
            [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 340, 132)
                                        styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                   NSWindowStyleMaskMiniaturizable)
                                          backing:NSBackingStoreBuffered
                                            defer:NO];
        window.title = [NSString stringWithFormat:@"DockMinimizer · 测试窗口 %d", i + 1];
        [window center];
        NSPoint p = window.frame.origin;
        [window setFrameOrigin:NSMakePoint(p.x + (i ? 110 : -110), p.y + (i ? -60 : 60))];
        window.releasedWhenClosed = NO;
        [self.all addObject:window];
        [window makeKeyAndOrderFront:nil];
    }
    [NSApp activate];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}
@end
int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        Fixture *delegate = [Fixture new];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
        (void)delegate.all;
    }
}
