#import <UIKit/UIKit.h>

#include "engine_host.h"

typedef enum {
    MHUpdaterIdle,
    MHUpdaterChecking,
    MHUpdaterCurrent,
    MHUpdaterAvailable,
    MHUpdaterDownloading,
    MHUpdaterVerifying,
    MHUpdaterInstalling,
    MHUpdaterFailed,
} MHUpdaterState;

@class MHUpdater;

@protocol MHUpdaterDelegate <NSObject>

- (void)updaterDidChange:(MHUpdater*)updater;
- (void)updaterWillInstall:(MHUpdater*)updater;
- (void)updaterDidNotInstall:(MHUpdater*)updater;

@end

@interface MHUpdater : NSObject {
    id<MHUpdaterDelegate> _delegate;
    mh::app::EngineHost* _host;
    mh::app::Release _release;
    NSString* _directory;
    NSString* _package;
    NSString* _problem;
    NSDate* _lastCheck;
    MHUpdaterState _state;
    UIBackgroundTaskIdentifier _task;
    pid_t _installer;
    uint64_t _received;
    BOOL _installable;
    BOOL _downloaded;
    BOOL _waitsForSaving;
}

@property (nonatomic, assign) id<MHUpdaterDelegate> delegate;
@property (nonatomic, readonly) MHUpdaterState state;
@property (nonatomic, readonly) BOOL installable;
@property (nonatomic, readonly) NSString* problem;

+ (BOOL)checksAutomatically;
+ (void)setChecksAutomatically:(BOOL)automatically;
+ (NSString*)pageAddress;

- (id)initWithHost:(mh::app::EngineHost*)host directory:(NSString*)directory;
- (NSString*)takeInstalledVersion;
- (void)check;
- (void)checkIfNeeded;
- (void)update;
- (void)cancel;
- (void)applyState:(const mh::app::UpdateState&)state;
- (void)stateWasSaved;
- (BOOL)hasUpdate;
- (BOOL)isUpdating;
- (NSString*)version;
- (uint64_t)size;
- (uint64_t)received;

@end
