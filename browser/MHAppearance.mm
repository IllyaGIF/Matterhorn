#import "MHAppearance.h"

@interface NSObject (InputColors)

- (id)textInputTraits;
- (void)setInsertionPointColor:(UIColor*)color;
- (void)setSelectionBarColor:(UIColor*)color;
- (void)setSelectionHighlightColor:(UIColor*)color;
- (void)setSelectionDragDotImage:(UIImage*)image;
- (void)setTintColor:(UIColor*)color;

@end

namespace mh::browser {

namespace {

constexpr CGFloat kGlyphSize = 24;
constexpr CGFloat kGlyphCenter = kGlyphSize / 2;
constexpr CGFloat kGlyphLineWidth = 2;
constexpr CGFloat kSmallGlyphLineWidth = 1.5f;
constexpr CGFloat kCloseGlyphExtent = 6;
constexpr CGFloat kStopGlyphExtent = 9;
constexpr CGFloat kDismissGlyphExtent = 8.5f;
constexpr CGFloat kRoundMarkRadius = 9;
constexpr CGFloat kAddGlyphExtent = 8;
constexpr CGFloat kArrowHalfWidth = 4;
constexpr CGFloat kArrowHalfHeight = 8;
constexpr CGFloat kReloadRadius = 7.5f;
constexpr CGFloat kReloadGap = 0.9f;
constexpr CGFloat kReloadHeadLength = 5;
constexpr CGFloat kReloadHeadHalfWidth = 3.5f;
constexpr CGFloat kMenuDotRadius = 2;
constexpr CGFloat kMenuDotSpacing = 7;
constexpr CGFloat kStarRadius = 9;
constexpr CGFloat kStarInnerShare = 0.42f;
constexpr CGFloat kDragDotSize = 12;
constexpr CGFloat kSelectionAlpha = 0.35f;
constexpr CGFloat kCountFontSize = 12;
constexpr NSUInteger kMaximumShownCount = 99;
constexpr CGFloat kMountainWidth = 96;
constexpr CGFloat kMountainHeight = 72;
constexpr CGFloat kMountainLineWidth = 3;
constexpr CGFloat kFrameCornerRadius = 2.5f;
constexpr CGFloat kChevronWidth = 7;
constexpr CGFloat kChevronHeight = 12;
constexpr CGFloat kPreviewWidth = 60;
constexpr CGFloat kPreviewHeight = 84;
constexpr CGFloat kPreviewCornerRadius = 8;
NSString* const kLightAppearanceKey = @"MatterhornLightAppearance";

CGContextRef beginGlyph(UIColor* color)
{
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(kGlyphSize, kGlyphSize), NO, 0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSetStrokeColorWithColor(context, color.CGColor);
    CGContextSetFillColorWithColor(context, color.CGColor);
    CGContextSetLineWidth(context, kGlyphLineWidth);
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    return context;
}

UIImage* finishGlyph()
{
    UIImage* image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

UIImage* crossImage(CGFloat extent, CGFloat angle, CGFloat lineWidth, UIColor* color)
{
    CGContextRef context = beginGlyph(color);
    CGContextSetLineWidth(context, lineWidth);
    CGContextTranslateCTM(context, kGlyphSize / 2, kGlyphSize / 2);
    CGContextRotateCTM(context, angle);
    CGContextMoveToPoint(context, -extent, 0);
    CGContextAddLineToPoint(context, extent, 0);
    CGContextMoveToPoint(context, 0, -extent);
    CGContextAddLineToPoint(context, 0, extent);
    CGContextStrokePath(context);
    return finishGlyph();
}

bool& lightSelected()
{
    static bool light = [[NSUserDefaults standardUserDefaults] boolForKey:kLightAppearanceKey];
    return light;
}

UIColor* shade(CGFloat dark, CGFloat light)
{
    return [UIColor colorWithWhite:lightSelected() ? light : dark alpha:1];
}

UIImage* arrowImage(CGFloat direction, CGFloat angle, UIColor* color)
{
    CGContextRef context = beginGlyph(color);
    CGContextTranslateCTM(context, kGlyphCenter, kGlyphCenter);
    CGContextRotateCTM(context, angle);
    CGContextTranslateCTM(context, -kGlyphCenter, -kGlyphCenter);
    CGContextMoveToPoint(context, kGlyphCenter - direction * kArrowHalfWidth, kGlyphCenter - kArrowHalfHeight);
    CGContextAddLineToPoint(context, kGlyphCenter + direction * kArrowHalfWidth, kGlyphCenter);
    CGContextAddLineToPoint(context, kGlyphCenter - direction * kArrowHalfWidth, kGlyphCenter + kArrowHalfHeight);
    CGContextStrokePath(context);
    return finishGlyph();
}

void addLines(CGContextRef context, const CGPoint* points, size_t count)
{
    CGContextMoveToPoint(context, points[0].x, points[0].y);
    for (size_t index = 1; index < count; ++index)
        CGContextAddLineToPoint(context, points[index].x, points[index].y);
}

UIBezierPath* beginOutline(UIColor* color)
{
    beginGlyph(color);
    UIBezierPath* path = [UIBezierPath bezierPath];
    path.lineWidth = kSmallGlyphLineWidth;
    path.lineCapStyle = kCGLineCapRound;
    path.lineJoinStyle = kCGLineJoinRound;
    return path;
}

template <size_t count>
void addLines(UIBezierPath* path, const CGPoint (&points)[count], bool closed = false)
{
    [path moveToPoint:points[0]];
    for (size_t index = 1; index < count; ++index)
        [path addLineToPoint:points[index]];
    if (closed)
        [path closePath];
}

void addFrame(UIBezierPath* path, CGRect frame)
{
    [path appendPath:[UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:kFrameCornerRadius]];
}

void addCircle(UIBezierPath* path, CGFloat x, CGFloat y, CGFloat radius)
{
    [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x - radius, y - radius, radius * 2, radius * 2)]];
}

UIImage* finishOutline(UIBezierPath* path)
{
    [path stroke];
    return finishGlyph();
}

}

bool lightAppearance()
{
    return lightSelected();
}

void setLightAppearance(bool light)
{
    lightSelected() = light;
    [[NSUserDefaults standardUserDefaults] setBool:light forKey:kLightAppearanceKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

UIScrollViewIndicatorStyle indicatorStyle()
{
    return lightSelected() ? UIScrollViewIndicatorStyleBlack : UIScrollViewIndicatorStyleWhite;
}

UIKeyboardAppearance keyboardAppearance()
{
    return lightSelected() ? UIKeyboardAppearanceDefault : UIKeyboardAppearanceAlert;
}

UIFont* lightFont(CGFloat size)
{
    UIFont* font = [UIFont fontWithName:@"HelveticaNeue-Light" size:size];
    return font ? font : [UIFont systemFontOfSize:size];
}

UIColor* baseColor()
{
    return shade(0, 1);
}

UIColor* textColor()
{
    return shade(1, 0);
}

UIColor* barColor()
{
    return shade(0.11f, 0.93f);
}

UIColor* raisedColor()
{
    return shade(0.22f, 0.86f);
}

UIColor* groupColor()
{
    return shade(0.15f, 0.95f);
}

UIColor* secondaryTextColor()
{
    return shade(0.68f, 0.38f);
}

UIColor* disabledColor()
{
    return shade(0.35f, 0.72f);
}

UIColor* privateColor()
{
    return shade(0.25f, 0.82f);
}

UIColor* raisedPrivateColor()
{
    return shade(0.38f, 0.76f);
}

void useNeutralInputColors(UITextField* field)
{
    if ([field respondsToSelector:@selector(setTintColor:)]) {
        [field setTintColor:textColor()];
        return;
    }
    if (![field respondsToSelector:@selector(textInputTraits)])
        return;
    id traits = [field textInputTraits];
    if ([traits respondsToSelector:@selector(setInsertionPointColor:)])
        [traits setInsertionPointColor:textColor()];
    if ([traits respondsToSelector:@selector(setSelectionBarColor:)])
        [traits setSelectionBarColor:textColor()];
    if ([traits respondsToSelector:@selector(setSelectionHighlightColor:)])
        [traits setSelectionHighlightColor:[textColor() colorWithAlphaComponent:kSelectionAlpha]];
    if ([traits respondsToSelector:@selector(setSelectionDragDotImage:)]) {
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(kDragDotSize, kDragDotSize), NO, 0);
        [textColor() setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, kDragDotSize, kDragDotSize)] fill];
        [traits setSelectionDragDotImage:UIGraphicsGetImageFromCurrentImageContext()];
        UIGraphicsEndImageContext();
    }
}

UIImage* maskGlyph(UIColor* color)
{
    beginGlyph(color);
    UIBezierPath* mask = [UIBezierPath bezierPath];
    [mask moveToPoint:CGPointMake(2.5f, 8)];
    [mask addCurveToPoint:CGPointMake(12, 9) controlPoint1:CGPointMake(6, 6.5f) controlPoint2:CGPointMake(9.5f, 7)];
    [mask addCurveToPoint:CGPointMake(21.5f, 8) controlPoint1:CGPointMake(14.5f, 7) controlPoint2:CGPointMake(18, 6.5f)];
    [mask addCurveToPoint:CGPointMake(16.5f, 17) controlPoint1:CGPointMake(21.5f, 13.5f) controlPoint2:CGPointMake(20, 17)];
    [mask addCurveToPoint:CGPointMake(12, 14) controlPoint1:CGPointMake(14, 17) controlPoint2:CGPointMake(13.5f, 14)];
    [mask addCurveToPoint:CGPointMake(7.5f, 17) controlPoint1:CGPointMake(10.5f, 14) controlPoint2:CGPointMake(10, 17)];
    [mask addCurveToPoint:CGPointMake(2.5f, 8) controlPoint1:CGPointMake(4, 17) controlPoint2:CGPointMake(2.5f, 13.5f)];
    [mask closePath];
    [mask appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(5.5f, 10.5f, 4.5f, 3)]];
    [mask appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(14, 10.5f, 4.5f, 3)]];
    mask.usesEvenOddFillRule = YES;
    [mask fill];
    return finishGlyph();
}

UIImage* closeGlyph(UIColor* color)
{
    return crossImage(kCloseGlyphExtent, static_cast<CGFloat>(M_PI_4), kSmallGlyphLineWidth, color);
}

UIImage* stopGlyph(UIColor* color)
{
    return crossImage(kStopGlyphExtent, static_cast<CGFloat>(M_PI_4), kGlyphLineWidth, color);
}

UIImage* backGlyph(UIColor* color)
{
    return arrowImage(-1, 0, color);
}

UIImage* forwardGlyph(UIColor* color)
{
    return arrowImage(1, 0, color);
}

UIImage* upGlyph(UIColor* color)
{
    return arrowImage(-1, static_cast<CGFloat>(M_PI_2), color);
}

UIImage* downGlyph(UIColor* color)
{
    return arrowImage(1, static_cast<CGFloat>(M_PI_2), color);
}

UIImage* reloadGlyph(UIColor* color)
{
    CGContextRef context = beginGlyph(color);
    CGContextSetLineCap(context, kCGLineCapButt);
    CGContextAddArc(context, kGlyphCenter, kGlyphCenter, kReloadRadius, 0, static_cast<CGFloat>(M_PI) * 2 - kReloadGap, 0);
    CGContextStrokePath(context);
    CGContextTranslateCTM(context, kGlyphCenter, kGlyphCenter);
    CGContextRotateCTM(context, -kReloadGap);
    CGContextMoveToPoint(context, kReloadRadius, kReloadHeadLength);
    CGContextAddLineToPoint(context, kReloadRadius - kReloadHeadHalfWidth, 0);
    CGContextAddLineToPoint(context, kReloadRadius + kReloadHeadHalfWidth, 0);
    CGContextClosePath(context);
    CGContextFillPath(context);
    return finishGlyph();
}

UIImage* addGlyph(UIColor* color)
{
    return crossImage(kAddGlyphExtent, 0, kGlyphLineWidth, color);
}

UIImage* contrastGlyph(UIColor* color)
{
    beginGlyph(color);
    UIBezierPath* ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, 3, 18, 18)];
    ring.lineWidth = kSmallGlyphLineWidth;
    [ring stroke];
    UIBezierPath* half = [UIBezierPath bezierPathWithArcCenter:CGPointMake(12, 12) radius:9 startAngle:static_cast<CGFloat>(-M_PI_2) endAngle:static_cast<CGFloat>(M_PI_2) clockwise:YES];
    [half closePath];
    [half fill];
    return finishGlyph();
}

UIImage* menuGlyph(UIColor* color)
{
    CGContextRef context = beginGlyph(color);
    for (int index = -1; index <= 1; ++index) {
        const CGFloat x = kGlyphSize / 2 + index * kMenuDotSpacing;
        CGContextFillEllipseInRect(context, CGRectMake(x - kMenuDotRadius, kGlyphSize / 2 - kMenuDotRadius, kMenuDotRadius * 2, kMenuDotRadius * 2));
    }
    return finishGlyph();
}

UIImage* lockGlyph(UIColor* color, bool closed)
{
    CGContextRef context = beginGlyph(color);
    CGContextSetLineWidth(context, kSmallGlyphLineWidth);
    CGContextFillRect(context, CGRectMake(7, 11, 10, 8));
    const CGFloat shackleTop = closed ? 8.5f : 6.5f;
    CGContextMoveToPoint(context, 9, 11);
    CGContextAddLineToPoint(context, 9, shackleTop);
    CGContextAddArc(context, kGlyphCenter, shackleTop, 3, static_cast<CGFloat>(M_PI), 0, 0);
    if (closed)
        CGContextAddLineToPoint(context, 15, 11);
    CGContextStrokePath(context);
    return finishGlyph();
}

UIImage* starGlyph(UIColor* color, bool filled)
{
    CGContextRef context = beginGlyph(color);
    CGContextSetLineWidth(context, kSmallGlyphLineWidth);
    const CGFloat centerY = kGlyphCenter + kStarRadius * (1 - cosf(static_cast<float>(M_PI) / 5)) / 2;
    for (int point = 0; point < 10; ++point) {
        const CGFloat radius = point % 2 ? kStarRadius * kStarInnerShare : kStarRadius;
        const CGFloat angle = static_cast<CGFloat>(M_PI) * (static_cast<CGFloat>(point) / 5 - 0.5f);
        const CGFloat x = kGlyphSize / 2 + radius * cosf(static_cast<float>(angle));
        const CGFloat y = centerY + radius * sinf(static_cast<float>(angle));
        if (point)
            CGContextAddLineToPoint(context, x, y);
        else
            CGContextMoveToPoint(context, x, y);
    }
    CGContextClosePath(context);
    CGContextDrawPath(context, filled ? kCGPathFillStroke : kCGPathStroke);
    return finishGlyph();
}

UIImage* tabCountGlyph(UIColor* color, NSUInteger count)
{
    beginGlyph(color);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 3, kGlyphSize - 6, kGlyphSize - 6) cornerRadius:4] stroke];
    UIFont* font = [UIFont boldSystemFontOfSize:kCountFontSize];
    NSString* text = [NSString stringWithFormat:@"%lu", static_cast<unsigned long>(MIN(count, kMaximumShownCount))];
    const CGFloat top = roundf(static_cast<float>((kGlyphCenter - font.ascender + font.capHeight / 2) * 2)) / 2;
    [text drawInRect:CGRectMake(0, top, kGlyphSize, font.lineHeight) withFont:font lineBreakMode:NSLineBreakByClipping alignment:NSTextAlignmentCenter];
    return finishGlyph();
}

UIImage* checkGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    path.lineWidth = kGlyphLineWidth;
    addLines(path, { { 4.5f, 12.5f }, { 9.5f, 17.5f }, { 19.5f, 6.5f } });
    return finishOutline(path);
}

UIImage* roundMarkGlyph(bool selected)
{
    UIBezierPath* ring = beginOutline(selected ? textColor() : secondaryTextColor());
    addCircle(ring, kGlyphCenter, kGlyphCenter, kRoundMarkRadius);
    if (!selected)
        return finishOutline(ring);
    [ring fill];
    [ring stroke];
    [baseColor() setStroke];
    UIBezierPath* mark = [UIBezierPath bezierPath];
    mark.lineWidth = kGlyphLineWidth;
    mark.lineCapStyle = kCGLineCapRound;
    mark.lineJoinStyle = kCGLineJoinRound;
    addLines(mark, { { 7.8f, 12.3f }, { 10.8f, 15.3f }, { 16.4f, 8.8f } });
    return finishOutline(mark);
}

UIImage* chevronGlyph(UIColor* color)
{
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(kChevronWidth, kChevronHeight), NO, 0);
    [color setStroke];
    UIBezierPath* path = [UIBezierPath bezierPath];
    path.lineWidth = kSmallGlyphLineWidth;
    path.lineCapStyle = kCGLineCapRound;
    path.lineJoinStyle = kCGLineJoinRound;
    addLines(path, { { 1, 1 }, { 6, 6 }, { 1, 11 } });
    return finishOutline(path);
}

UIImage* searchGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addCircle(path, 10.5f, 10.5f, 6.5f);
    addLines(path, { { 15.3f, 15.3f }, { 20.5f, 20.5f } });
    return finishOutline(path);
}

UIImage* homeGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addLines(path, { { 3, 11.5f }, { 12, 3.5f }, { 21, 11.5f } });
    addLines(path, { { 5.5f, 9.5f }, { 5.5f, 20 }, { 18.5f, 20 }, { 18.5f, 9.5f } });
    addLines(path, { { 9.5f, 20 }, { 9.5f, 14 }, { 14.5f, 14 }, { 14.5f, 20 } });
    return finishOutline(path);
}

UIImage* globeGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addCircle(path, kGlyphCenter, kGlyphCenter, 9);
    [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(8, 3, 8, 18)]];
    addLines(path, { { 3, 12 }, { 21, 12 } });
    return finishOutline(path);
}

UIImage* barsGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addFrame(path, CGRectMake(5, 3, 14, 18));
    addLines(path, { { 5, 7.5f }, { 19, 7.5f } });
    addLines(path, { { 5, 16.5f }, { 19, 16.5f } });
    return finishOutline(path);
}

UIImage* textSizeGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addLines(path, { { 2, 19 }, { 5.5f, 10.5f }, { 9, 19 } });
    addLines(path, { { 3.2f, 16.2f }, { 7.8f, 16.2f } });
    addLines(path, { { 10.5f, 19 }, { 16.2f, 5 }, { 22, 19 } });
    addLines(path, { { 12.4f, 14.5f }, { 20.1f, 14.5f } });
    return finishOutline(path);
}

UIImage* shieldGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    [path moveToPoint:CGPointMake(12, 3)];
    [path addLineToPoint:CGPointMake(19.5f, 5.5f)];
    [path addLineToPoint:CGPointMake(19.5f, 11.5f)];
    [path addCurveToPoint:CGPointMake(12, 21) controlPoint1:CGPointMake(19.5f, 16) controlPoint2:CGPointMake(16.5f, 19.5f)];
    [path addCurveToPoint:CGPointMake(4.5f, 11.5f) controlPoint1:CGPointMake(7.5f, 19.5f) controlPoint2:CGPointMake(4.5f, 16)];
    [path addLineToPoint:CGPointMake(4.5f, 5.5f)];
    [path closePath];
    addLines(path, { { 8.5f, 11.8f }, { 11.2f, 14.5f }, { 15.7f, 9.2f } });
    return finishOutline(path);
}

UIImage* popupGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addFrame(path, CGRectMake(8, 3.5f, 13, 11));
    addLines(path, { { 5, 9.5f }, { 3, 9.5f }, { 3, 20.5f }, { 16, 20.5f }, { 16, 17.5f } });
    addLines(path, { { 12.3f, 6.8f }, { 16.7f, 11.2f } });
    addLines(path, { { 16.7f, 6.8f }, { 12.3f, 11.2f } });
    return finishOutline(path);
}

UIImage* desktopGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addFrame(path, CGRectMake(3, 4, 18, 12.5f));
    addLines(path, { { 12, 16.5f }, { 12, 20 } });
    addLines(path, { { 8, 20 }, { 16, 20 } });
    return finishOutline(path);
}

UIImage* pictureGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addFrame(path, CGRectMake(3, 4.5f, 18, 15));
    addCircle(path, 8.2f, 9.5f, 1.7f);
    addLines(path, { { 5, 19 }, { 13.8f, 10.5f }, { 21, 17.2f } });
    return finishOutline(path);
}

UIImage* codeGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addLines(path, { { 7.5f, 7 }, { 2.5f, 12 }, { 7.5f, 17 } });
    addLines(path, { { 16.5f, 7 }, { 21.5f, 12 }, { 16.5f, 17 } });
    addLines(path, { { 13.8f, 5 }, { 10.2f, 19 } });
    return finishOutline(path);
}

UIImage* clockGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addCircle(path, kGlyphCenter, kGlyphCenter, 9);
    addLines(path, { { 12, 6.5f }, { 12, 12 }, { 16, 14.3f } });
    return finishOutline(path);
}

UIImage* trashGlyph(UIColor* color)
{
    UIBezierPath* path = beginOutline(color);
    addLines(path, { { 4, 6.5f }, { 20, 6.5f } });
    addLines(path, { { 9, 6.5f }, { 9, 3.5f }, { 15, 3.5f }, { 15, 6.5f } });
    addLines(path, { { 6, 6.5f }, { 7, 20.5f }, { 17, 20.5f }, { 18, 6.5f } });
    addLines(path, { { 10.3f, 10.5f }, { 10.5f, 16.5f } });
    addLines(path, { { 13.7f, 10.5f }, { 13.5f, 16.5f } });
    return finishOutline(path);
}

UIImage* mountainImage()
{
    static const CGPoint outline[] = { { 4, 68 }, { 34, 28 }, { 41, 9 }, { 50, 4 }, { 57, 17 }, { 64, 33 }, { 92, 68 } };
    static const CGPoint snow[] = { { 34, 28 }, { 43, 34 }, { 49, 27 }, { 56, 37 }, { 64, 33 } };
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(kMountainWidth, kMountainHeight), NO, 0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSetStrokeColorWithColor(context, textColor().CGColor);
    CGContextSetLineWidth(context, kMountainLineWidth);
    CGContextSetLineCap(context, kCGLineCapRound);
    CGContextSetLineJoin(context, kCGLineJoinRound);
    addLines(context, outline, sizeof(outline) / sizeof(outline[0]));
    addLines(context, snow, sizeof(snow) / sizeof(snow[0]));
    CGContextStrokePath(context);
    UIImage* image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

void setDismissGlyphExtent(UIButton* button, CGFloat extent)
{
    const CGFloat angle = static_cast<CGFloat>(M_PI_4);
    [button setImage:crossImage(extent, angle, kSmallGlyphLineWidth, textColor()) forState:UIControlStateNormal];
    [button setImage:crossImage(extent, angle, kSmallGlyphLineWidth, secondaryTextColor()) forState:UIControlStateHighlighted];
}

UIButton* dismissButton(id target, SEL action)
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    setDismissGlyphExtent(button, kDismissGlyphExtent);
    button.accessibilityLabel = NSLocalizedString(@"Done", nil);
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

UIImage* appearancePreview(bool light)
{
    const CGFloat shade = light ? 1 : 0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(kPreviewWidth, kPreviewHeight), NO, 0);
    UIBezierPath* screen = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(CGRectMake(0, 0, kPreviewWidth, kPreviewHeight), 1, 1) cornerRadius:kPreviewCornerRadius];
    [[UIColor colorWithWhite:shade alpha:1] setFill];
    [screen fill];
    [secondaryTextColor() setStroke];
    screen.lineWidth = kSmallGlyphLineWidth;
    [screen stroke];
    [[UIColor colorWithWhite:light ? 0.86f : 0.22f alpha:1] setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(8, 9, kPreviewWidth - 16, 10) cornerRadius:5] fill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(8, 50, kPreviewWidth - 16, 24) cornerRadius:4] fill];
    [[UIColor colorWithWhite:1 - shade alpha:1] setFill];
    UIRectFill(CGRectMake(8, 27, kPreviewWidth - 28, 3));
    UIRectFill(CGRectMake(8, 34, kPreviewWidth - 16, 2));
    UIRectFill(CGRectMake(8, 40, kPreviewWidth - 22, 2));
    UIImage* image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

}
