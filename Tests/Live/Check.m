// Explicit live test only. Compiled separately, never linked into DockMinimizer.
#import <ApplicationServices/ApplicationServices.h>
#import <Cocoa/Cocoa.h>

static NSRunningApplication *target;
static AXUIElementRef dock;
static CFAbsoluteTime start;
static int hides, shows;
static void waitFor(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([until timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:until];
}
static void stamp(const char *label) {
    printf("%6.1fms  %-15s active=%d hidden=%d\n", (CFAbsoluteTimeGetCurrent() - start) * 1000, label,
           target.active, target.hidden);
}
static id readAX(AXUIElementRef item, CFStringRef key) {
    CFTypeRef result = NULL;
    if (!item || AXUIElementCopyAttributeValue(item, key, &result) != kAXErrorSuccess)
        return nil;
    return CFBridgingRelease(result);
}
static BOOL match(AXUIElementRef el) {
    if (![readAX(el, kAXSubroleAttribute) isEqualToString:(__bridge NSString *)kAXApplicationDockItemSubrole])
        return NO;
    id url = readAX(el, kAXURLAttribute);
    if ([url isKindOfClass:NSString.class])
        url = [NSURL URLWithString:url];
    return [url isKindOfClass:NSURL.class] &&
           [[url standardizedURL].path isEqual:target.bundleURL.standardizedURL.path];
}
// Count normal on-screen windows owned by the fixture. No titles or images are read.
static int visibleWindows(void) {
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    int count = 0;
    for (NSDictionary *row in all) {
        if ([row[(__bridge NSString *)kCGWindowOwnerPID] intValue] != target.processIdentifier ||
            [row[(__bridge NSString *)kCGWindowLayer] intValue] != 0)
            continue;
        CGRect r;
        if (CGRectMakeWithDictionaryRepresentation(
                (__bridge CFDictionaryRef)row[(__bridge NSString *)kCGWindowBounds], &r) &&
            r.size.width > 80 && r.size.height > 70)
            count++;
    }
    return count;
}
static BOOL frame(CGRect *rect) {
    for (id list in readAX(dock, kAXChildrenAttribute)) {
        for (id item in readAX((__bridge AXUIElementRef)list, kAXChildrenAttribute)) {
            AXUIElementRef icon = (__bridge AXUIElementRef)item;
            if (!match(icon))
                continue;
            id p = readAX(icon, kAXPositionAttribute);
            id s = readAX(icon, kAXSizeAttribute);
            return p && s && AXValueGetValue((__bridge AXValueRef)p, kAXValueCGPointType, &rect->origin) &&
                   AXValueGetValue((__bridge AXValueRef)s, kAXValueCGSizeType, &rect->size);
        }
    }
    return NO;
}
static BOOL checkHit(CGPoint point) {
    AXUIElementRef root = AXUIElementCreateSystemWide(), hit = NULL;
    AXError e = AXUIElementCopyElementAtPosition(root, point.x, point.y, &hit);
    pid_t pid = -1, dockPID = -1;
    if (hit)
        AXUIElementGetPid(hit, &pid);
    AXUIElementGetPid(dock, &dockPID);
    BOOL ok = e == kAXErrorSuccess && hit && pid == dockPID && match(hit);
    if (!ok)
        printf("Not a target Dock tile at this point. status=%d dock=%d\n", e, pid == dockPID);
    if (hit)
        CFRelease(hit);
    CFRelease(root);
    return ok;
}
static void post(CGPoint pt, CGEventType type, int number) {
    CGEventRef e = CGEventCreateMouseEvent(NULL, type, pt, kCGMouseButtonLeft);
    CGEventSetFlags(e, 0);
    CGEventSetIntegerValueField(e, kCGMouseEventClickState, 1);
    CGEventSetIntegerValueField(e, kCGMouseEventNumber, number);
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
}
// Resolve the test icon again after the auto-hidden Dock or magnification settles.
// Verify the top-level hit and application URL immediately before pressing.
static BOOL click(double hold, int number) {
    CGRect r;
    if (CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft))
        return NO;
    if (!frame(&r)) {
        printf("No Dock icon match\n");
        return NO;
    }
    CGPoint pt = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
    CGDirectDisplayID screens[12];
    uint32_t n = 0;
    CGGetActiveDisplayList(12, screens, &n);
    double nearest = INFINITY;
    CGPoint safe = pt;
    for (uint32_t i = 0; i < n; i++) {
        CGRect bounds = CGDisplayBounds(screens[i]);
        CGPoint q = CGPointMake(fmin(CGRectGetMaxX(bounds) - 1, fmax(pt.x, CGRectGetMinX(bounds))),
                                fmin(CGRectGetMaxY(bounds) - 1, fmax(pt.y, CGRectGetMinY(bounds))));
        if (hypot(q.x - pt.x, q.y - pt.y) < nearest) {
            nearest = hypot(q.x - pt.x, q.y - pt.y);
            safe = q;
        }
    }
    if (nearest > 200 || !n)
        return NO;
    post(safe, kCGEventMouseMoved, 0);
    waitFor(nearest > 0 ? 0.65 : 0.22);
    if (!frame(&r))
        return NO;
    pt = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
    if (!checkHit(pt))
        return NO;
    post(pt, kCGEventMouseMoved, 0);
    waitFor(.10);
    if (!checkHit(pt))
        return NO;
    CGEventRef cursor = CGEventCreate(NULL);
    CGPoint loc = CGEventGetLocation(cursor);
    CFRelease(cursor);
    if (hypot(loc.x - pt.x, loc.y - pt.y) > 4 ||
        CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft)) {
        puts("Pointer in use. Stopping.");
        return NO;
    }
    BOOL restoring = (number % 2 == 0);
    if (target.terminated || (restoring ? !target.hidden : (!target.active || target.hidden))) {
        puts("Unexpected application state. Stopping.");
        return NO;
    }
    start = CFAbsoluteTimeGetCurrent();
    stamp("post down");
    post(pt, kCGEventLeftMouseDown, number);
    waitFor(hold);
    stamp("post up");
    post(pt, kCGEventLeftMouseUp, number);
    return YES;
}
static void watch(NSString *name, const char *msg, int *counter) {
    [[NSWorkspace sharedWorkspace].notificationCenter
        addObserverForName:name
                    object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *note) {
                  NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
                  if (app.processIdentifier == target.processIdentifier) {
                      ++*counter;
                      stamp(msg);
                  }
                }];
}
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        setbuf(stdout, NULL);
        if (argc != 3)
            return 2;
        NSString *bid = @"local.dmcheck.blank";
        if (!CGPreflightPostEventAccess() || !AXIsProcessTrusted()) {
            puts("Needs existing test permissions.");
            return 3;
        }
        pid_t pid = (pid_t)atoi(argv[1]);
        NSURL *expectedURL = [NSURL fileURLWithPath:@(argv[2]) isDirectory:YES].standardizedURL;
        for (int attempt = 0; attempt < 40; ++attempt) {
            target = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
            if ([target.bundleIdentifier isEqualToString:bid] &&
                [expectedURL.path isEqualToString:target.bundleURL.standardizedURL.path] &&
                target.finishedLaunching)
                break;
            target = nil;
            waitFor(.1);
        }
        NSRunningApplication *dockApp =
            [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"].firstObject;
        if (!target || !dockApp) {
            puts("No test app or Dock.");
            return 4;
        }
        dock = AXUIElementCreateApplication(dockApp.processIdentifier);
        start = CFAbsoluteTimeGetCurrent();
        watch(NSWorkspaceDidHideApplicationNotification, "didHide", &hides);
        watch(NSWorkspaceDidUnhideApplicationNotification, "didUnhide", &shows);
        CGEventRef initial = CGEventCreate(NULL);
        CGPoint origin = CGEventGetLocation(initial);
        CFRelease(initial);
        double durations[] = {.025, .15, .5};
        int passed = 0;
        int total = sizeof(durations) / sizeof(durations[0]);
        if (!target.active)
            [target activateWithOptions:0];
        waitFor(.45);
        CGRect r;
        if (frame(&r))
            printf("Dock tile %s: %.0f,%.0f %.0fx%.0f\n", bid.UTF8String, r.origin.x, r.origin.y,
                   r.size.width, r.size.height);
        else {
            puts("No matching tile");
            return 5;
        }
        stamp("before");
        int windows = visibleWindows();
        printf("Visible windows: %d\n", windows);
        if (windows != 2) {
            puts("Expected two visible test windows, aborting.");
            return 5;
        }
        for (int i = 0; i < total; i++) {
            double hold = durations[i];
            printf("cycle %d hold %.3f\n", i + 1, hold);
            hides = shows = 0;
            if (!click(hold, 201 + i * 2))
                break;
            waitFor(2.15);
            stamp("settled");
            int afterHide = visibleWindows();
            printf("Visible windows after hide: %d\n", afterHide);
            BOOL hidden = afterHide == 0 && target.hidden && !target.active && hides == 1 && shows == 0;
            if (!target.hidden) {
                puts("FAIL: did not stay hidden");
                break;
            }
            if (!click(.08, 202 + i * 2))
                break;
            waitFor(.85);
            stamp("restored");
            int afterRestore = visibleWindows();
            printf("Visible windows after restore: %d\n", afterRestore);
            if (hidden && afterRestore == windows && target.active && !target.hidden && hides == 1 &&
                shows == 1)
                passed++;
            else {
                puts("FAIL: wrong transition count or restore");
                break;
            }
        }
        if (passed == total)
            post(origin, kCGEventMouseMoved, 0);
        printf("Passed %d/%d cycles\n", passed, total);
        CFRelease(dock);
        return passed == total ? 0 : 1;
    }
}
