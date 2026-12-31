#import "MHTabStore.h"

#import "MHTabList.h"

@implementation MHTabStore

- (id)initWithPath:(NSString*)path
{
    self = [super init];
    if (self) {
        _path = [path copy];
        _queue = dispatch_queue_create("matterhorn.tabs.store", NULL);
    }
    return self;
}

- (void)dealloc
{
    dispatch_release(_queue);
    [_path release];
    [super dealloc];
}

- (MHTabList*)loadTabList
{
    NSData* data = [NSData dataWithContentsOfFile:_path];
    id propertyList = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL] : nil;
    return [[[MHTabList alloc] initWithPropertyList:propertyList] autorelease];
}

- (void)saveTabList:(MHTabList*)tabList
{
    NSDictionary* propertyList = [tabList propertyList];
    NSString* path = _path;
    dispatch_async(_queue, ^{
        NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
        NSError* error = nil;
        NSData* data = [NSPropertyListSerialization dataWithPropertyList:propertyList format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
        [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
        if (!data || ![data writeToFile:path options:NSDataWritingAtomic error:&error])
            NSLog(@"Matterhorn could not save tabs: %@", error);
        [pool release];
    });
}

- (void)waitUntilSaved
{
    dispatch_sync(_queue, ^{});
}

@end
