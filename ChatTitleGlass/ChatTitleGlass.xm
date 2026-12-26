#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <math.h>

static const void *CTGDiagTimeKey = &CTGDiagTimeKey;
static const NSInteger CTGGlassTag = 0x435447;
static const CGFloat CTGCapsuleHeight = 42.0;
#define CTG_DIAGNOSTIC_MODE 1

static BOOL CTGIsChatController(UIViewController *vc) {
    NSString *name = NSStringFromClass(vc.class).lowercaseString;
    return [name containsString:@"chat"] || [name containsString:@"msgcontent"] || [name containsString:@"message"] || [name containsString:@"session"];
}

static BOOL CTGPref(NSString *key) {
    id value = (__bridge_transfer id)CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR("com.wechat.liquidglass"));
    if (!value) value = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

static BOOL CTGGlobalEnabled(void) {
    return CTGPref(@"wclg_global_title_capsule_enabled");
}

static BOOL CTGChatEnabled(void) {
    return CTGPref(@"flg_chat_title_capsule") || CTGPref(@"wclg_simulated_chat_title_capsule_enabled");
}

// Only accept labels in the real top navigation zone. This deliberately excludes
// the pinned-message banner, which is lower in the conversation content view.
static BOOL CTGTopCandidate(UILabel *label, UIWindow *window) {
    if (!label.text.length || label.hidden || label.alpha < .1 || !window) return NO;
    CGRect f = [label convertRect:label.bounds toView:window];
    CGFloat w = CGRectGetWidth(window.bounds);
    CGFloat top = window.safeAreaInsets.top;
    CGFloat centerDistance = fabs(CGRectGetMidX(f) - w / 2.0);
    return f.origin.y >= MAX(20.0, top - 8.0) && CGRectGetMidY(f) <= top + 76.0 && centerDistance <= w * .34;
}

static UILabel *CTGFindTopLabel(UIView *root, UIWindow *window, UILabel *best) {
    for (UIView *v in root.subviews) {
        if ([v isKindOfClass:UILabel.class] && CTGTopCandidate((UILabel *)v, window)) {
            UILabel *label = (UILabel *)v;
            CGRect a = [label convertRect:label.bounds toView:window];
            CGRect b = best ? [best convertRect:best.bounds toView:window] : CGRectNull;
            if (!best || CGRectGetMidY(a) < CGRectGetMidY(b) || (fabs(CGRectGetMidY(a) - CGRectGetMidY(b)) < 2.0 && CGRectGetWidth(a) > CGRectGetWidth(b))) best = label;
        }
        best = CTGFindTopLabel(v, window, best);
    }
    return best;
}

static UILabel *CTGFindTitle(UIViewController *vc) {
    UIWindow *window = vc.view.window;
    if (!window) return nil;

    // Prefer the system navigation title and titleView when present.
    UINavigationBar *bar = vc.navigationController.navigationBar;
    UILabel *label = nil;
    if (bar) label = CTGFindTopLabel(bar, window, nil);
    if (!label && [vc.navigationItem.titleView isKindOfClass:UILabel.class]) {
        UILabel *candidate = (UILabel *)vc.navigationItem.titleView;
        if (CTGTopCandidate(candidate, window)) label = candidate;
    }
    // Fallback for WeChat's custom header: choose only the highest centered label
    // in the top safe-area band, never a label from the message list.
    if (!label) label = CTGFindTopLabel(vc.view, window, nil);
    if (!label && bar) label = CTGFindTopLabel(vc.navigationController.view, window, nil);
    return label;
}

static void CTGCollectRowViews(UIView *root, NSMutableArray<UIView *> *out) {
    for (UIView *v in root.subviews) {
        if (![v isKindOfClass:UIVisualEffectView.class]) [out addObject:v];
        CTGCollectRowViews(v, out);
    }
}

static UIVisualEffectView *CTGGetGlass(UIView *host) {
    UIView *existing = [host viewWithTag:CTGGlassTag];
    if ([existing isKindOfClass:UIVisualEffectView.class]) return (UIVisualEffectView *)existing;
    id effect = nil;
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if (glassClass) {
        effect = [[glassClass alloc] init];
        @try { [effect setValue:@0 forKey:@"style"]; } @catch (__unused NSException *e) {}
    }
    if (![effect isKindOfClass:UIVisualEffect.class]) effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:effect];
    glass.tag = CTGGlassTag;
    glass.userInteractionEnabled = NO;
    glass.clipsToBounds = YES;
    glass.layer.borderWidth = 0.7;
    glass.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:.5].CGColor;
    return glass;
}

static void CTGLogLayout(UIViewController *vc, UILabel *label, UIView *host, CGRect capsule) {
#if CTG_DIAGNOSTIC_MODE
    CFTimeInterval now = CACurrentMediaTime();
    NSNumber *last = objc_getAssociatedObject(vc, CTGDiagTimeKey);
    if (last && now - last.doubleValue < 0.8) return;
    objc_setAssociatedObject(vc, CTGDiagTimeKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSUInteger count = 0;
    for (UIView *v in host.subviews) if (v.tag == CTGGlassTag) count++;
    CGRect title = [label convertRect:label.bounds toView:host];
    NSLog(@"[ChatTitleGlass][diag] vc=%@ host=%@ global=%d chat=%d title=(%.1f,%.1f %.1fx%.1f) capsule=(%.1f,%.1f %.1fx%.1f) overlays=%lu textLen=%lu", NSStringFromClass(vc.class), NSStringFromClass(host.class), CTGGlobalEnabled(), CTGChatEnabled(), title.origin.x, title.origin.y, title.size.width, title.size.height, capsule.origin.x, capsule.origin.y, capsule.size.width, capsule.size.height, (unsigned long)count, (unsigned long)label.text.length);
#endif
}

static BOOL CTGIsTitleAccessory(UIView *v) {
    return [v isKindOfClass:UILabel.class] || [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UIButton.class];
}

static void CTGApply(UIViewController *vc) {
    if (!vc.view.window) return;
    BOOL isChat = CTGIsChatController(vc);
    BOOL globalOn = CTGGlobalEnabled();
    BOOL chatOn = CTGChatEnabled();
    if ((!isChat && !globalOn) || (isChat && !globalOn && !chatOn)) {
        UIView *old = [vc.navigationController.navigationBar viewWithTag:CTGGlassTag];
        old.hidden = YES;
        return;
    }
    UINavigationController *nav = vc.navigationController;
    if (nav && nav.topViewController != vc) {
        [nav.navigationBar viewWithTag:CTGGlassTag].hidden = YES;
        return;
    }
    UILabel *label = CTGFindTitle(vc);
    if (!label) return;

    // Preserve native label content/style. Add one capsule to the nav bar,
    // below the title's direct containing item (not below a nested UILabel).
    UINavigationBar *bar = nav.navigationBar;
    // Use the label's own container: UIKit requires the target sibling to share
    // its superview, and this keeps the native title rendered above the glass.
    UIView *host = label.superview ?: bar;
    if (!host) return;
    CGRect title = [label convertRect:label.bounds toView:host];
    CGFloat hostWidth = CGRectGetWidth(host.bounds);
    CGFloat centerY = CGRectGetMidY(title);
    CGFloat minX = CGRectGetMinX(title), maxX = CGRectGetMaxX(title);

    NSMutableArray<UIView *> *views = [NSMutableArray array];
    CTGCollectRowViews(host, views);
    for (UIView *v in views) {
        if (v == label || !CTGIsTitleAccessory(v) || v.hidden || v.alpha < .1) continue;
        CGRect f = [v convertRect:v.bounds toView:host];
        if (CGRectIsEmpty(f) || CGRectGetWidth(f) > 44.0 || fabs(CGRectGetMidY(f) - centerY) > 14.0) continue;
        CGFloat gap = MAX(minX - CGRectGetMaxX(f), CGRectGetMinX(f) - maxX);
        if (gap <= 20.0) {
            minX = MIN(minX, CGRectGetMinX(f));
            maxX = MAX(maxX, CGRectGetMaxX(f));
        }
    }

    CGFloat contentW = MAX(0.0, maxX - minX);
    CGFloat capsuleW = MIN(contentW + 28.0, hostWidth - 132.0);
    capsuleW = MAX(96.0, capsuleW);
    CGFloat capsuleY = centerY - CTGCapsuleHeight / 2.0;
    CGRect capsule = CGRectMake((hostWidth - capsuleW) / 2.0, capsuleY, capsuleW, CTGCapsuleHeight);

    UIVisualEffectView *glass = CTGGetGlass(host);
    glass.hidden = NO;
    if (glass.superview != host) {
        [glass removeFromSuperview];
        [host insertSubview:glass belowSubview:label];
    } else {
        [host insertSubview:glass belowSubview:label];
    }
    glass.frame = capsule;
    glass.layer.cornerRadius = CTGCapsuleHeight / 2.0;
    glass.layer.borderWidth = 1.0;
    glass.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
    glass.layer.shadowColor = UIColor.whiteColor.CGColor;
    glass.layer.shadowOpacity = 0.18;
    glass.layer.shadowRadius = 3.0;
    glass.layer.shadowOffset = CGSizeMake(0, 0);
    glass.layer.masksToBounds = NO;
    glass.contentView.layer.cornerRadius = CTGCapsuleHeight / 2.0;
    glass.contentView.clipsToBounds = YES;
    CTGLogLayout(vc, label, host, capsule);
}


%hook UIViewController
- (void)viewDidLayoutSubviews {
    %orig;
    CTGApply(self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    CTGApply(self);
}
%end
