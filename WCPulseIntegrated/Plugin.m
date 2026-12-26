#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static NSString *const kUnread = @"wcpulser.enableDetailedUnreadCount";
static NSString *const kTitleGlobal = @"wcpulser.titleCapsule.global";
static NSString *const kTitleChat = @"wcpulser.titleCapsule.chat";
static NSMutableDictionary<NSString *, NSValue *> *gOriginals;
static NSMutableSet<NSString *> *gHooked;
static BOOL gRegistered;

static BOOL Enabled(void) { return [NSUserDefaults.standardUserDefaults boolForKey:kUnread]; }
static Class WCClass(NSString *name) { return objc_getClass(name.UTF8String); }
static NSString *HookKey(Class cls, SEL sel) { return [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls), NSStringFromSelector(sel)]; }
static IMP Original(id self, SEL sel) {
    for (Class cls = object_getClass(self); cls; cls = class_getSuperclass(cls)) {
        IMP imp = [gOriginals[HookKey(cls, sel)] pointerValue];
        if (imp) return imp;
    }
    return NULL;
}
static void Hook(Class cls, SEL sel, IMP replacement, const char *types) {
    if (!cls || !sel) return;
    NSString *key = HookKey(cls, sel);
    if (!gHooked) gHooked = [NSMutableSet set];
    if ([gHooked containsObject:key]) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    // Do not hook an inherited selector again after an ancestor was hooked.
    // Otherwise the child's saved "original" may be the parent's replacement
    // and Original() will recurse forever on chat navigation transitions.
    for (Class parent = class_getSuperclass(cls); parent; parent = class_getSuperclass(parent)) {
        if ([gHooked containsObject:HookKey(parent, sel)]) return;
    }
    IMP prior = method_getImplementation(method);
    class_replaceMethod(cls, sel, replacement, types ?: method_getTypeEncoding(method));
    gOriginals[key] = [NSValue valueWithPointer:prior];
    [gHooked addObject:key];
}
static id ObjectIvar(id object, const char *name) {
    if (!object || !name) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
    if (!ivar) return nil;
    const char *type = ivar_getTypeEncoding(ivar);
    if (!type || type[0] != '@') return nil;
    __unsafe_unretained id value = object_getIvar(object, ivar);
    return value;
}
static uint32_t UInt32Ivar(id object, const char *name) {
    if (!object || !name) return 0;
    Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
    if (!ivar) return 0;
    const char *type = ivar_getTypeEncoding(ivar);
    if (!type || type[0] != 'I') return 0;
    return *(uint32_t *)((char *)(__bridge void *)object + ivar_getOffset(ivar));
}
static NSUInteger TrueUnreadCount(id cellData) {
    id session = ObjectIvar(cellData, "m_sessionInfo");
    uint32_t count = UInt32Ivar(session, "m_uUnReadCount");
    if (count) return count;
    Ivar ivar = class_getInstanceVariable(object_getClass(cellData), "m_lastUnReadCount");
    if (ivar && ivar_getTypeEncoding(ivar) && ivar_getTypeEncoding(ivar)[0] == 'q') {
        int64_t cached = *(int64_t *)((char *)(__bridge void *)cellData + ivar_getOffset(ivar));
        if (cached > 0) return (NSUInteger)cached;
    }
    return 0;
}
static NSString *ExpandedUnreadPrefix(NSString *text, NSUInteger count) {
    if (![text isKindOfClass:NSString.class] || !text.length || !count) return text;
    NSError *error = nil;
    NSRegularExpression *prefix = [NSRegularExpression regularExpressionWithPattern:@"^\\s*\\[[0-9+]+条\\]\\s*[:：]?\\s*" options:0 error:&error];
    if (error || !prefix) return text;
    NSTextCheckingResult *match = [prefix firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match) return text;
    NSString *tail = [text substringFromIndex:NSMaxRange(match.range)];
    return [NSString stringWithFormat:@"[%lu条]: %@", (unsigned long)count, tail];
}
static void ApplyDetailedUnread(id itemView) {
    if (!Enabled() || !itemView) return;
    id cellData = ObjectIvar(itemView, "m_cellData");
    if (![NSStringFromClass(object_getClass(cellData)) isEqualToString:@"MainFrameCellData"]) return;
    NSUInteger count = TrueUnreadCount(cellData);
    if (count < 1000) return;
    for (NSString *ivarName in @[@"m_greenLabel", @"m_messageLabel"]) {
        id candidate = ObjectIvar(itemView, ivarName.UTF8String);
        if (![candidate isKindOfClass:UILabel.class]) continue;
        UILabel *label = (UILabel *)candidate;
        NSString *updated = ExpandedUnreadPrefix(label.text ?: @"", count);
        if (updated.length && ![updated isEqualToString:label.text]) {
            label.text = updated;
            label.accessibilityValue = [NSString stringWithFormat:@"真实未读 %lu 条", (unsigned long)count];
        }
    }
}
static void ItemMessageUpdate(id self, SEL cmd) {
    IMP old = Original(self, cmd);
    if (old) ((void (*)(id, SEL))old)(self, cmd);
    ApplyDetailedUnread(self);
}
static void ItemDataUpdate(id self, SEL cmd, __unsafe_unretained id data) {
    IMP old = Original(self, cmd);
    if (old) ((void (*)(id, SEL, id))old)(self, cmd, data);
    ApplyDetailedUnread(self);
}
static void TitleInstallLayout(id self, SEL cmd);
static void TitleInstallAppear(id self, SEL cmd, BOOL animated);
static void InputInstallLayout(id self, SEL cmd);
static void NativePinnedNavLayout(id self, SEL cmd);
static void InstallInputForController(id self);
static void HookControllerOverrides(void) {
    int count = objc_getClassList(NULL, 0);
    if (count <= 0) return;
    Class *classes = (__unsafe_unretained Class *)calloc((size_t)count, sizeof(Class));
    if (!classes) return;
    count = objc_getClassList(classes, count);
    Class base = UIViewController.class;
    SEL layout = @selector(viewDidLayoutSubviews), will = @selector(viewWillAppear:), did = @selector(viewDidAppear:);
    for (int i=0; i<count; i++) {
        Class cls=classes[i]; if (!cls || cls==base || class_isMetaClass(cls)) continue;
        BOOL isVC=NO; for (Class p=class_getSuperclass(cls); p; p=class_getSuperclass(p)) if (p==base) { isVC=YES; break; }
        if (!isVC) continue;
        unsigned int n=0; Method *methods=class_copyMethodList(cls,&n);
        for (unsigned int j=0;j<n;j++) { SEL s=method_getName(methods[j]); if (s==layout) Hook(cls,s,(IMP)TitleInstallLayout,method_getTypeEncoding(methods[j])); else if (s==will||s==did) Hook(cls,s,(IMP)TitleInstallAppear,method_getTypeEncoding(methods[j])); }
        free(methods);
    }
    free(classes);
}
static void InstallUnreadHooks(void) {
    if (!gOriginals) gOriginals = [NSMutableDictionary dictionary];
    // Hook the base implementations and every loaded controller override so
    // global mode also runs on WeChat pages that implement their own layout.
    Hook(WCClass(@"UIViewController"), @selector(viewDidLayoutSubviews), (IMP)TitleInstallLayout, "v@:");
    Hook(WCClass(@"UIViewController"), @selector(viewWillAppear:), (IMP)TitleInstallAppear, "v@:B");
    Hook(WCClass(@"UIViewController"), @selector(viewDidAppear:), (IMP)TitleInstallAppear, "v@:B");
    HookControllerOverrides();
    Hook(WCClass(@"MMNewMsgContentNavBar"), @selector(layoutSubviews), (IMP)NativePinnedNavLayout, "v@:");
    Class cls = WCClass(@"MainFrameItemView");
    Hook(cls, NSSelectorFromString(@"updateMessageLabel"), (IMP)ItemMessageUpdate, "v@:");
    Hook(cls, NSSelectorFromString(@"updateWithCellData:"), (IMP)ItemDataUpdate, "v24@0:8@16");
    for (NSString *name in @[@"BaseMsgContentViewController", @"ChatViewController"]) {
        Class chat = WCClass(name); if (!chat) continue;
        Hook(chat, @selector(viewDidAppear:), (IMP)InputInstallLayout, "v@:B");
        Hook(chat, @selector(viewDidLayoutSubviews), (IMP)InputInstallLayout, "v@:");
    }
}

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

static const void *CTGOriginalTitleKey = &CTGOriginalTitleKey;
static const void *CTGOriginalTitleViewKey = &CTGOriginalTitleViewKey;
static const void *CTGHeaderKey = &CTGHeaderKey;
static const void *CTGApplyingKey = &CTGApplyingKey;
static const NSInteger CTGGlassTag = 0x43544732;

static BOOL CTGGlobalEnabled(void);
static BOOL CTGChatEnabled(void);
static void CTGCollectLabels(UIView *root, UINavigationBar *bar, NSMutableArray<UILabel *> *out);

// WCG-style dedicated title control: effect-backed capsule + native-styled text.
@interface CTGTitleHeader : UIControl
@property(nonatomic,strong) UIVisualEffectView *capsuleView;
@property(nonatomic,strong) UILabel *titleLabel;
@property(nonatomic,strong) UILabel *memberLabel;
@property(nonatomic,strong) UIImageView *muteImageView;
@property(nonatomic,strong) UIView *contentRow;
@property(nonatomic,assign) BOOL hasNativeAccessory;
- (void)setNativeContentView:(UIView *)view;
- (void)setMemberText:(NSString *)memberText muteImage:(UIImage *)muteImage;
@property(nonatomic,assign) CGFloat maximumWidth;
@property(nonatomic,assign) BOOL liquidCapsule;
@property(nonatomic,assign) BOOL systemPlatter;
- (void)setTitle:(NSString *)title sourceLabel:(UILabel *)source;
@end

@implementation CTGTitleHeader
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = NO;
        self.maximumWidth = 260.0;
        id effect = nil;
        Class cls = NSClassFromString(@"UIGlassEffect");
        if (cls) { effect = [[cls alloc] init]; @try { [effect setValue:@0 forKey:@"style"]; } @catch (__unused NSException *e) {} }
        if (![effect isKindOfClass:UIVisualEffect.class]) effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
        _capsuleView = [[UIVisualEffectView alloc] initWithEffect:effect];
        _capsuleView.tag = CTGGlassTag;
        _capsuleView.userInteractionEnabled = NO;
        _capsuleView.clipsToBounds = YES;
        _capsuleView.layer.borderWidth = 1.0;
        _capsuleView.layer.borderColor = [UIColor colorWithWhite:1 alpha:.38].CGColor;
        [self addSubview:_capsuleView];
        _contentRow = [UIView new];
        _contentRow.backgroundColor = UIColor.clearColor;
        _contentRow.userInteractionEnabled = NO;
        [self addSubview:_contentRow];
        _titleLabel = [UILabel new];
        _titleLabel.backgroundColor = UIColor.clearColor;
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.numberOfLines = 1;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.userInteractionEnabled = NO;
        [_contentRow addSubview:_titleLabel];
    }
    return self;
}
- (void)setTitle:(NSString *)title sourceLabel:(UILabel *)source {
    _titleLabel.text = title ?: @"";
    if (source) {
        _titleLabel.font = source.font;
        _titleLabel.textColor = source.textColor;
        _titleLabel.highlightedTextColor = source.highlightedTextColor;
        _titleLabel.shadowColor = source.shadowColor;
        _titleLabel.shadowOffset = source.shadowOffset;
        _titleLabel.adjustsFontSizeToFitWidth = source.adjustsFontSizeToFitWidth;
        _titleLabel.minimumScaleFactor = source.minimumScaleFactor;
        _titleLabel.baselineAdjustment = source.baselineAdjustment;
        _titleLabel.semanticContentAttribute = source.semanticContentAttribute;
    } else {
        _titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        _titleLabel.textColor = UIColor.labelColor;
    }
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}
- (UILabel *)ctg_cloneLabel:(UILabel *)source {
    UILabel *copy=[UILabel new];
    copy.text=source.text; copy.attributedText=source.attributedText;
    copy.font=source.font; copy.textColor=source.textColor;
    copy.highlightedTextColor=source.highlightedTextColor; copy.shadowColor=source.shadowColor;
    copy.shadowOffset=source.shadowOffset; copy.textAlignment=source.textAlignment;
    copy.lineBreakMode=NSLineBreakByTruncatingTail; copy.numberOfLines=1;
    copy.adjustsFontSizeToFitWidth=source.adjustsFontSizeToFitWidth;
    copy.minimumScaleFactor=source.minimumScaleFactor; copy.baselineAdjustment=source.baselineAdjustment;
    copy.semanticContentAttribute=source.semanticContentAttribute;
    copy.backgroundColor=UIColor.clearColor; copy.userInteractionEnabled=NO;
    return copy;
}
- (void)setNativeContentView:(UIView *)view {
    if (!view) return;
    UILabel *title=nil,*member=nil; UIImageView *icon=nil;
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:UILabel.class]) { if (!title) title=(UILabel *)child; else member=(UILabel *)child; }
        if ([child isKindOfClass:UIView.class] && ![child isKindOfClass:UILabel.class]) {
            for (UIView *part in child.subviews) {
                if ([part isKindOfClass:UILabel.class] && !member) member=(UILabel *)part;
                if ([part isKindOfClass:UIImageView.class] && ((UIImageView *)part).image) icon=(UIImageView *)part;
            }
        }
    }
    if (title) {
        UILabel *clone=[self ctg_cloneLabel:title]; [_titleLabel removeFromSuperview];
        _titleLabel=clone; [_contentRow addSubview:clone];
    }
    [_memberLabel removeFromSuperview]; _memberLabel=nil;
    [_muteImageView removeFromSuperview]; _muteImageView=nil;
    if (member) { _memberLabel=[self ctg_cloneLabel:member]; [_contentRow addSubview:_memberLabel]; }
    if (icon) { _muteImageView=[UIImageView new]; _muteImageView.image=icon.image; _muteImageView.contentMode=icon.contentMode; _muteImageView.tintColor=icon.tintColor; _muteImageView.userInteractionEnabled=NO; [_contentRow addSubview:_muteImageView]; }
    self.hasNativeAccessory=(member!=nil || icon!=nil);
    [self invalidateIntrinsicContentSize]; [self setNeedsLayout];
}
- (void)setMemberText:(NSString *)memberText muteImage:(UIImage *)muteImage {
    if (!_memberLabel) { _memberLabel=[UILabel new]; _memberLabel.font=[UIFont systemFontOfSize:12]; _memberLabel.textColor=_titleLabel.textColor; _memberLabel.userInteractionEnabled=NO; [_contentRow addSubview:_memberLabel]; }
    _memberLabel.text=memberText;
    if (!_muteImageView) { _muteImageView=[UIImageView new]; _muteImageView.contentMode=UIViewContentModeScaleAspectFit; _muteImageView.userInteractionEnabled=NO; [_contentRow addSubview:_muteImageView]; }
    _muteImageView.image=muteImage; self.hasNativeAccessory=(memberText.length>0 || muteImage!=nil); [self invalidateIntrinsicContentSize]; [self setNeedsLayout];
}
- (CGSize)intrinsicContentSize {

    CGFloat w=ceil([_titleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX,28)].width)+32.0;
    if (_memberLabel.text.length) w+=ceil([_memberLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX,24)].width)+4;
    if (_muteImageView.image) w+=18;
    return CGSizeMake(MIN(MAX(84.0,w),self.maximumWidth),44.0);
}
- (CGSize)sizeThatFits:(CGSize)size { CGSize s=[self intrinsicContentSize]; if(size.width>0)s.width=MIN(s.width,size.width); return s; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = 44.0;
    CGFloat w = MIN(CGRectGetWidth(self.bounds), self.maximumWidth);
    CGFloat y = floor((CGRectGetHeight(self.bounds)-h)/2.0);
    CGRect capsule = CGRectMake(floor((CGRectGetWidth(self.bounds)-w)/2.0), y, w, h);
    _capsuleView.frame = capsule;
    _capsuleView.layer.cornerRadius = h/2.0;
    _capsuleView.contentView.layer.cornerRadius = h/2.0;
    _capsuleView.contentView.clipsToBounds = YES;
    _contentRow.frame = capsule;
    CGFloat pad=12.0, x=pad;
    {
        CGFloat mw=_memberLabel.text.length?ceil([_memberLabel sizeThatFits:CGSizeMake(w,h)].width):0;
        CGFloat iw=_muteImageView.image?14:0;
        CGFloat gaps=(mw>0?4:0)+(iw>0?4:0);
        CGFloat titleW=MAX(0,w-2*pad-mw-iw-gaps);
        _titleLabel.hidden=NO; _titleLabel.frame=CGRectMake(x,0,titleW,h);
        if (titleW>0) {
            CAGradientLayer *fade=(CAGradientLayer *)_titleLabel.layer.mask;
            if (![fade isKindOfClass:CAGradientLayer.class]) { fade=[CAGradientLayer layer]; _titleLabel.layer.mask=fade; }
            fade.frame=_titleLabel.bounds; fade.startPoint=CGPointMake(0,0.5); fade.endPoint=CGPointMake(1,0.5);
            fade.colors=@[(id)UIColor.blackColor.CGColor,(id)UIColor.blackColor.CGColor,(id)[UIColor colorWithWhite:0 alpha:0].CGColor];
            fade.locations=@[@0.0,@0.84,@1.0];
        } else { _titleLabel.layer.mask=nil; }
        x+=titleW;
        _memberLabel.hidden=(mw<=0); if(mw>0){_memberLabel.frame=CGRectMake(x+4,0,mw,h);x+=mw+4;}
        _muteImageView.hidden=(iw<=0); if(iw>0)_muteImageView.frame=CGRectMake(x+4,(h-iw)/2,iw,iw);
    }
    _capsuleView.layer.shadowColor = UIColor.whiteColor.CGColor;
    _capsuleView.layer.shadowOpacity = .16;
    _capsuleView.layer.shadowRadius = 3.0;
    _capsuleView.layer.shadowOffset = CGSizeZero;
    _capsuleView.layer.masksToBounds = NO;
}
@end

static BOOL CTGGlobalEnabled(void) { return [NSUserDefaults.standardUserDefaults boolForKey:kTitleGlobal]; }
static BOOL CTGChatEnabled(void) { return [NSUserDefaults.standardUserDefaults boolForKey:kTitleChat]; }
static BOOL CTGIsChat(UIViewController *vc) {
    NSString *n = NSStringFromClass(vc.class).lowercaseString;
    return [n containsString:@"basemsgcontent"] || [n containsString:@"chat"] || [n containsString:@"msgcontent"] || [n containsString:@"session"];
}
static BOOL CTGIsHome(UIViewController *vc) {
    // Limit the exclusion to WeChat's exact home controller. A broad
    // "mainframe" match also catches unrelated pages and suppresses global mode.
    return [NSStringFromClass(vc.class) isEqualToString:@"NewMainFrameViewController"];
}
static void CTGCollectLabels(UIView *root, UINavigationBar *bar, NSMutableArray<UILabel *> *out) {
    for (UIView *v in root.subviews) {
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *l=(UILabel *)v;
            if (!l.hidden && l.alpha>.1 && l.text.length) [out addObject:l];
        }
        CTGCollectLabels(v,bar,out);
    }
}
static UILabel *CTGFindNavLabel(UINavigationBar *bar) {
    NSMutableArray<UILabel *> *labels=[NSMutableArray array];
    CTGCollectLabels(bar,bar,labels);
    CGFloat mid=CGRectGetMidX(bar.bounds), bestScore=CGFLOAT_MAX;
    UILabel *best=nil;
    for (UILabel *l in labels) {
        CGRect f=[l convertRect:l.bounds toView:bar];
        if (CGRectIsEmpty(f) || CGRectGetMidY(f)<0 || CGRectGetMidY(f)>CGRectGetHeight(bar.bounds)) continue;
        CGFloat dx=fabs(CGRectGetMidX(f)-mid);
        if (dx>CGRectGetWidth(bar.bounds)*.42) continue;
        // Prefer centered, visible labels with substantial text width; avoid
        // one-character badges by weighting label width without reading text.
        CGFloat score=dx + MAX(0.0, 90.0-CGRectGetWidth(f))*0.18;
        if (!best || score<bestScore) { best=l; bestScore=score; }
    }
    return best;
}
static void CTGRestore(UIViewController *vc) {
    UINavigationItem *item=vc.navigationItem;
    UIView *orig=objc_getAssociatedObject(vc,CTGOriginalTitleViewKey);
    NSString *title=objc_getAssociatedObject(vc,CTGOriginalTitleKey);
    if (item.titleView && [item.titleView isKindOfClass:CTGTitleHeader.class]) item.titleView=orig;
    if (title && !item.titleView) item.title=title;
    objc_setAssociatedObject(vc,CTGHeaderKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL CTGSupportsIOS26(void) {
    return NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26;
}
static void CTGApply(UIViewController *vc) {
    if (!vc || objc_getAssociatedObject(vc, CTGApplyingKey)) return;
    if (!vc.isViewLoaded || !vc.view.window || !vc.navigationController) return;
    objc_setAssociatedObject(vc, CTGApplyingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!CTGSupportsIOS26()) { CTGRestore(vc); objc_setAssociatedObject(vc, CTGApplyingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); return; }
    BOOL global=CTGGlobalEnabled(), chat=CTGIsChat(vc);
    BOOL enabled = chat ? CTGChatEnabled() : (global && !CTGIsHome(vc));
    if (!enabled) { CTGRestore(vc); objc_setAssociatedObject(vc, CTGApplyingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); return; }
    UINavigationItem *item=vc.navigationItem;
    CTGTitleHeader *header=objc_getAssociatedObject(vc,CTGHeaderKey);
    UIView *liveTitleView=item.titleView;
    // WeChat may construct MMTitleView after viewWillAppear. Capture it on the
    // first layout where it exists, before replacing it with our header.
    if (liveTitleView && liveTitleView != header && ![liveTitleView isKindOfClass:CTGTitleHeader.class]) {
        objc_setAssociatedObject(vc,CTGOriginalTitleViewKey,liveTitleView,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!objc_getAssociatedObject(vc,CTGOriginalTitleKey))
            objc_setAssociatedObject(vc,CTGOriginalTitleKey,item.title ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    UIView *capturedTitleView=objc_getAssociatedObject(vc,CTGOriginalTitleViewKey);
    // For chat pages, wait until WeChat has installed MMTitleView. Installing
    // earlier would replace an empty title slot and lose the native count/icon.
    if (chat && !capturedTitleView &&
        ![NSStringFromClass(liveTitleView.class) isEqualToString:@"MMTitleView"]) {
        objc_setAssociatedObject(vc, CTGApplyingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!header) {
        if (!objc_getAssociatedObject(vc,CTGOriginalTitleKey))
            objc_setAssociatedObject(vc,CTGOriginalTitleKey,item.title ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
        UIView *originalTitleView=capturedTitleView ?: item.titleView;
        if (originalTitleView && originalTitleView != header && ![originalTitleView isKindOfClass:CTGTitleHeader.class])
            objc_setAssociatedObject(vc,CTGOriginalTitleViewKey,originalTitleView,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UILabel *native=nil;
        if ([originalTitleView isKindOfClass:UILabel.class]) native=(UILabel *)originalTitleView;
        else if (originalTitleView && ![originalTitleView isKindOfClass:CTGTitleHeader.class]) {
            NSMutableArray<UILabel *> *titleLabels=[NSMutableArray array];
            CTGCollectLabels(originalTitleView,vc.navigationController.navigationBar,titleLabels);
            if (titleLabels.count) native=titleLabels.firstObject;
        }
        // WCCustomNavigationBar also contains a centered app-name label (e.g.
        // “微信”). Never promote that unrelated label to a chat title.
        if (!native && !chat) native=CTGFindNavLabel(vc.navigationController.navigationBar);
        NSString *text=item.title.length ? item.title : (native.text.length ? native.text : (originalTitleView.accessibilityLabel ?: @""));
        header=[[CTGTitleHeader alloc] initWithFrame:CGRectMake(0,0,96,44)];
        header.maximumWidth=MAX(96, CGRectGetWidth(vc.view.bounds)-132.0);
            [header setTitle:text sourceLabel:native];
        if (originalTitleView && ![originalTitleView isKindOfClass:CTGTitleHeader.class]) {
            [header setNativeContentView:originalTitleView];
        }
        objc_setAssociatedObject(vc,CTGHeaderKey,header,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        UILabel *native=nil;
        UIView *originalTitleView=objc_getAssociatedObject(vc,CTGOriginalTitleViewKey);
        if ([originalTitleView isKindOfClass:UILabel.class]) native=(UILabel *)originalTitleView;
        else if (originalTitleView && ![originalTitleView isKindOfClass:CTGTitleHeader.class]) {
            NSMutableArray<UILabel *> *titleLabels=[NSMutableArray array];
            CTGCollectLabels(originalTitleView,vc.navigationController.navigationBar,titleLabels);
            if (titleLabels.count) native=titleLabels.firstObject;
        }
        if (!native && !chat) native=CTGFindNavLabel(vc.navigationController.navigationBar);
        NSString *text=item.title.length ? item.title : (native.text.length ? native.text : @"");
        if (originalTitleView && ![originalTitleView isKindOfClass:CTGTitleHeader.class]) {
            // Snapshot the current native children before assigning anything back
            // to UINavigationItem. The source remains untouched and un-reparented.
            [header setNativeContentView:originalTitleView];
        }
        if (text.length && ![text isEqualToString:header.titleLabel.text] && !header.hasNativeAccessory) [header setTitle:text sourceLabel:native];
    }
    header.maximumWidth=MAX(96,CGRectGetWidth(vc.view.bounds)-132.0);
    [header invalidateIntrinsicContentSize];
    CGSize wanted=[header sizeThatFits:CGSizeMake(header.maximumWidth, 44.0)];
    // UINavigationBar may keep the size supplied at first assignment; update
    // the titleView's explicit bounds before and after its own bar layout.
    CGRect targetFrame=CGRectMake(0, 0, ceil(wanted.width), 44.0);
    if (!CGRectEqualToRect(header.frame,targetFrame)) header.frame=targetFrame;
    if (item.titleView != header) item.titleView=header;
    // Do not schedule another bar layout from viewDidLayoutSubviews: that
    // feedback loop was causing the repeated transition/overlap seen in logs.
    [header setNeedsLayout];
    [header layoutIfNeeded];
    objc_setAssociatedObject(vc, CTGApplyingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}


static NSString *WCPulseHookGuardKey(id self, SEL cmd) {
    return [NSString stringWithFormat:@"WCPulse/%p/%p", self, cmd];
}
static BOOL WCPulseEnterHook(id self, SEL cmd) {
    NSMutableSet *active = NSThread.currentThread.threadDictionary[@"WCPulse.activeHooks"];
    if (!active) {
        active = [NSMutableSet set];
        NSThread.currentThread.threadDictionary[@"WCPulse.activeHooks"] = active;
    }
    NSString *key = WCPulseHookGuardKey(self, cmd);
    if ([active containsObject:key]) return NO;
    [active addObject:key];
    return YES;
}
static void WCPulseLeaveHook(id self, SEL cmd) {
    NSMutableSet *active = NSThread.currentThread.threadDictionary[@"WCPulse.activeHooks"];
    [active removeObject:WCPulseHookGuardKey(self, cmd)];
}
static void TitleInstallLayout(id self, SEL cmd) {
    if (!WCPulseEnterHook(self, cmd)) return;
    @try {
        IMP old = Original(self, cmd);
        if (old) ((void (*)(id, SEL))old)(self, cmd);
        CTGApply((UIViewController *)self);
    } @finally {
        WCPulseLeaveHook(self, cmd);
    }
}
static void TitleInstallAppear(id self, SEL cmd, BOOL animated) {
    if (!WCPulseEnterHook(self, cmd)) return;
    @try {
        IMP old = Original(self, cmd);
        if (old) ((void (*)(id, SEL, BOOL))old)(self, cmd, animated);
        CTGApply((UIViewController *)self);
    } @finally {
        WCPulseLeaveHook(self, cmd);
    }
}

static const void *kInputTargetKey = &kInputTargetKey;
static const void *kInputRightGestureKey = &kInputRightGestureKey;
static const void *kInputLeftGestureKey = &kInputLeftGestureKey;
static NSString *const kInputEnabled = @"wcpulser.inputQuickActions.enabled";
static NSString *const kInputRight = @"wcpulser.inputQuickActions.right";
static NSString *const kInputLeft = @"wcpulser.inputQuickActions.left";
static NSString *const kInputVibration = @"wcpulser.inputQuickActions.vibration";
static NSString *const kInputToast = @"wcpulser.inputQuickActions.toast";
static NSString *InputActionName(NSInteger action) {
    NSArray *names = @[@"无", @"复制", @"粘贴", @"清除", @"复制并清除", @"发送", @"粘贴并发送"];
    return action >= 0 && action < (NSInteger)names.count ? names[action] : @"无";
}
static NSString *InputText(UIView *input) {
    if ([input isKindOfClass:UITextView.class]) return ((UITextView *)input).text ?: @"";
    if ([input isKindOfClass:UITextField.class]) return ((UITextField *)input).text ?: @"";
    SEL sel = NSSelectorFromString(@"text");
    if ([input respondsToSelector:sel]) { @try { id value = ((id (*)(id,SEL))objc_msgSend)(input,sel); if ([value isKindOfClass:NSString.class]) return value; } @catch (__unused NSException *e) {} }
    return @"";
}
static void SetInputText(UIView *input, NSString *text) {
    text = text ?: @"";
    if ([input isKindOfClass:UITextView.class]) { ((UITextView *)input).text = text; return; }
    if ([input isKindOfClass:UITextField.class]) { ((UITextField *)input).text = text; return; }
    SEL sel = NSSelectorFromString(@"setText:");
    if ([input respondsToSelector:sel]) @try { ((void (*)(id,SEL,id))objc_msgSend)(input,sel,text); } @catch (__unused NSException *e) {}
}
static void InputToast(UIViewController *vc, NSString *text) {
    if (!vc || ![NSUserDefaults.standardUserDefaults boolForKey:kInputToast]) return;
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero]; label.text = text; label.textColor = UIColor.whiteColor; label.backgroundColor = [UIColor colorWithWhite:0 alpha:.72]; label.textAlignment = NSTextAlignmentCenter; label.font = [UIFont systemFontOfSize:14]; label.layer.cornerRadius = 8; label.layer.masksToBounds = YES; [label sizeToFit]; label.frame = CGRectInset(label.frame,-18,-10); label.center = CGPointMake(CGRectGetMidX(vc.view.bounds), CGRectGetHeight(vc.view.bounds)*.72); [vc.view addSubview:label]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [label removeFromSuperview]; });
}
static void InputFeedback(void) {
    NSInteger strength = [NSUserDefaults.standardUserDefaults integerForKey:kInputVibration];
    if (strength <= 0) return;
    UIImpactFeedbackStyle style = strength == 1 ? UIImpactFeedbackStyleLight : (strength == 2 ? UIImpactFeedbackStyleMedium : UIImpactFeedbackStyleHeavy);
    UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:style]; [generator prepare]; [generator impactOccurred];
}
static void InputSend(UIViewController *vc, NSString *text) {
    if (!text.length) return;
    id candidate = vc;
    for (NSUInteger i=0; i<8 && candidate; i++) {
        SEL tool = NSSelectorFromString(@"SendTextMessageToolView:");
        if ([candidate respondsToSelector:tool]) @try { ((void (*)(id,SEL,id))objc_msgSend)(candidate,tool,text); return; } @catch (__unused NSException *e) {}
        SEL send = NSSelectorFromString(@"SendTextMessage:");
        if ([candidate respondsToSelector:send]) @try { ((void (*)(id,SEL,id))objc_msgSend)(candidate,send,text); return; } @catch (__unused NSException *e) {}
        id parent = [candidate respondsToSelector:@selector(parentViewController)] ? [candidate parentViewController] : nil; if (parent == candidate) break; candidate = parent;
    }
    InputToast(vc, @"暂时无法发送");
}
static UIView *FindInputView(UIView *root) {
    if ([root isKindOfClass:UITextView.class] || [root isKindOfClass:UITextField.class]) return root;
    NSString *name = NSStringFromClass(root.class).lowercaseString;
    if (([name containsString:@"textview"] || [name containsString:@"textfield"] || [name containsString:@"growingtext"] || [name containsString:@"chatinput"]) && [root respondsToSelector:NSSelectorFromString(@"setText:")]) return root;
    for (UIView *child in root.subviews) { UIView *found = FindInputView(child); if (found) return found; }
    return nil;
}
static UIView *FindClassView(UIView *root, NSString *needle) {
    if ([NSStringFromClass(root.class) containsString:needle]) return root;
    for (UIView *child in root.subviews) { UIView *found = FindClassView(child,needle); if (found) return found; }
    return nil;
}
@interface WCPulseInputGestureTarget : NSObject
@property(nonatomic,weak) UIViewController *controller;
@property(nonatomic,weak) UIView *input;
- (void)swipe:(UISwipeGestureRecognizer *)gesture;
@end
@implementation WCPulseInputGestureTarget
- (void)swipe:(UISwipeGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateEnded || !self.controller || !self.input) return;
    BOOL right = (gesture.direction & UISwipeGestureRecognizerDirectionRight) != 0;
    NSInteger action = [NSUserDefaults.standardUserDefaults integerForKey:right ? kInputRight : kInputLeft];
    if (action == 0) return;
    NSString *text = InputText(self.input); UIPasteboard *board = UIPasteboard.generalPasteboard;
    switch (action) {
        case 1: board.string = text; InputToast(self.controller,@"已复制"); break;
        case 2: if (board.string.length) SetInputText(self.input,[text stringByAppendingString:board.string]); else InputToast(self.controller,@"剪贴板为空"); break;
        case 3: SetInputText(self.input,@""); InputToast(self.controller,@"已清除"); break;
        case 4: board.string = text; SetInputText(self.input,@""); InputToast(self.controller,@"已复制并清除"); break;
        case 5: InputSend(self.controller,text); break;
        case 6: if (board.string.length) { SetInputText(self.input,[text stringByAppendingString:board.string]); dispatch_async(dispatch_get_main_queue(), ^{ InputSend(self.controller,InputText(self.input)); }); } else InputToast(self.controller,@"剪贴板为空"); break;
        default: break;
    }
    InputFeedback();
}
@end
static void InstallInputQuickActions(UIViewController *vc) {
    if (!vc || !vc.isViewLoaded || ![NSUserDefaults.standardUserDefaults boolForKey:kInputEnabled]) return;
    UIView *container = FindClassView(vc.view, @"MMInputToolView"); if (!container) return;
    UIView *input = FindInputView(container); if (!input) return;
    WCPulseInputGestureTarget *target = objc_getAssociatedObject(input,kInputTargetKey);
    if (!target) { target = [WCPulseInputGestureTarget new]; objc_setAssociatedObject(input,kInputTargetKey,target,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    target.controller = vc; target.input = input;
    if (!objc_getAssociatedObject(input,kInputRightGestureKey)) { UISwipeGestureRecognizer *gesture = [[UISwipeGestureRecognizer alloc] initWithTarget:target action:@selector(swipe:)]; gesture.direction = UISwipeGestureRecognizerDirectionRight; gesture.cancelsTouchesInView = NO; [input addGestureRecognizer:gesture]; objc_setAssociatedObject(input,kInputRightGestureKey,gesture,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (!objc_getAssociatedObject(input,kInputLeftGestureKey)) { UISwipeGestureRecognizer *gesture = [[UISwipeGestureRecognizer alloc] initWithTarget:target action:@selector(swipe:)]; gesture.direction = UISwipeGestureRecognizerDirectionLeft; gesture.cancelsTouchesInView = NO; [input addGestureRecognizer:gesture]; objc_setAssociatedObject(input,kInputLeftGestureKey,gesture,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static void InstallInputForController(id self) { InstallInputQuickActions((UIViewController *)self); }

// Temporary diagnostics only. No chat text, image pixels, or message models.
static NSString *WCPinColor(UIColor *color, UITraitCollection *traits) {
    if (!color) return @"nil";
    UIColor *resolved = [color resolvedColorWithTraitCollection:traits];
    CGFloat r=0,g=0,b=0,a=0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) return [NSString stringWithFormat:@"%.3f,%.3f,%.3f,%.3f",r,g,b,a];
    return @"non-RGB";
}
static void WCPinLayers(CALayer *layer, NSMutableString *out, NSUInteger depth) {
    if (depth>2) return;
    UIColor *color=layer.backgroundColor ? [UIColor colorWithCGColor:layer.backgroundColor] : nil;
    [out appendFormat:@" layer depth=%lu class=%@ frame=%@ bg=%@ opaque=%d hidden=%d opacity=%.2f radius=%.2f masks=%d contentsClass=%@ delegateClass=%@\n",(unsigned long)depth,NSStringFromClass(layer.class),NSStringFromCGRect(layer.frame),WCPinColor(color,UITraitCollection.currentTraitCollection),layer.opaque,layer.hidden,layer.opacity,layer.cornerRadius,layer.masksToBounds,layer.contents ? NSStringFromClass([layer.contents class]) : @"nil",layer.delegate ? NSStringFromClass([layer.delegate class]) : @"nil"];
    NSUInteger count=0;
    for (CALayer *sub in layer.sublayers) { if (++count>30) break; WCPinLayers(sub,out,depth+1); }
}
static NSString *WCPinSnapshot(UIView *nav) {
    UIViewController *vc=nil;
    for (UIResponder *r=nav;r;r=r.nextResponder) if ([r isKindOfClass:UIViewController.class]) { vc=(UIViewController *)r; break; }
    UIView *root=vc.isViewLoaded ? vc.view : nav;
    NSMutableString *out=[NSMutableString stringWithFormat:@"WCPulse pin inspection ctg040\nPrivacy: class/frame/colors/layer structure only; no text or image content.\niOS=%@ controller=%@ glassAvailable=%d root=%@ nav=%@\n",UIDevice.currentDevice.systemVersion,NSStringFromClass(vc.class),NSClassFromString(@"UIGlassEffect")!=Nil,NSStringFromCGRect(root.bounds),NSStringFromCGRect([nav convertRect:nav.bounds toView:root])];
    NSMutableArray<UIView *> *views=[NSMutableArray arrayWithObject:root];
    NSMutableArray<NSNumber *> *parents=[NSMutableArray arrayWithObject:@(-1)];
    BOOL truncated=NO;
    for (NSUInteger i=0;i<views.count && i<1600;i++) {
        UIView *v=views[i];
        CGRect f=[v convertRect:v.bounds toView:root];
        [out appendFormat:@"view=%lu parent=%@ class=%@ rect=%@ hidden=%d alpha=%.2f opaque=%d bg=%@ clips=%d subviews=%lu\n",(unsigned long)i,parents[i],NSStringFromClass(v.class),NSStringFromCGRect(f),v.hidden,v.alpha,v.opaque,WCPinColor(v.backgroundColor,v.traitCollection),v.clipsToBounds,(unsigned long)v.subviews.count];
        // Detailed layers only in the upper half or the exact native pin nav.
        if (v==nav || (CGRectGetMaxY(f)>0 && CGRectGetMinY(f)<root.bounds.size.height*0.55)) {
            WCPinLayers(v.layer,out,0);
            if ([v isKindOfClass:UIButton.class]) {
                UIButton *b=(UIButton *)v;
                [out appendFormat:@" button normalBG=%d selectedBG=%d highlightedBG=%d hasConfiguration=%d\n",[b backgroundImageForState:UIControlStateNormal]!=nil,[b backgroundImageForState:UIControlStateSelected]!=nil,[b backgroundImageForState:UIControlStateHighlighted]!=nil,b.configuration!=nil];
            }
            if ([v isKindOfClass:UIVisualEffectView.class]) [out appendFormat:@" effectClass=%@\n",NSStringFromClass(((UIVisualEffectView *)v).effect.class)];
        }
        for (UIView *child in v.subviews) {
            if (views.count>=1600) { truncated=YES; break; }
            [views addObject:child]; [parents addObject:@(i)];
        }
    }
    [out appendFormat:@"end count=%lu truncated=%d\n",(unsigned long)views.count,truncated];
    return out;
}
@interface WCPinInspector : NSObject <UIGestureRecognizerDelegate>
- (void)inspect:(UILongPressGestureRecognizer *)gesture;
@end
@implementation WCPinInspector
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b { (void)a; (void)b; return YES; }
- (void)inspect:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state!=UIGestureRecognizerStateBegan) return;
    UIView *nav=gesture.view;
    UIViewController *vc=nil;
    for (UIResponder *r=nav;r;r=r.nextResponder) if ([r isKindOfClass:UIViewController.class]) { vc=(UIViewController *)r; break; }
    if (!vc || vc.presentedViewController) return;
    NSString *report=WCPinSnapshot(nav);
    NSString *filename=[NSString stringWithFormat:@"WCPulse-pin-%@.txt",NSUUID.UUID.UUIDString];
    NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:filename]];
    NSError *error=nil;
    if (![report writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:&error]) return;
    UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    share.popoverPresentationController.sourceView=nav;
    share.popoverPresentationController.sourceRect=CGRectMake(nav.bounds.size.width*0.5,nav.bounds.size.height-1,1,1);
    [vc presentViewController:share animated:YES completion:nil];
}
@end
static const void *WCPinInspectorKey=&WCPinInspectorKey;
static void NativePinnedNavLayout(id self, SEL cmd) {
    IMP old=Original(self,cmd);
    if (old) ((void (*)(id,SEL))old)(self,cmd);
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion<26) return;
    UIView *nav=(UIView *)self;
    if (objc_getAssociatedObject(nav,WCPinInspectorKey)) return;
    WCPinInspector *target=[WCPinInspector new];
    UILongPressGestureRecognizer *press=[[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(inspect:)];
    press.minimumPressDuration=1.5; press.cancelsTouchesInView=NO; press.delegate=target;
    [nav addGestureRecognizer:press];
    objc_setAssociatedObject(nav,WCPinInspectorKey,target,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void InputInstallLayout(id self, SEL cmd) {
    if (!WCPulseEnterHook(self, cmd)) return;
    @try {
        IMP old = Original(self, cmd);
        if (old) ((void (*)(id, SEL))old)(self, cmd);
        InstallInputForController(self);
        CTGApply((UIViewController *)self);
    } @finally {
        WCPulseLeaveHook(self, cmd);
    }
}
@interface WCPulseInputQuickActionsViewController : UITableViewController @end
@implementation WCPulseInputQuickActionsViewController
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"输入栏快捷操作"; self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if ([d objectForKey:kInputEnabled] == nil) [d setBool:NO forKey:kInputEnabled];
    if ([d objectForKey:kInputRight] == nil) [d setInteger:0 forKey:kInputRight];
    if ([d objectForKey:kInputLeft] == nil) [d setInteger:0 forKey:kInputLeft];
    if ([d objectForKey:kInputVibration] == nil) [d setInteger:0 forKey:kInputVibration];
    if ([d objectForKey:kInputToast] == nil) [d setBool:NO forKey:kInputToast];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { (void)tableView; return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { (void)tableView; return section == 0 ? 3 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { (void)tableView; return section == 0 ? @"输入栏设置" : (section == 1 ? @"操作震动反馈" : @"Toast 提示"); }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"WCPulseInputQuick"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"WCPulseInputQuick"];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults; cell.accessoryView = nil; cell.accessoryType = UITableViewCellAccessoryNone; cell.detailTextLabel.text = nil;
    if (path.section == 0 && path.row == 0) { cell.textLabel.text = @"输入栏快捷操作"; UISwitch *sw = [UISwitch new]; sw.on = [d boolForKey:kInputEnabled]; [sw addTarget:self action:@selector(toggleEnabled:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = sw; }
    else if (path.section == 0) { BOOL right = path.row == 1; cell.textLabel.text = right ? @"↳ 右滑效果" : @"↳ 左滑效果"; cell.detailTextLabel.text = InputActionName([d integerForKey:right ? kInputRight : kInputLeft]); cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; }
    else if (path.section == 1) { cell.textLabel.text = @"↳ 操作震动反馈"; UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"无",@"弱",@"中",@"强"]]; seg.selectedSegmentIndex = MAX(0,MIN(3,[d integerForKey:kInputVibration])); [seg addTarget:self action:@selector(changeVibration:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = seg; }
    else { cell.textLabel.text = @"↳ Toast 提示"; UISwitch *sw = [UISwitch new]; sw.on = [d boolForKey:kInputToast]; [sw addTarget:self action:@selector(toggleToast:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = sw; }
    return cell;
}
- (void)toggleEnabled:(UISwitch *)sender { [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:kInputEnabled]; }
- (void)changeVibration:(UISegmentedControl *)sender { [NSUserDefaults.standardUserDefaults setInteger:sender.selectedSegmentIndex forKey:kInputVibration]; }
- (void)toggleToast:(UISwitch *)sender { [NSUserDefaults.standardUserDefaults setBool:sender.on forKey:kInputToast]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (path.section != 0 || path.row == 0) return;
    BOOL right = path.row == 1; NSString *key = right ? kInputRight : kInputLeft; UIAlertController *sheet = [UIAlertController alertControllerWithTitle:right ? @"选择右滑效果" : @"选择左滑效果" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger i=0; i<=6; i++) { NSInteger action=i; [sheet addAction:[UIAlertAction actionWithTitle:InputActionName(i) style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a){ [NSUserDefaults.standardUserDefaults setInteger:action forKey:key]; [self.tableView reloadData]; }]]; }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]]; [self presentViewController:sheet animated:YES completion:nil];
}
@end

@interface WCPulseReplicaSettingsController : UITableViewController @end
@implementation WCPulseReplicaSettingsController
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"内容增强"; self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor; self.tableView.rowHeight = 58; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { (void)tableView; return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { (void)tableView; (void)section; return 4; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"WCPulseContentEnhance"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"WCPulseContentEnhance"];
    if (path.row == 0) { cell.textLabel.text = @"显示详细未读数量"; cell.detailTextLabel.text = @"999+ 显示真实未读条数"; UISwitch *toggle = [UISwitch new]; toggle.on = Enabled(); [toggle addTarget:self action:@selector(toggleUnread:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle; }
    else if (path.row == 1) { cell.textLabel.text = @"输入栏快捷操作"; cell.detailTextLabel.text = @"左右滑动输入栏执行快捷动作"; cell.accessoryView = nil; cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; }
    else { BOOL global = path.row == 2; cell.textLabel.text = global ? @"全局标题胶囊" : @"聊天标题胶囊"; cell.detailTextLabel.text = @"仅 iOS 26+ 系统生效"; UISwitch *toggle = [UISwitch new]; toggle.on = [NSUserDefaults.standardUserDefaults boolForKey:global ? kTitleGlobal : kTitleChat]; toggle.tag = global ? 0 : 1; [toggle addTarget:self action:@selector(toggleTitleCapsule:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle; }
    return cell;
}
- (void)toggleUnread:(UISwitch *)sender { [NSUserDefaults.standardUserDefaults setBool:sender.isOn forKey:kUnread]; }
- (void)toggleTitleCapsule:(UISwitch *)sender { [NSUserDefaults.standardUserDefaults setBool:sender.isOn forKey:sender.tag == 0 ? kTitleGlobal : kTitleChat]; for (UIWindow *window in UIApplication.sharedApplication.windows) { NSMutableArray<UIViewController *> *pending = [NSMutableArray array]; if (window.rootViewController) [pending addObject:window.rootViewController]; for (NSUInteger i = 0; i < pending.count && i < 256; i++) { UIViewController *vc = pending[i]; CTGApply(vc); if (vc.presentedViewController) [pending addObject:vc.presentedViewController]; [pending addObjectsFromArray:vc.childViewControllers]; } } }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path { if (path.row == 1) { [tableView deselectRowAtIndexPath:path animated:YES]; [self.navigationController pushViewController:[WCPulseInputQuickActionsViewController new] animated:YES]; } }
@end

@interface NSObject (WCPulseReplicaManager)
+ (id)sharedInstance;
- (void)registerControllerWithTitle:(NSString *)title version:(NSString *)version controller:(NSString *)name;
@end
static void RegisterEntry(void) {
    Class cls = WCClass(@"WCPluginsMgr"); SEL shared = @selector(sharedInstance); SEL reg = @selector(registerControllerWithTitle:version:controller:);
    if (!cls || ![cls respondsToSelector:shared]) return;
    id manager = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
    if (!manager || ![manager respondsToSelector:reg] || gRegistered) return;
    gRegistered = YES;
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(manager, reg, @"内容增强", @"1.0.0", @"WCPulseReplicaSettingsController");
}
__attribute__((constructor)) static void WCPulseReplicaInit(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        [defaults registerDefaults:@{kUnread:@NO, kInputEnabled:@NO, kInputRight:@0, kInputLeft:@0, kInputVibration:@0, kInputToast:@NO, kTitleGlobal:@NO, kTitleChat:@NO}];
        NSString *settingsVersionKey = @"wcpulser.settingsDefaults.v3";
        if (![defaults boolForKey:settingsVersionKey]) {
            // Only replace the previous automatic defaults. Preserve any
            // options the user has already changed manually.
            if ([defaults boolForKey:kInputEnabled] &&
                [defaults integerForKey:kInputRight] == 3 &&
                [defaults integerForKey:kInputLeft] == 6 &&
                [defaults integerForKey:kInputVibration] == 2 &&
                [defaults boolForKey:kInputToast]) {
                [defaults setBool:NO forKey:kInputEnabled];
                [defaults setInteger:0 forKey:kInputRight];
                [defaults setInteger:0 forKey:kInputLeft];
                [defaults setInteger:0 forKey:kInputVibration];
                [defaults setBool:NO forKey:kInputToast];
            }
            [defaults setBool:YES forKey:settingsVersionKey];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            InstallUnreadHooks(); RegisterEntry();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ InstallUnreadHooks(); RegisterEntry(); });
        });
    }
}
