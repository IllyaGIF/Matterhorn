#import "MHMenuView.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kRowHeight = 44;
constexpr CGFloat kMinimumRowHeight = 40;
constexpr CGFloat kPopoverWidth = 320;
constexpr CGFloat kPopoverMargin = 8;
constexpr CGFloat kCornerRadius = 10;
constexpr CGFloat kTextInset = 16;
constexpr CGFloat kTitleFontSize = 14;
constexpr CGFloat kTitleHeight = 40;
constexpr CGFloat kBottomSpacing = 8;
constexpr CGFloat kMarkSize = 24;
constexpr CGFloat kTileHeight = 152;
constexpr CGFloat kTilePictureTop = 6;
constexpr CGFloat kTileTitleHeight = 24;
constexpr CGFloat kTileMarkSpacing = 4;
constexpr CGFloat kFontSize = 16;
constexpr CGFloat kShadeAlpha = 0.5f;
constexpr NSTimeInterval kAnimationDuration = 0.2;

UIImage* highlightImage()
{
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1, 1), YES, 0);
    [raisedColor() setFill];
    UIRectFill(CGRectMake(0, 0, 1, 1));
    UIImage* image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

}

@implementation MHMenuItem

@synthesize title = _title;
@synthesize detail = _detail;
@synthesize value = _value;
@synthesize action = _action;
@synthesize picture = _picture;
@synthesize selected = _selected;

+ (MHMenuItem*)itemWithTitle:(NSString*)title detail:(NSString*)detail action:(SEL)action
{
    return [self itemWithTitle:title detail:detail action:action value:nil];
}

+ (MHMenuItem*)itemWithTitle:(NSString*)title detail:(NSString*)detail action:(SEL)action value:(id)value
{
    MHMenuItem* item = [[[self alloc] init] autorelease];
    item->_title = [title copy];
    item->_detail = [detail copy];
    item->_value = [value retain];
    item->_action = action;
    return item;
}

+ (MHMenuItem*)choiceWithTitle:(NSString*)title picture:(UIImage*)picture selected:(BOOL)selected action:(SEL)action value:(id)value
{
    MHMenuItem* item = [self itemWithTitle:title detail:nil action:action value:value];
    item->_picture = [picture retain];
    item->_selected = selected;
    return item;
}

- (void)dealloc
{
    [_title release];
    [_detail release];
    [_value release];
    [_picture release];
    [super dealloc];
}

@end

@implementation MHMenuTile

- (CGRect)imageRectForContentRect:(CGRect)contentRect
{
    const CGSize size = [self imageForState:UIControlStateNormal].size;
    return CGRectMake(floorf((contentRect.size.width - size.width) / 2), kTilePictureTop, size.width, size.height);
}

- (CGRect)titleRectForContentRect:(CGRect)contentRect
{
    const CGFloat top = CGRectGetMaxY([self imageRectForContentRect:contentRect]) + kTileMarkSpacing;
    return CGRectMake(0, top, contentRect.size.width, kTileTitleHeight);
}

@end

@interface MHMenuView ()

- (UIButton*)rowForItem:(MHMenuItem*)item;
- (void)addMarkToRow:(UIButton*)row selected:(BOOL)selected;
- (CGFloat)itemsHeight;
- (CGFloat)titleHeight;
- (void)addRows;
- (CGRect)panelFrame;
- (void)chooseRow:(UIButton*)row;

@end

@implementation MHMenuView

- (id)initWithItems:(NSArray*)items title:(NSString*)title target:(id)target
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _items = [items copy];
    _tiled = [items count] && [[items objectAtIndex:0] picture];
    _target = target;
    _rows = [[NSMutableArray alloc] init];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _shade = [[UIControl alloc] initWithFrame:CGRectZero];
    _shade.autoresizingMask = self.autoresizingMask;
    _shade.backgroundColor = [UIColor colorWithWhite:0 alpha:kShadeAlpha];
    _shade.accessibilityLabel = NSLocalizedString(@"Close menu", nil);
    [_shade addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchDown];
    [self addSubview:_shade];
    _panel = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _panel.backgroundColor = barColor();
    roundCorners(_panel.layer, kCornerRadius);
    _panel.indicatorStyle = indicatorStyle();
    [self addSubview:_panel];
    if (title) {
        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.backgroundColor = [UIColor clearColor];
        _titleLabel.textColor = secondaryTextColor();
        _titleLabel.font = [UIFont systemFontOfSize:kTitleFontSize];
        _titleLabel.text = title;
        [_panel addSubview:_titleLabel];
    }
    [self addRows];
    return self;
}

- (void)dealloc
{
    [_shade release];
    [_titleLabel release];
    [_rows release];
    [_panel release];
    [_items release];
    [super dealloc];
}

- (void)addRows
{
    for (MHMenuItem* item in _items)
        [_rows addObject:[self rowForItem:item]];
}

- (UIButton*)rowForItem:(MHMenuItem*)item
{
    UIButton* row = [_tiled ? [MHMenuTile class] : [UIButton class] buttonWithType:UIButtonTypeCustom];
    row.frame = CGRectMake(0, 0, 0, _tiled ? kTileHeight : kRowHeight);
    if (_tiled) {
        [row setImage:item.picture forState:UIControlStateNormal];
        row.adjustsImageWhenHighlighted = NO;
        row.titleLabel.textAlignment = NSTextAlignmentCenter;
    } else {
        row.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        row.contentEdgeInsets = UIEdgeInsetsMake(0, kTextInset, 0, kTextInset);
    }
    row.titleLabel.font = [UIFont systemFontOfSize:kFontSize];
    [row setTitle:item.title forState:UIControlStateNormal];
    [row setTitleColor:textColor() forState:UIControlStateNormal];
    [row setBackgroundImage:highlightImage() forState:UIControlStateHighlighted];
    [row addTarget:self action:@selector(chooseRow:) forControlEvents:UIControlEventTouchUpInside];
    if ([item.detail length]) {
        UILabel* detail = [[UILabel alloc] initWithFrame:CGRectMake(-kPopoverWidth / 2 - kTextInset, 0, kPopoverWidth / 2, kRowHeight)];
        detail.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleHeight;
        detail.backgroundColor = [UIColor clearColor];
        detail.textColor = secondaryTextColor();
        detail.textAlignment = NSTextAlignmentRight;
        detail.font = row.titleLabel.font;
        detail.text = item.detail;
        [row addSubview:detail];
        [detail release];
    }
    if (item.selected || _tiled)
        [self addMarkToRow:row selected:item.selected];
    [_panel addSubview:row];
    return row;
}

- (void)addMarkToRow:(UIButton*)row selected:(BOOL)selected
{
    UIImageView* mark = [[UIImageView alloc] initWithImage:_tiled ? roundMarkGlyph(selected) : checkGlyph(textColor())];
    if (_tiled) {
        mark.frame = CGRectMake(-kMarkSize / 2, kTileHeight - kMarkSize - kTileMarkSpacing * 2, kMarkSize, kMarkSize);
        mark.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    } else {
        mark.frame = CGRectMake(-kMarkSize - kTextInset, (kRowHeight - kMarkSize) / 2, kMarkSize, kMarkSize);
        mark.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    }
    if (selected)
        row.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitSelected;
    [row addSubview:mark];
    [mark release];
}

- (CGFloat)itemsHeight
{
    const CGFloat rows = _tiled ? kTileHeight : [_items count] * _rowHeight;
    return rows + [self titleHeight] + (_titleLabel ? kBottomSpacing : 0);
}

- (CGFloat)titleHeight
{
    return _titleLabel ? kTitleHeight : 0;
}

- (void)addItem:(MHMenuItem*)item
{
    const BOOL tablet = UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad;
    const NSUInteger index = tablet ? [_items count] : 0;
    NSMutableArray* items = [NSMutableArray arrayWithArray:_items];
    [items insertObject:item atIndex:index];
    [_items release];
    _items = [items copy];
    [_rows insertObject:[self rowForItem:item] atIndex:index];
    const CGFloat height = _panel.bounds.size.height;
    const CGPoint offset = _panel.contentOffset;
    [self setNeedsLayout];
    [self layoutIfNeeded];
    if (!tablet)
        _panel.contentOffset = CGPointMake(0, offset.y + _rowHeight - (_panel.bounds.size.height - height));
}

- (CGRect)panelFrame
{
    const CGSize size = self.bounds.size;
    const CGFloat wanted = [self itemsHeight];
    if (UI_USER_INTERFACE_IDIOM() != UIUserInterfaceIdiomPad) {
        const CGFloat height = MIN(wanted, size.height - kRowHeight);
        return CGRectMake(0, size.height - height, size.width, height);
    }
    const CGFloat x = MIN(CGRectGetMaxX(_anchor), size.width - kPopoverMargin) - kPopoverWidth;
    const CGFloat height = MIN(wanted, size.height - kPopoverMargin * 2);
    const CGFloat y = MIN(CGRectGetMaxY(_anchor), size.height - kPopoverMargin - height);
    return CGRectMake(MAX(kPopoverMargin, x), y, kPopoverWidth, height);
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    _shade.frame = self.bounds;
    if (!CGSizeEqualToSize(_arrangedSize, self.bounds.size)) {
        _arrangedSize = self.bounds.size;
        const CGFloat shared = floorf((self.bounds.size.height - kRowHeight - [self titleHeight]) / MAX(1u, [_items count]));
        _rowHeight = MAX(kMinimumRowHeight, MIN(kRowHeight, shared));
    }
    _panel.frame = [self panelFrame];
    const CGFloat width = _panel.bounds.size.width;
    const CGFloat top = [self titleHeight];
    _titleLabel.frame = CGRectMake(kTextInset, 0, width - kTextInset * 2, top);
    if (_tiled) {
        const CGFloat column = floorf(width / [_rows count]);
        for (NSUInteger index = 0; index < [_rows count]; ++index)
            [[_rows objectAtIndex:index] setFrame:CGRectMake(index * column, top, column, kTileHeight)];
        _panel.contentSize = CGSizeMake(width, [self itemsHeight]);
        return;
    }
    CGFloat y = top;
    for (UIButton* row in _rows) {
        row.frame = CGRectMake(0, y, width, _rowHeight);
        y += _rowHeight;
    }
    _panel.contentSize = CGSizeMake(width, [self itemsHeight]);
}

- (void)presentInView:(UIView*)view anchor:(CGRect)anchor
{
    _anchor = anchor;
    self.frame = view.bounds;
    [view addSubview:self];
    [self layoutIfNeeded];
    self.alpha = 0;
    [UIView animateWithDuration:kAnimationDuration animations:^{ self.alpha = 1; }];
}

- (void)dismiss
{
    self.userInteractionEnabled = NO;
    [UIView animateWithDuration:kAnimationDuration animations:^{ self.alpha = 0; } completion:^(BOOL finished) { [self removeFromSuperview]; }];
}

- (void)chooseRow:(UIButton*)row
{
    MHMenuItem* item = [_items objectAtIndex:[_rows indexOfObjectIdenticalTo:row]];
    [self dismiss];
    [_target performSelector:item.action withObject:item.value afterDelay:0];
}

@end
