#import <UIKit/UIKit.h>

@class MHTab;
@class MHTabList;

@interface MHSnapshotStore : NSObject {
    NSString* _directory;
    NSCache* _images;
    dispatch_queue_t _queue;
}

- (id)initWithDirectory:(NSString*)directory;
- (void)keepSnapshot:(UIImage*)image ofTab:(MHTab*)tab;
- (UIImage*)snapshotOfTab:(MHTab*)tab;
- (void)removeSnapshotsExceptInTabList:(MHTabList*)tabList;

@end
