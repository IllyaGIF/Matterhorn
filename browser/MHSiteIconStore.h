#import <UIKit/UIKit.h>

extern NSString* const MHSiteIconStoreDidChangeNotification;

@interface MHSiteIconStore : NSObject {
    NSString* _directory;
    NSCache* _icons;
    NSMutableSet* _missingSites;
    NSMutableSet* _loadingSites;
    NSMutableSet* _requestedSites;
    dispatch_queue_t _queue;
}

+ (MHSiteIconStore*)sharedStore;
+ (NSString*)siteOfAddress:(NSString*)address;
- (UIImage*)iconOfAddress:(NSString*)address;
- (BOOL)requestsIconOfAddress:(NSString*)address;
- (void)keepIconData:(NSData*)data ofAddress:(NSString*)address;
- (void)removeIconsExceptOfAddresses:(NSArray*)addresses;

@end
