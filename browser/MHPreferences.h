#import <Foundation/Foundation.h>

#include "page/viewport.h"

@interface MHPreferences : NSObject

+ (NSArray*)zoomLevels;
+ (NSInteger)pageZoom;
+ (void)setPageZoom:(NSInteger)percent;
+ (NSString*)homeAddress;
+ (void)setHomeAddress:(NSString*)address;
+ (mh::page::Preferences)pagePreferences;
+ (void)setPagePreferences:(const mh::page::Preferences&)preferences;

@end
