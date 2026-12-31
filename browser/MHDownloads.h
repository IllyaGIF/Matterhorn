#import <Foundation/Foundation.h>

#include "engine_host.h"

@class MHDownloads;

@interface MHDownload : NSObject {
    NSString* _name;
    NSString* _path;
    NSString* _address;
    NSString* _referrer;
    uint32_t _identifier;
    unsigned long long _received;
    unsigned long long _total;
    BOOL _finished;
    BOOL _failed;
    BOOL _kept;
}

@property (nonatomic, readonly) NSString* name;
@property (nonatomic, readonly) NSString* path;
@property (nonatomic, readonly, getter=isFinished) BOOL finished;
@property (nonatomic, readonly, getter=isFailed) BOOL failed;

- (NSString*)statusText;
- (NSString*)descriptionText;

@end

@protocol MHDownloadsDelegate <NSObject>

- (void)downloadsDidChange:(MHDownloads*)downloads;

@end

@interface MHDownloads : NSObject {
    id<MHDownloadsDelegate> _delegate;
    mh::app::EngineHost* _host;
    NSString* _directory;
    NSString* _listPath;
    NSMutableArray* _unfinished;
}

@property (nonatomic, assign) id<MHDownloadsDelegate> delegate;

+ (NSString*)textForSize:(unsigned long long)bytes;
- (id)initWithHost:(mh::app::EngineHost*)host directory:(NSString*)directory listPath:(NSString*)listPath;
- (void)downloadAddress:(NSString*)address referrer:(NSString*)referrer tab:(uint32_t)engineTab kept:(BOOL)kept;
- (MHDownload*)downloadFromMessage:(const mh::app::HostMessage&)message;
- (void)acceptDownload:(MHDownload*)download;
- (void)declineDownload:(MHDownload*)download;
- (void)retryDownload:(MHDownload*)download;
- (void)removeDownload:(MHDownload*)download;
- (void)applyState:(const mh::app::DownloadState&)state;
- (NSArray*)allDownloads;
- (NSUInteger)activeCount;

@end
