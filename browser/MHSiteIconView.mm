#import "MHSiteIconView.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"
#import "MHSiteIconStore.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kLetterShare = 0.46f;
constexpr CGFloat kCornerShare = 0.2f;

}

@interface MHSiteIconView ()

- (void)updateIcon;

@end

@implementation MHSiteIconView

@synthesize address = _address;

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.userInteractionEnabled = NO;
    self.layer.cornerRadius = frame.size.width * kCornerShare;
    self.layer.masksToBounds = YES;
    self.layer.borderWidth = 1 / [UIScreen mainScreen].scale;
    self.layer.borderColor = raisedColor().CGColor;
    _letter = [[UILabel alloc] initWithFrame:self.bounds];
    _letter.backgroundColor = raisedColor();
    _letter.textColor = textColor();
    _letter.textAlignment = NSTextAlignmentCenter;
    _letter.font = [UIFont boldSystemFontOfSize:floorf(frame.size.width * kLetterShare)];
    [self addSubview:_letter];
    _icon = [[UIImageView alloc] initWithFrame:self.bounds];
    [self addSubview:_icon];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateIcon) name:MHSiteIconStoreDidChangeNotification object:nil];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_address release];
    [_letter release];
    [_icon release];
    [super dealloc];
}

- (void)setAddress:(NSString*)address
{
    if (address == _address || [address isEqualToString:_address])
        return;
    [_address release];
    _address = [address copy];
    NSString* site = [MHSiteIconStore siteOfAddress:address];
    if (![site length])
        site = address;
    _letter.text = [site length] ? [[site substringWithRange:[site rangeOfComposedCharacterSequenceAtIndex:0]] uppercaseString] : nil;
    [self updateIcon];
}

- (void)updateIcon
{
    UIImage* icon = _address ? [[MHSiteIconStore sharedStore] iconOfAddress:_address] : nil;
    if (_icon.image != icon)
        _icon.image = icon;
    _icon.hidden = !icon;
}

@end
