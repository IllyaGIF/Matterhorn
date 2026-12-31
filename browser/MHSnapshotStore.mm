#import "MHSnapshotStore.h"

#import "MHTab.h"
#import "MHTabList.h"

namespace {

constexpr CGFloat kCompressionQuality = 0.7f;
constexpr NSUInteger kMaximumImagesInMemory = 12;
NSString* const kSnapshotExtension = @"jpg";

NSString* uniqueName()
{
    CFUUIDRef identifier = CFUUIDCreate(kCFAllocatorDefault);
    CFStringRef text = CFUUIDCreateString(kCFAllocatorDefault, identifier);
    CFRelease(identifier);
    return [(NSString*)text autorelease];
}

}

@interface MHSnapshotStore ()

- (NSString*)pathForName:(NSString*)name;

@end

@implementation MHSnapshotStore

- (id)initWithDirectory:(NSString*)directory
{
    self = [super init];
    if (self) {
        _directory = [directory copy];
        _images = [[NSCache alloc] init];
        _images.countLimit = kMaximumImagesInMemory;
        _queue = dispatch_queue_create("matterhorn.tabs.snapshots", NULL);
        dispatch_set_target_queue(_queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
    }
    return self;
}

- (void)dealloc
{
    dispatch_release(_queue);
    [_images release];
    [_directory release];
    [super dealloc];
}

- (NSString*)pathForName:(NSString*)name
{
    return [[_directory stringByAppendingPathComponent:[name lastPathComponent]] stringByAppendingPathExtension:kSnapshotExtension];
}

- (void)keepSnapshot:(UIImage*)image ofTab:(MHTab*)tab
{
    if (!image)
        return;
    if (!tab.snapshotName)
        tab.snapshotName = uniqueName();
    [_images setObject:image forKey:tab.snapshotName];
    if (tab.confidential)
        return;
    NSString* path = [self pathForName:tab.snapshotName];
    NSString* directory = _directory;
    dispatch_async(_queue, ^{
        NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
        NSError* error = nil;
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        if (![UIImageJPEGRepresentation(image, kCompressionQuality) writeToFile:path options:NSDataWritingAtomic error:&error])
            NSLog(@"Matterhorn could not save a tab snapshot: %@", error);
        [pool release];
    });
}

- (UIImage*)snapshotOfTab:(MHTab*)tab
{
    if (!tab.snapshotName)
        return nil;
    UIImage* image = [_images objectForKey:tab.snapshotName];
    if (image)
        return image;
    image = [UIImage imageWithContentsOfFile:[self pathForName:tab.snapshotName]];
    if (image)
        [_images setObject:image forKey:tab.snapshotName];
    return image;
}

- (void)removeSnapshotsExceptInTabList:(MHTabList*)tabList
{
    NSMutableSet* wanted = [NSMutableSet set];
    for (NSArray* tabs in [NSArray arrayWithObjects:tabList.tabs, tabList.closedTabs, nil]) {
        for (MHTab* tab in tabs) {
            if (tab.snapshotName)
                [wanted addObject:[[self pathForName:tab.snapshotName] lastPathComponent]];
        }
    }
    NSString* directory = _directory;
    dispatch_async(_queue, ^{
        NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
        NSFileManager* files = [NSFileManager defaultManager];
        for (NSString* name in [files contentsOfDirectoryAtPath:directory error:NULL]) {
            if ([[name pathExtension] isEqualToString:kSnapshotExtension] && ![wanted containsObject:name])
                [files removeItemAtPath:[directory stringByAppendingPathComponent:name] error:NULL];
        }
        [pool release];
    });
}

@end
