#import "MHErrorView.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kMaximumWidth = 420;
constexpr CGFloat kSideInset = 24;
constexpr CGFloat kSpacing = 12;
constexpr CGFloat kTitleFontSize = 20;
constexpr CGFloat kDetailFontSize = 15;
constexpr CGFloat kButtonWidth = 160;
constexpr CGFloat kButtonHeight = 40;
constexpr CGFloat kVerticalPosition = 0.4f;

struct ErrorText {
    NSString* title;
    NSString* detail;
};

ErrorText textForError(mh::net::NetError error)
{
    using mh::net::NetError;
    switch (error) {
    case NetError::NameNotResolved:
        return { NSLocalizedString(@"Site not found", nil), NSLocalizedString(@"Check the address and the internet connection.", nil) };
    case NetError::ConnectionFailed:
        return { NSLocalizedString(@"No connection", nil), NSLocalizedString(@"The site does not answer or there is no internet.", nil) };
    case NetError::TlsHandshakeFailed:
        return { NSLocalizedString(@"Secure connection failed", nil), NSLocalizedString(@"The site and the browser could not agree on encryption.", nil) };
    case NetError::CertificateNotYetValid:
    case NetError::CertificateExpired:
        return { NSLocalizedString(@"The connection is not safe", nil), NSLocalizedString(@"The certificate of the site is out of date. Check the date on the device.", nil) };
    case NetError::CertificateInvalid:
    case NetError::CertificateHostnameMismatch:
    case NetError::CertificateUntrusted:
        return { NSLocalizedString(@"The connection is not safe", nil), NSLocalizedString(@"The site could not prove that it is real. Someone may be intercepting the connection.", nil) };
    case NetError::TooManyRedirects:
    case NetError::InvalidRedirect:
        return { NSLocalizedString(@"The page did not open", nil), NSLocalizedString(@"The site redirects in a circle.", nil) };
    case NetError::OutOfMemory:
        return { NSLocalizedString(@"The page ran out of memory", nil), NSLocalizedString(@"The browser closed it to keep working. Your place on the page is saved.", nil) };
    default:
        return { nil, nil };
    }
}

UILabel* createLabel(UIFont* font)
{
    UILabel* label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.backgroundColor = [UIColor clearColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    label.font = font;
    return label;
}

}

@interface MHErrorView ()

- (void)showAddress:(NSString*)address;

@end

@implementation MHErrorView

+ (BOOL)explainsError:(mh::net::NetError)error
{
    return textForError(error).title != nil;
}

- (id)initWithTarget:(id)target retryAction:(SEL)retryAction
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _titleLabel = createLabel([UIFont boldSystemFontOfSize:kTitleFontSize]);
    [self addSubview:_titleLabel];
    _detailLabel = createLabel([UIFont systemFontOfSize:kDetailFontSize]);
    [self addSubview:_detailLabel];
    _retryButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    roundCorners(_retryButton.layer, kButtonHeight / 2);
    [_retryButton addTarget:target action:retryAction forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_retryButton];
    return self;
}

- (void)dealloc
{
    [_titleLabel release];
    [_detailLabel release];
    [_retryButton release];
    [_address release];
    [super dealloc];
}

- (void)applyAppearance
{
    self.backgroundColor = baseColor();
    _titleLabel.textColor = textColor();
    _detailLabel.textColor = secondaryTextColor();
    _retryButton.backgroundColor = raisedColor();
    [_retryButton setTitleColor:textColor() forState:UIControlStateNormal];
    [_retryButton setTitleColor:secondaryTextColor() forState:UIControlStateHighlighted];
}

- (void)showError:(mh::net::NetError)error address:(NSString*)address
{
    _interrupted = NO;
    _error = error;
    [self showAddress:address];
}

- (void)showInterruptedAddress:(NSString*)address
{
    _interrupted = YES;
    [self showAddress:address];
}

- (void)showAddress:(NSString*)address
{
    NSString* shown = [address copy];
    [_address release];
    _address = shown;
    [self showText];
}

- (void)showText
{
    const ErrorText text = _interrupted ? ErrorText { NSLocalizedString(@"The browser closed unexpectedly", nil), NSLocalizedString(@"Open the page again?", nil) } : textForError(_error);
    NSString* host = [[NSURL URLWithString:_address] host];
    [_retryButton setTitle:_interrupted ? NSLocalizedString(@"Open", nil) : NSLocalizedString(@"Try again", nil) forState:UIControlStateNormal];
    _titleLabel.text = text.title;
    _detailLabel.text = [host length] ? [NSString stringWithFormat:@"%@\n%@", host, text.detail] : text.detail;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGFloat width = MIN(kMaximumWidth, size.width - kSideInset * 2);
    const CGFloat x = floorf((size.width - width) / 2);
    const CGFloat titleHeight = ceilf([_titleLabel sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    const CGFloat detailHeight = ceilf([_detailLabel sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    const CGFloat total = titleHeight + kSpacing + detailHeight + kSpacing * 2 + kButtonHeight;
    CGFloat y = floorf(MAX(0, size.height * kVerticalPosition - total / 2));
    _titleLabel.frame = CGRectMake(x, y, width, titleHeight);
    y += titleHeight + kSpacing;
    _detailLabel.frame = CGRectMake(x, y, width, detailHeight);
    y += detailHeight + kSpacing * 2;
    _retryButton.frame = CGRectMake(floorf((size.width - kButtonWidth) / 2), y, kButtonWidth, kButtonHeight);
}

@end
