#import <Foundation/Foundation.h>

@interface MHRunningMark : NSObject

+ (BOOL)startAtPath:(NSString*)path;
+ (void)place;
+ (void)remove;

@end
