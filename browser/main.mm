#import <UIKit/UIKit.h>

#import "MHAppDelegate.h"
#import "MHInstallerProcess.h"
#import "MHLanguage.h"

int main(int argc, char* argv[])
{
    if ([MHInstallerProcess isRequestedByArguments:argv count:argc])
        return [MHInstallerProcess runWithArguments:argv count:argc];
    NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
    [MHLanguage install];
    const int result = UIApplicationMain(argc, argv, nil, NSStringFromClass([MHAppDelegate class]));
    [pool release];
    return result;
}
