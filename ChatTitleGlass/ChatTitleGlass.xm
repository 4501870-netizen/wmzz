#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <math.h>

static const void *CTGGlassKey = &CTGGlassKey;
static const CGFloat CTGCapsuleHeight = 42.0;

static BOOL CTGIsChatController(UIViewController *vc) {
    NSString *name = NSStringFromClass(vc.class).lowercaseString;
    return [name containsString:@"chat"] || [name containsString:@"msgcontent"] || [name containsString:@"message"] || [name containsString:@"session"];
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

static UIVisualEffectView *CTGGetGlass(UIViewController *vc) {
    UIVisualEffectView *glass = objc_getAssociatedObject(vc, CTGGlassKey);
    if (glass) return glass;
    id effect = nil;
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    if (glassClass) {
        effect = [[glassClass alloc] init];
        @try { [effect setValue:@0 forKey:@"style"]; } @catch (__unused NSException *e) {}
    }
    if (![effect isKindOfClass:UIVisualEffect.class]) effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    glass = [[UIVisualEffectView alloc] initWithEffect:effect];
    glass.userInteractionEnabled = NO;
    glass.clipsToBounds = YES;
    glass.layer.borderWidth = 0.7;
    glass.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:.5].CGColor;
    objc_setAssociatedObject(vc, CTGGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return glass;
}

static BOOL CTGIsTitleAccessory(UIView *v) {
    return [v isKindOfClass:UILabel.class] || [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UIButton.class];
}

static void CTGApply(UIViewController *vc) {
    if (!CTGIsChatController(vc) || !vc.view.window) return;
    UILabel *label = CTGFindTitle(vc);
    if (!label) return;

    // The WeChat label is intentionally never moved, resized, recolored or
    // reconfigured. The glass is a separate passive sibling behind the header.
    UIWindow *window = vc.view.window;
    UINavigationBar *bar = vc.navigationController.navigationBar;
    UIView *host = (bar && [label isDescendantOfView:bar]) ? bar : vc.view;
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

    UIVisualEffectView *glass = CTGGetGlass(vc);
    if (glass.superview != host) {
        [glass removeFromSuperview];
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
