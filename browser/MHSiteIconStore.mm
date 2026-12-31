#import "MHSiteIconStore.h"

#import <ImageIO/ImageIO.h>

#include "image/image.h"

NSString* const MHSiteIconStoreDidChangeNotification = @"MHSiteIconStoreDidChange";

namespace {

constexpr CGFloat kIconSide = 48;
constexpr CGFloat kSmallIconShare = 0.62f;
constexpr NSUInteger kMaximumIconsInMemory = 60;
constexpr NSUInteger kMaximumStoredIcons = 200;
constexpr NSTimeInterval kIconLifetime = 7 * 24 * 60 * 60;
constexpr mh::u32 kMaximumSourceSide = 2048;
constexpr size_t kBytesPerPixel = 4;
NSString* const kIconExtension = @"png";

NSString* pathOfSite(NSString* site, NSString* directory)
{
    NSString* name = [site stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    return [[directory stringByAppendingPathComponent:name] stringByAppendingPathExtension:kIconExtension];
}

void releasePixels(void*, const void* data, size_t)
{
    mh::image::Bitmap bitmap { static_cast<mh::u32*>(const_cast<void*>(data)), 0, 0 };
    mh::image::releaseBitmap(bitmap);
}

CGImageRef createImageFromBitmap(const mh::image::Bitmap& bitmap)
{
    const size_t rowBytes = bitmap.width * kBytesPerPixel;
    CGDataProviderRef provider = CGDataProviderCreateWithData(nullptr, bitmap.pixels, rowBytes * bitmap.height, &releasePixels);
    CGColorSpaceRef colors = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(bitmap.width, bitmap.height, 8, kBytesPerPixel * 8, rowBytes, colors,
        static_cast<CGBitmapInfo>(kCGImageAlphaPremultipliedFirst) | kCGBitmapByteOrder32Little, provider, nullptr, true, kCGRenderingIntentDefault);
    CGColorSpaceRelease(colors);
    CGDataProviderRelease(provider);
    return image;
}

CGImageRef createLargestImage(NSData* data)
{
#if __IPHONE_OS_VERSION_MIN_REQUIRED < 40000
    if (&CGImageSourceCreateWithData == nullptr)
        return CGImageRetain([UIImage imageWithData:data].CGImage);
#endif
    CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)data, nullptr);
    if (!source)
        return nullptr;
    CGImageRef largest = nullptr;
    const size_t count = CGImageSourceGetCount(source);
    for (size_t index = 0; index < count; ++index) {
        CGImageRef image = CGImageSourceCreateImageAtIndex(source, index, nullptr);
        if (image && (!largest || CGImageGetWidth(image) > CGImageGetWidth(largest))) {
            CGImageRelease(largest);
            largest = image;
        } else {
            CGImageRelease(image);
        }
    }
    CFRelease(source);
    return largest;
}

CGImageRef createImageFromData(NSData* data)
{
    const mh::u8* bytes = static_cast<const mh::u8*>([data bytes]);
    if (mh::image::sniffImageFormat(bytes, [data length]) == mh::image::ImageFormat::Unknown)
        return createLargestImage(data);
    mh::image::ImageInfo info;
    mh::image::Bitmap bitmap;
    if (!mh::image::readImageInfo(bytes, [data length], info) || info.width > kMaximumSourceSide || info.height > kMaximumSourceSide
        || !mh::image::decodeImage(bytes, [data length], info, 0, bitmap))
        return nullptr;
    return createImageFromBitmap(bitmap);
}

UIImage* iconFromData(NSData* data, CGFloat scale)
{
    CGImageRef image = createImageFromData(data);
    if (!image)
        return nil;
    const CGFloat width = CGImageGetWidth(image);
    const CGFloat height = CGImageGetHeight(image);
    const CGFloat longest = MAX(width, height);
    const CGFloat side = kIconSide * (longest < kIconSide * scale / 2 ? kSmallIconShare : 1);
    const CGSize size = CGSizeMake(side * width / longest, side * height / longest);
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(kIconSide, kIconSide), YES, scale);
    [[UIColor whiteColor] setFill];
    UIRectFill(CGRectMake(0, 0, kIconSide, kIconSide));
    CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
    [[UIImage imageWithCGImage:image] drawInRect:CGRectMake((kIconSide - size.width) / 2, (kIconSide - size.height) / 2, size.width, size.height)];
    UIImage* icon = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    CGImageRelease(image);
    return icon;
}

NSDate* modificationDate(NSString* path)
{
    return [[[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL] fileModificationDate];
}

void removeOldestIcons(NSString* directory)
{
    NSFileManager* files = [NSFileManager defaultManager];
    NSArray* names = [files contentsOfDirectoryAtPath:directory error:NULL];
    if ([names count] <= kMaximumStoredIcons)
        return;
    NSMutableDictionary* dates = [NSMutableDictionary dictionaryWithCapacity:[names count]];
    for (NSString* name in names) {
        NSDate* date = modificationDate([directory stringByAppendingPathComponent:name]);
        [dates setObject:date ? date : [NSDate distantPast] forKey:name];
    }
    NSArray* oldestFirst = [dates keysSortedByValueUsingSelector:@selector(compare:)];
    for (NSString* name in [oldestFirst subarrayWithRange:NSMakeRange(0, [names count] - kMaximumStoredIcons)])
        [files removeItemAtPath:[directory stringByAppendingPathComponent:name] error:NULL];
}

}

@interface MHSiteIconStore ()

- (void)loadIconOfSite:(NSString*)site;
- (void)showIcon:(UIImage*)icon ofSite:(NSString*)site;

@end

@implementation MHSiteIconStore

+ (MHSiteIconStore*)sharedStore
{
    static MHSiteIconStore* store;
    if (!store)
        store = [[self alloc] init];
    return store;
}

+ (NSString*)siteOfAddress:(NSString*)address
{
    NSString* host = [[[NSURL URLWithString:address] host] lowercaseString];
    return [host hasPrefix:@"www."] ? [host substringFromIndex:4] : host;
}

- (id)init
{
    self = [super init];
    if (!self)
        return nil;
    NSString* caches = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) objectAtIndex:0];
    _directory = [[[caches stringByAppendingPathComponent:@"Matterhorn"] stringByAppendingPathComponent:@"Icons"] copy];
    _icons = [[NSCache alloc] init];
    _icons.countLimit = kMaximumIconsInMemory;
    _missingSites = [[NSMutableSet alloc] init];
    _loadingSites = [[NSMutableSet alloc] init];
    _requestedSites = [[NSMutableSet alloc] init];
    _queue = dispatch_queue_create("matterhorn.sites.icons", NULL);
    dispatch_set_target_queue(_queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
    return self;
}

- (void)dealloc
{
    dispatch_release(_queue);
    [_directory release];
    [_icons release];
    [_missingSites release];
    [_loadingSites release];
    [_requestedSites release];
    [super dealloc];
}

- (UIImage*)iconOfAddress:(NSString*)address
{
    NSString* site = [MHSiteIconStore siteOfAddress:address];
    if (![site length])
        return nil;
    UIImage* icon = [_icons objectForKey:site];
    if (!icon && ![_missingSites containsObject:site] && ![_loadingSites containsObject:site])
        [self loadIconOfSite:site];
    return icon;
}

- (void)loadIconOfSite:(NSString*)site
{
    [_loadingSites addObject:site];
    const CGFloat scale = [UIScreen mainScreen].scale;
    NSString* path = pathOfSite(site, _directory);
    dispatch_async(_queue, ^{
        NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
        UIImage* stored = [UIImage imageWithData:[NSData dataWithContentsOfFile:path]];
        UIImage* icon = stored ? [UIImage imageWithCGImage:stored.CGImage scale:scale orientation:UIImageOrientationUp] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![_loadingSites containsObject:site])
                return;
            [_loadingSites removeObject:site];
            if (icon)
                [self showIcon:icon ofSite:site];
            else
                [_missingSites addObject:site];
        });
        [pool release];
    });
}

- (void)showIcon:(UIImage*)icon ofSite:(NSString*)site
{
    [_loadingSites removeObject:site];
    [_missingSites removeObject:site];
    [_icons setObject:icon forKey:site];
    [[NSNotificationCenter defaultCenter] postNotificationName:MHSiteIconStoreDidChangeNotification object:self];
}

- (BOOL)requestsIconOfAddress:(NSString*)address
{
    NSString* site = [MHSiteIconStore siteOfAddress:address];
    if (![site length] || [_requestedSites containsObject:site])
        return NO;
    [_requestedSites addObject:site];
    NSDate* date = modificationDate(pathOfSite(site, _directory));
    return !date || -[date timeIntervalSinceNow] > kIconLifetime;
}

- (void)keepIconData:(NSData*)data ofAddress:(NSString*)address
{
    NSString* site = [MHSiteIconStore siteOfAddress:address];
    if (![site length] || ![_requestedSites containsObject:site])
        return;
    const CGFloat scale = [UIScreen mainScreen].scale;
    NSString* directory = _directory;
    dispatch_async(_queue, ^{
        NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
        UIImage* icon = iconFromData(data, scale);
        if (icon) {
            NSError* error = nil;
            [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
            if (![UIImagePNGRepresentation(icon) writeToFile:pathOfSite(site, directory) options:NSDataWritingAtomic error:&error])
                NSLog(@"Matterhorn could not save a site icon: %@", error);
            removeOldestIcons(directory);
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([_requestedSites containsObject:site])
                    [self showIcon:icon ofSite:site];
            });
        }
        [pool release];
    });
}

- (void)removeIconsExceptOfAddresses:(NSArray*)addresses
{
    NSMutableSet* kept = [NSMutableSet set];
    for (NSString* address in addresses) {
        NSString* site = [MHSiteIconStore siteOfAddress:address];
        if ([site length])
            [kept addObject:[pathOfSite(site, _directory) lastPathComponent]];
    }
    [_icons removeAllObjects];
    [_missingSites removeAllObjects];
    [_loadingSites removeAllObjects];
    [_requestedSites removeAllObjects];
    NSString* directory = _directory;
    dispatch_async(_queue, ^{
        NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
        NSFileManager* files = [NSFileManager defaultManager];
        for (NSString* name in [files contentsOfDirectoryAtPath:directory error:NULL]) {
            if (![kept containsObject:name])
                [files removeItemAtPath:[directory stringByAppendingPathComponent:name] error:NULL];
        }
        [pool release];
    });
}

@end
