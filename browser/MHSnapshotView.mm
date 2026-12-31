#import "MHSnapshotView.h"

#import <QuartzCore/QuartzCore.h>

@interface MHSnapshotView ()

- (void)fitImageToTop;

@end

@implementation MHSnapshotView

- (void)setImage:(UIImage*)image
{
    [super setImage:image];
    [self fitImageToTop];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    [self fitImageToTop];
}

- (void)fitImageToTop
{
    const CGSize size = self.bounds.size;
    const CGSize image = self.image.size;
    if (size.width <= 0 || size.height <= 0 || image.width <= 0 || image.height <= 0)
        return;
    const CGFloat shownHeight = image.width * size.height / size.width / image.height;
    self.layer.contentsRect = shownHeight <= 1 ? CGRectMake(0, 0, 1, shownHeight) : CGRectMake(0, 0, 1 / shownHeight, 1);
}

@end
