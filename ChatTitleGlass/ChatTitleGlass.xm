#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

#define CTG_DIAGNOSTIC_MODE 1
static const void *CTGControllerKey = &CTGControllerKey;
static const void *CTGOriginalTitleKey = &CTGOriginalTitleKey;
static const void *CTGOriginalTitleViewKey = &CTGOriginalTitleViewKey;
static const void *CTGHeaderKey = &CTGHeaderKey;
static const NSInteger CTGGlassTag = 0x43544732;

static BOOL CTGGlobalEnabled(void);
static BOOL CTGChatEnabled(void);
static BOOL CTGStandaloneEnabled(void);
static void CTGSetStandaloneEnabled(BOOL value);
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
- (void)ctg_copyDiagnostic:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    UIViewController *vc = objc_getAssociatedObject(self, CTGControllerKey);
    UINavigationItem *item = vc.navigationItem;
    UIView *bar = vc.navigationController.navigationBar;
    NSMutableString *report = [NSMutableString stringWithFormat:@"[ChatTitleGlass diag]\\ncontroller=%@\\nnavBar=%@ bounds=%@\\ntitleView=%@ frame=%@\\nheader frame=%@ size=%@ maxW=%.1f\\nlabel frame=%@ textLen=%lu\\nglobal=%d chat=%d\\n", NSStringFromClass(vc.class), NSStringFromClass(bar.class), NSStringFromCGRect(bar.bounds), NSStringFromClass(item.titleView.class), NSStringFromCGRect(item.titleView.frame), NSStringFromCGRect(self.frame), NSStringFromCGSize([self intrinsicContentSize]), self.maximumWidth, NSStringFromCGRect(self.titleLabel.frame), (unsigned long)self.titleLabel.text.length, CTGGlobalEnabled(), CTGChatEnabled()];
    for (UIView *v in bar.subviews) {
        [report appendFormat:@"barChild=%@ frame=%@ hidden=%d\\n", NSStringFromClass(v.class), NSStringFromCGRect(v.frame), v.hidden];
    }
    NSMutableArray<UILabel *> *labels=[NSMutableArray array];
    CTGCollectLabels((UINavigationBar *)bar,(UINavigationBar *)bar,labels);
    NSUInteger n=0;
    for (UILabel *candidate in labels) {
        CGRect f=[candidate convertRect:candidate.bounds toView:bar];
        [report appendFormat:@"label%lu frame=%@ len=%lu class=%@\\n",(unsigned long)n++,NSStringFromCGRect(f),(unsigned long)candidate.text.length,NSStringFromClass(candidate.class)];
    }
    UIView *original=objc_getAssociatedObject(vc,CTGOriginalTitleViewKey);
    [report appendFormat:@"nativeSourcePresent=%d accessoryPresent=%d accessoryTextLen=%lu titleTextLen=%lu\n",original!=nil,self.hasNativeAccessory,(unsigned long)self.memberLabel.text.length,(unsigned long)self.titleLabel.text.length];
    [report appendFormat:@"originalTitleView=%@ frame=%@ itemTitleLen=%lu\\n",NSStringFromClass(original.class),NSStringFromCGRect(original.frame),(unsigned long)vc.navigationItem.title.length];
    if (original) {
        NSMutableArray<UIView *> *originalTree=[NSMutableArray arrayWithObject:original];
        for (NSUInteger i=0;i<originalTree.count && i<100;i++) {
            UIView *v=originalTree[i];
            NSUInteger len=[v isKindOfClass:UILabel.class] ? ((UILabel *)v).text.length : 0;
            [report appendFormat:@"originalView%lu class=%@ frame=%@ hidden=%d textLen=%lu children=%lu\\n",(unsigned long)i,NSStringFromClass(v.class),NSStringFromCGRect(v.frame),v.hidden,(unsigned long)len,(unsigned long)v.subviews.count];
            [originalTree addObjectsFromArray:v.subviews];
        }
    }
    NSMutableArray<UIView *> *tree=[NSMutableArray arrayWithObject:bar];
    for (NSUInteger i=0;i<tree.count && i<180;i++) {
        UIView *v=tree[i];
        CGRect f=[v convertRect:v.bounds toView:bar];
        NSUInteger len=0;
        if ([v isKindOfClass:UILabel.class]) len=((UILabel *)v).text.length;
        BOOL hasImage=([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image!=nil);
        [report appendFormat:@"barView%lu class=%@ frame=%@ hidden=%d alpha=%.2f textLen=%lu hasImage=%d children=%lu\\n",(unsigned long)i,NSStringFromClass(v.class),NSStringFromCGRect(f),v.hidden,v.alpha,(unsigned long)len,hasImage,(unsigned long)v.subviews.count];
        [tree addObjectsFromArray:v.subviews];
    }
    NSMutableArray<UIView *> *chatTree=[NSMutableArray arrayWithObject:vc.view];
    for (NSUInteger i=0;i<chatTree.count && i<220;i++) {
        UIView *v=chatTree[i];
        NSUInteger len=[v isKindOfClass:UILabel.class]?((UILabel *)v).text.length:0;
        BOOL hasImage=([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image!=nil);
        [report appendFormat:@"chatView%lu class=%@ frame=%@ hidden=%d alpha=%.2f textLen=%lu hasImage=%d children=%lu\\n",(unsigned long)i,NSStringFromClass(v.class),NSStringFromCGRect([v convertRect:v.bounds toView:vc.view]),v.hidden,v.alpha,(unsigned long)len,hasImage,(unsigned long)v.subviews.count];
        [chatTree addObjectsFromArray:v.subviews];
    }
    UIPasteboard.generalPasteboard.string = report;
    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [feedback impactOccurred];
}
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
#if CTG_DIAGNOSTIC_MODE
        UILongPressGestureRecognizer *diag = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(ctg_copyDiagnostic:)];
        diag.minimumPressDuration = 1.0;
        [self addGestureRecognizer:diag];
#endif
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

static BOOL CTGPref(NSString *key) {
    id v = (__bridge_transfer id)CFPreferencesCopyAppValue((__bridge CFStringRef)key, CFSTR("com.wechat.liquidglass"));
    if (!v) v = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO;
}
static BOOL CTGStandaloneEnabled(void) {
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    id saved=[d objectForKey:@"com.huami.chattitleglass.enabled"];
    return saved ? [saved boolValue] : YES;
}
static void CTGSetStandaloneEnabled(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"com.huami.chattitleglass.enabled"];
    [NSUserDefaults.standardUserDefaults synchronize];
}
static BOOL CTGGlobalEnabled(void) { return CTGStandaloneEnabled(); }
static BOOL CTGChatEnabled(void) { return CTGStandaloneEnabled(); }
static BOOL CTGIsChat(UIViewController *vc) {
    NSString *n = NSStringFromClass(vc.class).lowercaseString;
    return [n containsString:@"basemsgcontent"] || [n containsString:@"chat"] || [n containsString:@"msgcontent"] || [n containsString:@"session"];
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
static void CTGLog(UIViewController *vc, CTGTitleHeader *h, UINavigationItem *item) {
#if CTG_DIAGNOSTIC_MODE
    UINavigationBar *bar=vc.navigationController.navigationBar;
    CGRect inBar=[h convertRect:h.bounds toView:bar];
    NSLog(@"[ChatTitleGlass][diag] vc=%@ bar=%@ barBounds=%@ itemTitleView=%@ frame=%@ header=%@ barFrame=%@ intrinsic=%@ fitting=%@ label=%@ textLen=%lu global=%d chat=%d",NSStringFromClass(vc.class),NSStringFromClass(bar.class),NSStringFromCGRect(bar.bounds),NSStringFromClass(item.titleView.class),NSStringFromCGRect(item.titleView.frame),NSStringFromCGRect(h.frame),NSStringFromCGRect(inBar),NSStringFromCGSize(h.intrinsicContentSize),NSStringFromCGSize([h sizeThatFits:CGSizeMake(h.maximumWidth,44)]),NSStringFromCGRect(h.titleLabel.frame),(unsigned long)h.titleLabel.text.length,CTGGlobalEnabled(),CTGChatEnabled());
#endif
}
static void CTGRestore(UIViewController *vc) {
    UINavigationItem *item=vc.navigationItem;
    UIView *orig=objc_getAssociatedObject(vc,CTGOriginalTitleViewKey);
    NSString *title=objc_getAssociatedObject(vc,CTGOriginalTitleKey);
    if (item.titleView && [item.titleView isKindOfClass:CTGTitleHeader.class]) item.titleView=orig;
    if (title && !item.titleView) item.title=title;
    objc_setAssociatedObject(vc,CTGHeaderKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void CTGApply(UIViewController *vc) {
    if (!vc.isViewLoaded || !vc.view.window || !vc.navigationController) return;
    BOOL global=CTGGlobalEnabled(), chat=CTGIsChat(vc);
    BOOL home=[NSStringFromClass(vc.class) isEqualToString:@"NewMainFrameViewController"];
    // Keep WeChat's native MFTitleView on the home screen; the chat capsule
    // only applies to the dedicated MMTitleView-based chat controller.
    if (home) { CTGRestore(vc); return; }
    if (!global && !(chat && CTGChatEnabled())) { CTGRestore(vc); return; }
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
        ![NSStringFromClass(liveTitleView.class) isEqualToString:@"MMTitleView"]) return;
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
        objc_setAssociatedObject(header, CTGControllerKey, vc, OBJC_ASSOCIATION_ASSIGN);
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
    CTGLog(vc,header,item);
}
@interface CTGDiagProbe : NSObject
@property(nonatomic,weak) UIViewController *controller;
- (void)handle:(UILongPressGestureRecognizer *)g;
- (void)toggle:(UILongPressGestureRecognizer *)g;
@end
@implementation CTGDiagProbe
- (void)toggle:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIViewController *vc=self.controller;
    BOOL enabled=!CTGStandaloneEnabled(); CTGSetStandaloneEnabled(enabled);
    for (UIViewController *child in vc.navigationController.viewControllers) CTGApply(child);
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"ChatTitleGlass" message:(enabled?@"独立标题胶囊已开启。":@"独立标题胶囊已关闭。") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:alert animated:YES completion:nil];
}
- (void)handle:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    UIViewController *vc=self.controller;
    UINavigationBar *bar=vc.navigationController.navigationBar;
    UINavigationItem *item=vc.navigationItem;
    NSMutableString *s=[NSMutableString stringWithFormat:@"[CTG probe]\ncontroller=%@\nnav=%@ bounds=%@\nitemTitleLen=%lu titleView=%@ frame=%@ global=%d chat=%d\n",NSStringFromClass(vc.class),NSStringFromClass(bar.class),NSStringFromCGRect(bar.bounds),(unsigned long)item.title.length,NSStringFromClass(item.titleView.class),NSStringFromCGRect(item.titleView.frame),CTGGlobalEnabled(),CTGChatEnabled()];
    NSMutableArray *q=[NSMutableArray arrayWithObject:bar];
    for(NSUInteger i=0;i<q.count && i<140;i++) { UIView *v=q[i]; NSUInteger n=[v isKindOfClass:UILabel.class]?((UILabel *)v).text.length:0; BOOL img=[v isKindOfClass:UIImageView.class]&&((UIImageView *)v).image!=nil; [s appendFormat:@"v%lu %@ %@ h%d a%.2f txt%lu img%d kids%lu\n",(unsigned long)i,NSStringFromClass(v.class),NSStringFromCGRect([v convertRect:v.bounds toView:bar]),v.hidden,v.alpha,(unsigned long)n,img,(unsigned long)v.subviews.count]; [q addObjectsFromArray:v.subviews]; }
    UIPasteboard.generalPasteboard.string=s; UIImpactFeedbackGenerator *f=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [f impactOccurred];
}
@end
static void CTGInstallProbe(UIViewController *vc) {
#if CTG_DIAGNOSTIC_MODE
    UINavigationBar *bar=vc.navigationController.navigationBar;
    if (!bar) return;
    CTGDiagProbe *p=objc_getAssociatedObject(bar,@selector(CTGInstallProbe));
    if (p) { p.controller=vc; return; }
    p=[CTGDiagProbe new]; p.controller=vc;
    UILongPressGestureRecognizer *g=[[UILongPressGestureRecognizer alloc] initWithTarget:p action:@selector(handle:)]; g.minimumPressDuration=1.0; g.cancelsTouchesInView=NO; [bar addGestureRecognizer:g];
    UILongPressGestureRecognizer *toggle=[[UILongPressGestureRecognizer alloc] initWithTarget:p action:@selector(toggle:)]; toggle.minimumPressDuration=1.0; toggle.numberOfTouchesRequired=2; toggle.cancelsTouchesInView=NO; [bar addGestureRecognizer:toggle];
    objc_setAssociatedObject(bar,@selector(CTGInstallProbe),p,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
#endif
}
%hook UIViewController
- (void)viewDidLayoutSubviews { %orig; CTGInstallProbe(self); CTGApply(self); }
- (void)viewWillAppear:(BOOL)animated { %orig; CTGInstallProbe(self); CTGApply(self); }
- (void)viewDidAppear:(BOOL)animated { %orig; CTGInstallProbe(self); CTGApply(self); }
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    if (self.navigationController.topViewController != self) CTGRestore(self);
}
%end
