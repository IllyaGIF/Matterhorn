#import "MHPanelView.h"

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kBarHeight = 48;
constexpr CGFloat kDoneButtonWidth = 48;
constexpr CGFloat kLargeTitleInset = 13;
constexpr CGFloat kDoneButtonOverhang = 1;
constexpr CGFloat kLargeDismissGlyphExtent = 10.5f;
constexpr CGFloat kLargeTitleDrop = 0.5f;
constexpr CGFloat kTitleFontSize = 17;
constexpr CGFloat kLargeTitleFontSize = 28;
constexpr CGFloat kLargeBarHeight = 56;

}

@implementation MHPanelView

@synthesize topInset = _topInset;

- (id)initWithTitle:(NSString*)title contentView:(UIView*)contentView target:(id)target doneAction:(SEL)doneAction
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.backgroundColor = [UIColor clearColor];
    _titleLabel.textColor = textColor();
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.font = [UIFont boldSystemFontOfSize:kTitleFontSize];
    _titleLabel.text = title;
    [self addSubview:_titleLabel];
    _doneButton = [dismissButton(target, doneAction) retain];
    [self addSubview:_doneButton];
    _contentView = [contentView retain];
    [self addSubview:_contentView];
    return self;
}

- (void)dealloc
{
    [_columnInset release];
    [_titleLabel release];
    [_doneButton release];
    [_contentView release];
    [super dealloc];
}

- (void)setTopInset:(CGFloat)topInset
{
    _topInset = topInset;
    [self setNeedsLayout];
}

- (void)useLargeTitleWithColumnInset:(CGFloat (^)(CGFloat width))columnInset
{
    [_columnInset release];
    _columnInset = [columnInset copy];
    _titleLabel.font = lightFont(kLargeTitleFontSize);
    _titleLabel.textAlignment = NSTextAlignmentLeft;
    setDismissGlyphExtent(_doneButton, kLargeDismissGlyphExtent);
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGFloat barHeight = _columnInset ? kLargeBarHeight : kBarHeight;
    const CGFloat inset = _columnInset ? _columnInset(size.width) : 0;
    const CGFloat titleLeft = _columnInset ? inset + kLargeTitleInset : kDoneButtonWidth;
    const CGFloat doneLeft = size.width - kDoneButtonWidth - (_columnInset ? inset - kDoneButtonOverhang : 0);
    _titleLabel.frame = CGRectMake(titleLeft, _topInset, MAX(0, doneLeft - titleLeft), barHeight);
    const CGFloat scale = [UIScreen mainScreen].scale;
    const CGFloat doneTop = _topInset + (_columnInset ? floorf(kLargeTitleDrop * scale) / scale : 0);
    _doneButton.frame = CGRectMake(doneLeft, doneTop, kDoneButtonWidth, barHeight);
    _contentView.frame = CGRectMake(0, _topInset + barHeight, size.width, MAX(0, size.height - _topInset - barHeight));
}

@end
