#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <math.h>

static const void *CTGGlassKey = &CTGGlassKey;

static BOOL CTGIsChatController(UIViewController *vc) {
    NSString *name = NSStringFromClass(vc.class).lowercaseString;
    return [name containsString:@"chat"] || [name containsString:@"msgcontent"] || [name containsString:@"message"] || [name containsString:@"session"];
}

static UILabel *CTGFindTitle(UIView *root) {
    UILabel *best = nil;
    CGFloat rootWidth = CGRectGetWidth(root.bounds);
    for (UIView *v in root.subviews) {
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)v;
            NSString *text = label.text ?: @"";
            CGRect f = [label convertRect:label.bounds toView:root];
            CGFloat centerDistance = fabs(CGRectGetMidX(f) - rootWidth / 2.0);
            BOOL top = f.origin.y >= -10.0 && CGRectGetMidY(f) < 180.0;
            BOOL plausible = text.length > 0 && label.alpha > .1 && !label.hidden && top && centerDistance < rootWidth * .30;
            if (plausible && (!best || f.origin.y < [best convertRect:best.bounds toView:root].origin.y || CGRectGetWidth(f) > CGRectGetWidth([best convertRect:best.bounds toView:root]))) best = label;
        }
        UILabel *child = CTGFindTitle(v);
        if (child) {
            CGRect f = [child convertRect:child.bounds toView:root];
            CGFloat centerDistance = fabs(CGRectGetMidX(f) - rootWidth / 2.0);
            if (f.origin.y >= -10.0 && CGRectGetMidY(f) < 180.0 && centerDistance < rootWidth * .30 && (!best || f.origin.y < [best convertRect:best.bounds toView:root].origin.y)) best = child;
        }
    }
    return best;
}

%hook UIViewController
- (void)viewDidLayoutSubviews {
    %orig;
    if (!CTGIsChatController(self) || !self.view.window) return;
    UIView *root = self.view;
    UILabel *label = CTGFindTitle(root);
    if (!label) return;

    CGRect old = [label convertRect:label.bounds toView:root];
    CGFloat side = 66.0;
    CGFloat maxWidth = MAX(80.0, CGRectGetWidth(root.bounds) - side * 2.0);
    CGFloat width = MIN(MAX(CGRectGetWidth(old), 80.0), maxWidth);
    CGRect titleFrame = old;
    titleFrame.size.width = width;
    titleFrame.origin.x = (CGRectGetWidth(root.bounds) - width) / 2.0;
    titleFrame.size.height = MAX(old.size.height, 22.0);
    titleFrame.origin.y = old.origin.y;
    label.frame = [root convertRect:titleFrame toView:label.superview];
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
    UIView *host = label.superview ?: root;
    CGRect tf = [root convertRect:titleFrame toView:host];
    CGFloat px = 16.0, py = 5.0;
    CGRect glassFrame = CGRectInset(tf, -px, -py);
    glassFrame.size.width = MIN(glassFrame.size.width, CGRectGetWidth(host.bounds) - 44.0);
    glassFrame.origin.x = (CGRectGetWidth(host.bounds) - glassFrame.size.width) / 2.0;
    glass.layer.cornerRadius = glassFrame.size.height / 2.0;
    glass.frame = glassFrame;
    [host insertSubview:glass belowSubview:label];
}
%end
