#import "MHSettingsView.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"
#import "MHSwitchView.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kColumnWidth = 560;
constexpr CGFloat kSideInset = 12;
constexpr CGFloat kRowInset = 14;
constexpr CGFloat kMinimumRowHeight = 50;
constexpr CGFloat kRowPadding = 9;
constexpr CGFloat kGlyphSize = 24;
constexpr CGFloat kTextLeft = kRowInset + kGlyphSize + 12;
constexpr CGFloat kSpacing = 10;
constexpr CGFloat kChevronWidth = 7;
constexpr CGFloat kDetailSpacing = 2;
constexpr CGFloat kTitleFontSize = 16;
constexpr CGFloat kValueFontSize = 15;
constexpr CGFloat kDetailFontSize = 12;
constexpr CGFloat kCaptionFontSize = 13;
constexpr CGFloat kCaptionHeight = 18;
constexpr CGFloat kCaptionSpacing = 6;
constexpr CGFloat kGroupSpacing = 22;
constexpr CGFloat kTopSpacing = 8;
constexpr CGFloat kCornerRadius = 12;
constexpr CGFloat kPressedInset = 4;
constexpr CGFloat kNameFontSize = 24;
constexpr CGFloat kNameHeight = 32;
constexpr CGFloat kFooterSpacing = 4;
constexpr NSTimeInterval kSectionDelay = 0.25;
NSString* const kAuthor = @"by illyagif";

UILabel* addLabel(UIView* parent, NSString* text, UIFont* font, UIColor* color)
{
    if (![text length])
        return nil;
    UILabel* label = [[[UILabel alloc] initWithFrame:CGRectZero] autorelease];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = color;
    label.font = font;
    label.numberOfLines = 0;
    label.text = text;
    [parent addSubview:label];
    return label;
}

CGFloat textHeight(UILabel* label, CGFloat width)
{
    return [label.text length] ? ceilf([label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height) : 0;
}

}

@implementation MHSetting

@synthesize title = _title;
@synthesize detail = _detail;
@synthesize value = _value;
@synthesize glyph = _glyph;
@synthesize action = _action;
@synthesize opensChoices = _opensChoices;
@synthesize switchable = _switchable;
@synthesize on = _on;

+ (MHSetting*)commandWithTitle:(NSString*)title detail:(NSString*)detail glyph:(MHSettingGlyph)glyph action:(SEL)action
{
    MHSetting* setting = [[[self alloc] init] autorelease];
    setting->_title = [title copy];
    setting->_detail = [detail copy];
    setting->_glyph = glyph;
    setting->_action = action;
    return setting;
}

+ (MHSetting*)choiceWithTitle:(NSString*)title value:(NSString*)value glyph:(MHSettingGlyph)glyph action:(SEL)action
{
    MHSetting* setting = [self commandWithTitle:title detail:nil glyph:glyph action:action];
    setting->_value = [value copy];
    setting->_opensChoices = YES;
    return setting;
}

+ (MHSetting*)switchWithTitle:(NSString*)title detail:(NSString*)detail glyph:(MHSettingGlyph)glyph on:(BOOL)on action:(SEL)action
{
    MHSetting* setting = [self commandWithTitle:title detail:detail glyph:glyph action:action];
    setting->_switchable = YES;
    setting->_on = on;
    return setting;
}

- (void)dealloc
{
    [_title release];
    [_detail release];
    [_value release];
    [super dealloc];
}

@end

@implementation MHSettingGroup

@synthesize title = _title;
@synthesize settings = _settings;

+ (MHSettingGroup*)groupWithTitle:(NSString*)title settings:(NSArray*)settings
{
    MHSettingGroup* group = [[[self alloc] init] autorelease];
    group->_title = [title copy];
    group->_settings = [settings copy];
    return group;
}

- (void)dealloc
{
    [_title release];
    [_settings release];
    [super dealloc];
}

@end

@interface MHSettingRow : UIControl {
    MHSetting* _setting;
    UIView* _pressedView;
    UIImageView* _glyphView;
    UIImageView* _chevronView;
    UILabel* _titleLabel;
    UILabel* _detailLabel;
    UILabel* _valueLabel;
    MHSwitchView* _switchView;
}

@property (nonatomic, readonly) MHSetting* setting;

- (id)initWithSetting:(MHSetting*)setting;
- (CGFloat)arrangeInWidth:(CGFloat)width;
- (void)toggle;

@end

@implementation MHSettingRow

@synthesize setting = _setting;

- (id)initWithSetting:(MHSetting*)setting
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _setting = [setting retain];
    _pressedView = [[UIView alloc] initWithFrame:CGRectZero];
    _pressedView.backgroundColor = raisedColor();
    _pressedView.layer.cornerRadius = kCornerRadius - kPressedInset;
    _pressedView.userInteractionEnabled = NO;
    _pressedView.hidden = YES;
    [self addSubview:_pressedView];
    _glyphView = [[UIImageView alloc] initWithImage:setting.glyph(textColor())];
    [self addSubview:_glyphView];
    _titleLabel = [addLabel(self, setting.title, [UIFont systemFontOfSize:kTitleFontSize], textColor()) retain];
    _detailLabel = [addLabel(self, setting.detail, [UIFont systemFontOfSize:kDetailFontSize], secondaryTextColor()) retain];
    _valueLabel = [addLabel(self, setting.value, [UIFont systemFontOfSize:kValueFontSize], secondaryTextColor()) retain];
    _valueLabel.numberOfLines = 1;
    _valueLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    if (setting.opensChoices) {
        _chevronView = [[UIImageView alloc] initWithImage:chevronGlyph(secondaryTextColor())];
        [self addSubview:_chevronView];
    }
    if (setting.switchable) {
        _switchView = [[MHSwitchView alloc] initWithFrame:CGRectZero];
        _switchView.on = setting.on;
        [self addSubview:_switchView];
    }
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = setting.title;
    self.accessibilityHint = setting.detail;
    return self;
}

- (void)dealloc
{
    [_setting release];
    [_pressedView release];
    [_glyphView release];
    [_chevronView release];
    [_titleLabel release];
    [_detailLabel release];
    [_valueLabel release];
    [_switchView release];
    [super dealloc];
}

- (NSString*)accessibilityValue
{
    if (_setting.switchable)
        return _setting.on ? NSLocalizedString(@"On", nil) : NSLocalizedString(@"Off", nil);
    return _setting.value;
}

- (void)setHighlighted:(BOOL)highlighted
{
    [super setHighlighted:highlighted];
    _pressedView.hidden = !highlighted;
}

- (void)toggle
{
    _setting.on = !_setting.on;
    [_switchView setOn:_setting.on animated:YES];
}

- (CGFloat)arrangeInWidth:(CGFloat)width
{
    CGFloat right = width - kRowInset;
    if (_chevronView)
        right -= kChevronWidth + kSpacing;
    if (_switchView)
        right -= _switchView.frame.size.width + kSpacing;
    const CGFloat available = right - kTextLeft;
    const CGSize value = [_valueLabel.text length] ? [_valueLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)] : CGSizeZero;
    const CGFloat titleWidth = ceilf([_titleLabel.text sizeWithFont:_titleLabel.font].width);
    const BOOL beside = value.width > 0 && titleWidth + kSpacing + ceilf(value.width) <= available;
    const CGFloat titleHeight = textHeight(_titleLabel, available);
    UILabel* under = beside || value.width <= 0 ? _detailLabel : _valueLabel;
    const CGFloat underHeight = under == _valueLabel ? ceilf(value.height) : textHeight(_detailLabel, available);
    const CGFloat total = titleHeight + (underHeight > 0 ? kDetailSpacing + underHeight : 0);
    const CGFloat height = MAX(kMinimumRowHeight, total + kRowPadding * 2);
    const CGFloat top = floorf((height - total) / 2);
    _titleLabel.frame = CGRectMake(kTextLeft, top, available, titleHeight);
    under.frame = CGRectMake(kTextLeft, top + titleHeight + kDetailSpacing, available, underHeight);
    if (beside)
        _valueLabel.frame = CGRectMake(right - ceilf(value.width), floorf((height - ceilf(value.height)) / 2), ceilf(value.width), ceilf(value.height));
    _glyphView.frame = CGRectMake(kRowInset, floorf((height - kGlyphSize) / 2), kGlyphSize, kGlyphSize);
    const CGSize chevron = _chevronView.image.size;
    _chevronView.frame = CGRectMake(width - kRowInset - chevron.width, floorf((height - chevron.height) / 2), chevron.width, chevron.height);
    const CGSize toggle = _switchView.frame.size;
    _switchView.frame = CGRectMake(width - kRowInset - toggle.width, floorf((height - toggle.height) / 2), toggle.width, toggle.height);
    _pressedView.frame = CGRectInset(CGRectMake(0, 0, width, height), kPressedInset, kPressedInset);
    return height;
}

@end

@interface MHSettingCard : UIView {
    UILabel* _captionLabel;
    UIView* _background;
    NSMutableArray* _rows;
    NSMutableArray* _separators;
}

@property (nonatomic, readonly) NSArray* rows;

- (id)initWithGroup:(MHSettingGroup*)group target:(id)target;
- (CGFloat)arrangeInWidth:(CGFloat)width;

@end

@implementation MHSettingCard

@synthesize rows = _rows;

- (id)initWithGroup:(MHSettingGroup*)group target:(id)target
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _captionLabel = [addLabel(self, group.title, [UIFont systemFontOfSize:kCaptionFontSize], secondaryTextColor()) retain];
#if __IPHONE_OS_VERSION_MIN_REQUIRED < 60000
    if (&UIAccessibilityTraitHeader)
#endif
        _captionLabel.accessibilityTraits = UIAccessibilityTraitHeader;
    _background = [[UIView alloc] initWithFrame:CGRectZero];
    _background.backgroundColor = groupColor();
    _background.layer.cornerRadius = kCornerRadius;
    [self addSubview:_background];
    _rows = [[NSMutableArray alloc] init];
    _separators = [[NSMutableArray alloc] init];
    for (MHSetting* setting in group.settings) {
        if ([_rows count]) {
            UIView* separator = [[UIView alloc] initWithFrame:CGRectZero];
            separator.backgroundColor = disabledColor();
            [_background addSubview:separator];
            [_separators addObject:separator];
            [separator release];
        }
        MHSettingRow* row = [[MHSettingRow alloc] initWithSetting:setting];
        [row addTarget:target action:@selector(chooseRow:) forControlEvents:UIControlEventTouchUpInside];
        [_background addSubview:row];
        [_rows addObject:row];
        [row release];
    }
    return self;
}

- (void)dealloc
{
    [_captionLabel release];
    [_background release];
    [_rows release];
    [_separators release];
    [super dealloc];
}

- (CGFloat)arrangeInWidth:(CGFloat)width
{
    const CGFloat line = 1 / [UIScreen mainScreen].scale;
    const CGFloat top = kCaptionHeight + kCaptionSpacing;
    _captionLabel.frame = CGRectMake(kRowInset, 0, width - kRowInset * 2, kCaptionHeight);
    CGFloat y = 0;
    for (NSUInteger index = 0; index < [_rows count]; ++index) {
        MHSettingRow* row = [_rows objectAtIndex:index];
        const CGFloat height = [row arrangeInWidth:width];
        row.frame = CGRectMake(0, y, width, height);
        if (index)
            [[_separators objectAtIndex:index - 1] setFrame:CGRectMake(kTextLeft, y, width - kTextLeft, line)];
        y += height;
    }
    _background.frame = CGRectMake(0, top, width, y);
    return top + y;
}

@end

@interface MHSettingsFooter : UIView {
    UIImageView* _mountain;
    UILabel* _nameLabel;
    UILabel* _versionLabel;
    UILabel* _authorLabel;
    UILabel* _noteLabel;
}

- (id)initWithVersion:(NSString*)version note:(NSString*)note;
- (CGFloat)arrangeInWidth:(CGFloat)width;

@end

@implementation MHSettingsFooter

- (id)initWithVersion:(NSString*)version note:(NSString*)note
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _mountain = [[UIImageView alloc] initWithImage:mountainImage()];
    [self addSubview:_mountain];
    _nameLabel = [addLabel(self, @"Matterhorn", lightFont(kNameFontSize), textColor()) retain];
    _versionLabel = [addLabel(self, version, [UIFont systemFontOfSize:kCaptionFontSize], secondaryTextColor()) retain];
    _authorLabel = [addLabel(self, kAuthor, [UIFont systemFontOfSize:kCaptionFontSize], textColor()) retain];
    _noteLabel = [addLabel(self, note, [UIFont systemFontOfSize:kDetailFontSize], secondaryTextColor()) retain];
    _nameLabel.textAlignment = NSTextAlignmentCenter;
    _versionLabel.textAlignment = NSTextAlignmentCenter;
    _authorLabel.textAlignment = NSTextAlignmentCenter;
    _noteLabel.textAlignment = NSTextAlignmentCenter;
    return self;
}

- (void)dealloc
{
    [_mountain release];
    [_nameLabel release];
    [_versionLabel release];
    [_authorLabel release];
    [_noteLabel release];
    [super dealloc];
}

- (CGFloat)arrangeInWidth:(CGFloat)width
{
    const CGSize mountain = _mountain.image.size;
    _mountain.frame = CGRectMake(floorf((width - mountain.width) / 2), 0, mountain.width, mountain.height);
    CGFloat y = mountain.height + kFooterSpacing;
    _nameLabel.frame = CGRectMake(0, y, width, kNameHeight);
    y += kNameHeight;
    _versionLabel.frame = CGRectMake(0, y, width, kCaptionHeight);
    y += kCaptionHeight;
    _authorLabel.frame = CGRectMake(0, y, width, kCaptionHeight);
    y += kCaptionHeight + kFooterSpacing;
    const CGFloat noteHeight = textHeight(_noteLabel, width - kRowInset * 2);
    _noteLabel.frame = CGRectMake(kRowInset, y, width - kRowInset * 2, noteHeight);
    return y + noteHeight;
}

@end

@interface MHSettingsView ()

- (void)chooseRow:(MHSettingRow*)row;
- (void)addMissingSections;

@end

@implementation MHSettingsView

@synthesize target = _target;

+ (CGFloat)columnInsetForWidth:(CGFloat)width
{
    return floorf((width - MIN(kColumnWidth, width - kSideInset * 2)) / 2);
}

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    _cards = [[NSMutableArray alloc] init];
    _scrollView = [[UIScrollView alloc] initWithFrame:self.bounds];
    _scrollView.indicatorStyle = indicatorStyle();
    _scrollView.alwaysBounceVertical = YES;
    [self addSubview:_scrollView];
    return self;
}

- (void)dealloc
{
    [_scrollView release];
    [_cards release];
    [_groups release];
    [_version release];
    [_note release];
    [_footer release];
    [super dealloc];
}

- (CGPoint)contentOffset
{
    return _scrollView.contentOffset;
}

- (void)setContentOffset:(CGPoint)contentOffset
{
    [self addMissingSections];
    [self layoutIfNeeded];
    const CGFloat lowest = MAX(0, _scrollView.contentSize.height - _scrollView.bounds.size.height);
    _scrollView.contentOffset = CGPointMake(0, MAX(0, MIN(contentOffset.y, lowest)));
}

- (void)setGroups:(NSArray*)groups version:(NSString*)version note:(NSString*)note
{
    for (UIView* card in _cards)
        [card removeFromSuperview];
    [_cards removeAllObjects];
    [_footer removeFromSuperview];
    [_footer release];
    _footer = nil;
    [_groups autorelease];
    _groups = [groups copy];
    [_version autorelease];
    _version = [version copy];
    [_note autorelease];
    _note = [note copy];
    _arrangedWidth = 0;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    _scrollView.frame = self.bounds;
    const CGSize size = self.bounds.size;
    if (size.width <= 0 || size.width == _arrangedWidth)
        return;
    _arrangedWidth = size.width;
    const CGFloat x = [MHSettingsView columnInsetForWidth:size.width];
    const CGFloat column = size.width - x * 2;
    CGFloat y = kTopSpacing;
    for (NSUInteger index = 0; index < [_groups count] && (_complete || y < size.height); ++index) {
        if (index == [_cards count]) {
            MHSettingCard* card = [[MHSettingCard alloc] initWithGroup:[_groups objectAtIndex:index] target:self];
            [_scrollView addSubview:card];
            [_cards addObject:card];
            [card release];
        }
        MHSettingCard* card = [_cards objectAtIndex:index];
        const CGFloat height = [card arrangeInWidth:column];
        card.frame = CGRectMake(x, y, column, height);
        y += height + kGroupSpacing;
    }
    if (_complete) {
        if (!_footer) {
            _footer = [[MHSettingsFooter alloc] initWithVersion:_version note:_note];
            [_scrollView addSubview:_footer];
        }
        const CGFloat height = [(MHSettingsFooter*)_footer arrangeInWidth:column];
        _footer.frame = CGRectMake(x, y, column, height);
        y += height + kGroupSpacing;
    } else {
        [self performSelector:@selector(addMissingSections) withObject:nil afterDelay:kSectionDelay inModes:[NSArray arrayWithObject:NSRunLoopCommonModes]];
    }
    _scrollView.contentSize = CGSizeMake(size.width, y);
}

- (void)addMissingSections
{
    if (_complete)
        return;
    _complete = YES;
    _arrangedWidth = 0;
    [self setNeedsLayout];
}

- (CGRect)rectOfSettingWithAction:(SEL)action
{
    for (MHSettingCard* card in _cards) {
        for (MHSettingRow* row in card.rows) {
            if (row.setting.action == action)
                return [self convertRect:row.bounds fromView:row];
        }
    }
    return CGRectZero;
}

- (void)chooseRow:(MHSettingRow*)row
{
    MHSetting* setting = [[row.setting retain] autorelease];
    if (setting.switchable)
        [row toggle];
    [_target performSelector:setting.action withObject:setting];
}

@end
