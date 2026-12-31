#import <Foundation/Foundation.h>

#include "engine_host.h"

@interface MHDesktopSites : NSObject {
    mh::app::EngineHost* _host;
    NSMutableDictionary* _choices;
    NSMutableDictionary* _confidentialChoices;
    BOOL _byDefault;
}

@property (nonatomic, assign) BOOL byDefault;

- (id)initWithHost:(mh::app::EngineHost*)host earlierTabs:(NSArray*)tabs;
- (BOOL)wantsDesktopOnAddress:(NSString*)address confidential:(BOOL)confidential;
- (void)setDesktop:(BOOL)desktop onAddress:(NSString*)address confidential:(BOOL)confidential;
- (void)forgetConfidentialChoices;

@end
