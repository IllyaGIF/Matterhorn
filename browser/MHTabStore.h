#import <Foundation/Foundation.h>

@class MHTabList;

@interface MHTabStore : NSObject {
    NSString* _path;
    dispatch_queue_t _queue;
}

- (id)initWithPath:(NSString*)path;
- (MHTabList*)loadTabList;
- (void)saveTabList:(MHTabList*)tabList;
- (void)waitUntilSaved;

@end
