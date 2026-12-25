#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <math.h>

static const void *CTGGlassKey = &CTGGlassKey;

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

static void CTGApply(UIViewController *vc) {
    if (!CTGIsChatController(vc) || !vc.view.window) return;
    UIWindow *window = vc.view.window;
    UILabel *label = CTGFindTitle(vc);
    if (!label) return;

    UIView *host = label.superview ?: vc.view;
    CGRect old = [label convertRect:label.bounds toView:host];
    CGRect windowFrame = [label convertRect:label.bounds toView:window];
    CGFloat hostWidth = CGRectGetWidth(host.bounds);
    CGFloat side = 66.0;
    CGFloat maxWidth = MAX(80.0, hostWidth - side * 2.0);
    CGFloat width = MIN(MAX(CGRectGetWidth(old), 80.0), maxWidth);
    CGRect titleFrame = old;
    titleFrame.size.width = width;
    titleFrame.origin.x = (hostWidth - width) / 2.0;
    titleFrame.size.height = MAX(CGRectGetHeight(old), 22.0);
    label.frame = titleFrame;
    label.numberOfLines = 1;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontSizeToFitWidth = NO;
    label.clipsToBounds = YES;

    UIVisualEffectView *glass = objc_getAssociatedObject(label, CTGGlassKey);
    if (!glass) {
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
    }
    CGFloat px = 16.0, py = 5.0;
    CGRect glassFrame = CGRectInset(titleFrame, -px, -py);
    glassFrame.size.width = MIN(glassFrame.size.width, hostWidth - 44.0);
    glassFrame.origin.x = (hostWidth - glassFrame.size.width) / 2.0;
    glass.layer.cornerRadius = glassFrame.size.height / 2.0;
    glass.frame = glassFrame;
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
