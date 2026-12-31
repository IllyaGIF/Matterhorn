#import <UIKit/UIKit.h>

#include "engine_host.h"

@class MHTab;
@class MHTabList;
@class MHTabSession;
@class MHTabStore;

@protocol MHTabSessionDelegate <NSObject>

- (void)tabSessionWillLeaveSelectedTab:(MHTabSession*)session;
- (void)tabSessionDidSelectTab:(MHTabSession*)session;
- (void)tabSessionDidChangeTabs:(MHTabSession*)session;
- (void)tabSession:(MHTabSession*)session didVisitAddress:(NSString*)address title:(NSString*)title inTab:(MHTab*)tab;
- (void)tabSession:(MHTabSession*)session didRetitleAddress:(NSString*)address title:(NSString*)title;

@end

@interface MHTabSession : NSObject {
    id<MHTabSessionDelegate> _delegate;
    mh::app::EngineHost* _host;
    MHTabStore* _store;
    MHTabList* _tabList;
    uint32_t _activation;
    BOOL _savePending;
    BOOL _browsingPrivately;
}

@property (nonatomic, assign) id<MHTabSessionDelegate> delegate;
@property (nonatomic, readonly) MHTabList* tabList;

- (id)initWithHost:(mh::app::EngineHost*)host store:(MHTabStore*)store;
- (void)startHoldingPage:(BOOL)holding;
- (BOOL)openHeldPage;
- (void)openTabConfidential:(BOOL)confidential;
- (void)openAddress:(NSString*)address inBackground:(BOOL)background;
- (void)selectTab:(MHTab*)tab;
- (BOOL)selectEngineTab:(uint32_t)engineTab;
- (void)closeTab:(MHTab*)tab;
- (void)closeAllTabs;
- (void)reopenClosedTab:(MHTab*)tab;
- (void)forgetClosedTabs;
- (void)unloadBackgroundTabs;
- (BOOL)showsTabOfState:(const mh::app::PageState&)state;
- (void)applyMessage:(mh::app::HostMessage&)message;
- (void)save;
- (void)saveAndWait;

@end
