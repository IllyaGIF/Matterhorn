#import <Foundation/Foundation.h>

#include "host_blocker.h"

@interface MHContentBlocker : NSObject {
    mh::app::HostBlocker* _hosts;
    NSMutableArray* _allowedSites;
    BOOL _enabled;
}

@property (nonatomic, assign, getter=isEnabled) BOOL enabled;

- (id)initWithPath:(NSString*)path;
- (mh::net::RequestFilter*)requestFilter;
- (BOOL)blocksOnAddress:(NSString*)address;
- (void)setBlocks:(BOOL)blocks onAddress:(NSString*)address;

@end
