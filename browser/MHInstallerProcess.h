#import <Foundation/Foundation.h>

constexpr char kInstallerMode[] = "--installer";
constexpr char kInstallerCheck[] = "check";
constexpr char kInstallerInstall[] = "install";
constexpr char kInstallerSuccess[] = "installed";
constexpr char kInstallerFailure[] = "failed";

@interface MHInstallerProcess : NSObject

+ (BOOL)isRequestedByArguments:(char**)arguments count:(int)count;
+ (int)runWithArguments:(char**)arguments count:(int)count;

@end
