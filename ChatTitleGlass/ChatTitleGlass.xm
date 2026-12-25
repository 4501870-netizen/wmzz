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

static UIVisualEffectView *CTGGetGlass(UILabel *label) {
    UIVisualEffectView *glass = objc_getAssociatedObject(label, CTGGlassKey);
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
    objc_setAssociatedObject(label, CTGGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return glass;
}

static void CTGApply(UIViewController *vc) {
    if (!CTGIsChatController(vc) || !vc.view.window) return;
    UILabel *label = CTGFindTitle(vc);
    if (!label) return;

    // Keep layout in window coordinates, then convert back to each view's
    // actual superview. WeChat often nests its title label in a narrow wrapper.
    UIWindow *window = vc.view.window;
    UIView *host = vc.navigationController.navigationBar;
    if (!host || ![label isDescendantOfView:host]) {
        host = label.superview ?: vc.view;
        while (host.superview && CGRectGetWidth(host.bounds) < CGRectGetWidth(vc.view.bounds) * .78 && host != vc.view) host = host.superview;
    }
    CGRect old = [label convertRect:label.bounds toView:label.superview];
    CGFloat hostWidth = CGRectGetWidth(host.bounds);
    CGRect oldWindow = [label convertRect:label.bounds toView:window];
    CGRect oldHost = [label convertRect:label.bounds toView:host];
    CGFloat navMidY = CGRectGetMidY(oldHost);

    // Collect the contiguous centered title row: title text, group count and
    // the small mute/speaker icon or other compact trailing header accessory.
    CGFloat textWidth = MAX(CGRectGetWidth(old), [label.text sizeWithAttributes:@{NSFontAttributeName:label.font ?: [UIFont systemFontOfSize:17]}].width);
    CGFloat rowMinX = CGRectGetMidX(oldWindow) - textWidth / 2.0;
    CGFloat rowMaxX = rowMinX + textWidth;
    CGFloat midY = CGRectGetMidY(oldWindow);
    NSMutableArray<UIView *> *rowViews = [NSMutableArray array];
    NSMutableArray<UIView *> *accessories = [NSMutableArray array];
    CTGCollectRowViews(host, rowViews);
    for (UIView *v in rowViews) {
        if (v == label || v.hidden || v.alpha < .1) continue;
        CGRect f = [v convertRect:v.bounds toView:vc.view.window];
        if (CGRectIsEmpty(f) || fabs(CGRectGetMidY(f) - midY) > 18.0 || CGRectGetWidth(f) > 42.0) continue;
        CGFloat gap = MAX(rowMinX - CGRectGetMaxX(f), CGRectGetMinX(f) - rowMaxX);
        if (gap <= 12.0) {
            [accessories addObject:v];
            rowMinX = MIN(rowMinX, CGRectGetMinX(f));
            rowMaxX = MAX(rowMaxX, CGRectGetMaxX(f));
        }
    }
    CGFloat maxW = MAX(100.0, hostWidth - 132.0);
    CGFloat contentW = MAX(rowMaxX - rowMinX, textWidth);
    CGFloat capsuleW = MIN(contentW + 28.0, maxW);
    capsuleW = MAX(capsuleW, 96.0);
    CGFloat titleW = MAX(60.0, MIN(CGRectGetWidth(old), capsuleW - 28.0));
    UIView *labelHost = label.superview ?: host;
    CGRect titleFrameHost = CGRectMake((CGRectGetWidth(labelHost.bounds) - titleW) / 2.0, CGRectGetMidY([label convertRect:label.bounds toView:labelHost]) - 14.0, titleW, 28.0);
    CGRect titleFrameWindow = [labelHost convertRect:titleFrameHost toView:window];
    CGRect titleFrame = [window convertRect:titleFrameWindow toView:labelHost];
    label.frame = titleFrame;
    label.numberOfLines = 1;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = NO;
    label.clipsToBounds = YES;

    UIVisualEffectView *glass = CTGGetGlass(label);
    CGRect capsule = CGRectMake((hostWidth - capsuleW) / 2.0, navMidY - CTGCapsuleHeight / 2.0, capsuleW, CTGCapsuleHeight);
    glass.layer.cornerRadius = CTGCapsuleHeight / 2.0;
    glass.frame = capsule;
    [host insertSubview:glass belowSubview:label];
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
