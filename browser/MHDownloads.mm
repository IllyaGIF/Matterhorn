#import "MHDownloads.h"

namespace {

constexpr NSUInteger kMaximumNameLength = 100;
constexpr double kUnitStep = 1000;
NSString* const kAddressKey = @"address";
NSString* const kReferrerKey = @"referrer";
NSString* const kNameKey = @"name";

NSString* sizeText(unsigned long long bytes)
{
    double value = static_cast<double>(bytes) / kUnitStep;
    if (value < kUnitStep)
        return [NSString stringWithFormat:NSLocalizedString(@"%.0f KB", nil), bytes ? MAX(1.0, value) : 0.0];
    value /= kUnitStep;
    if (value < kUnitStep)
        return [NSString stringWithFormat:NSLocalizedString(@"%.1f MB", nil), value];
    return [NSString stringWithFormat:NSLocalizedString(@"%.2f GB", nil), value / kUnitStep];
}

NSString* stringFromText(const mh::Vector<char>& text)
{
    return [[[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSUTF8StringEncoding] autorelease];
}

NSString* safeFileName(NSString* name)
{
    NSMutableCharacterSet* forbidden = [[[NSCharacterSet controlCharacterSet] mutableCopy] autorelease];
    [forbidden addCharactersInString:@"/\\:"];
    NSString* safe = [[name componentsSeparatedByCharactersInSet:forbidden] componentsJoinedByString:@"_"];
    safe = [safe stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]];
    if ([safe length] > kMaximumNameLength) {
        NSString* extension = [safe pathExtension];
        const NSUInteger kept = [extension length] < kMaximumNameLength / 2 ? kMaximumNameLength - [extension length] : kMaximumNameLength;
        const NSRange range = [safe rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, kept)];
        safe = [safe substringWithRange:range];
        if ([extension length] && kept < kMaximumNameLength)
            safe = [safe stringByAppendingPathExtension:extension];
    }
    return [safe length] ? safe : NSLocalizedString(@"File", nil);
}

mh::StringView viewOf(NSString* text)
{
    return mh::StringView::fromCString(text ? [text UTF8String] : "");
}

}

@interface MHDownload ()

@property (nonatomic, readwrite, copy) NSString* name;
@property (nonatomic, readwrite, copy) NSString* path;
@property (nonatomic, copy) NSString* address;
@property (nonatomic, copy) NSString* referrer;
@property (nonatomic, assign) uint32_t identifier;
@property (nonatomic, assign) unsigned long long received;
@property (nonatomic, assign) unsigned long long total;
@property (nonatomic, readwrite, assign, getter=isFinished) BOOL finished;
@property (nonatomic, readwrite, assign, getter=isFailed) BOOL failed;
@property (nonatomic, assign) BOOL kept;

@end

@implementation MHDownload

@synthesize name = _name;
@synthesize path = _path;
@synthesize address = _address;
@synthesize referrer = _referrer;
@synthesize identifier = _identifier;
@synthesize received = _received;
@synthesize total = _total;
@synthesize finished = _finished;
@synthesize failed = _failed;
@synthesize kept = _kept;

- (void)dealloc
{
    [_name release];
    [_path release];
    [_address release];
    [_referrer release];
    [super dealloc];
}

- (NSString*)statusText
{
    if (_failed)
        return NSLocalizedString(@"Not downloaded. Tap to try again.", nil);
    if (_finished || !_total)
        return sizeText(_received);
    return [NSString stringWithFormat:NSLocalizedString(@"%@ of %@", nil), sizeText(_received), sizeText(_total)];
}

- (NSString*)descriptionText
{
    return _total ? [NSString stringWithFormat:@"%@, %@", _name, sizeText(_total)] : _name;
}

@end

@interface MHDownloads ()

- (void)prepareDownload:(MHDownload*)download;
- (NSString*)freePathForName:(NSString*)name;
- (NSArray*)savedDownloads;
- (void)loadList;
- (void)saveList;

@end

@implementation MHDownloads

@synthesize delegate = _delegate;

+ (NSString*)textForSize:(unsigned long long)bytes
{
    return sizeText(bytes);
}

- (id)initWithHost:(mh::app::EngineHost*)host directory:(NSString*)directory listPath:(NSString*)listPath
{
    self = [super init];
    if (self) {
        _host = host;
        _directory = [directory copy];
        _listPath = [listPath copy];
        _unfinished = [[NSMutableArray alloc] init];
        [self loadList];
    }
    return self;
}

- (void)dealloc
{
    [_directory release];
    [_listPath release];
    [_unfinished release];
    [super dealloc];
}

- (void)loadList
{
    for (NSDictionary* record in [NSArray arrayWithContentsOfFile:_listPath]) {
        MHDownload* download = [[MHDownload alloc] init];
        download.address = [record objectForKey:kAddressKey];
        download.referrer = [record objectForKey:kReferrerKey];
        download.name = [record objectForKey:kNameKey];
        download.failed = YES;
        download.kept = YES;
        [_unfinished addObject:download];
        [download release];
    }
}

- (void)saveList
{
    NSMutableArray* records = [NSMutableArray arrayWithCapacity:[_unfinished count]];
    for (MHDownload* download in _unfinished) {
        if (!download.kept)
            continue;
        [records addObject:[NSDictionary dictionaryWithObjectsAndKeys:download.address, kAddressKey, download.name, kNameKey, download.referrer, kReferrerKey, nil]];
    }
    if (![records writeToFile:_listPath atomically:YES])
        NSLog(@"Matterhorn could not save the list of downloads");
}

- (void)downloadAddress:(NSString*)address referrer:(NSString*)referrer tab:(uint32_t)engineTab kept:(BOOL)kept
{
    MHDownload* download = [[MHDownload alloc] init];
    download.address = address;
    download.referrer = referrer;
    download.name = safeFileName([[address lastPathComponent] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding]);
    download.kept = kept;
    [_unfinished insertObject:download atIndex:0];
    [self saveList];
    [self prepareDownload:download];
    download.identifier = _host->startDownload(viewOf(address), viewOf(referrer), [download.path fileSystemRepresentation], engineTab);
    [download release];
    [_delegate downloadsDidChange:self];
}

- (MHDownload*)downloadFromMessage:(const mh::app::HostMessage&)message
{
    MHDownload* download = [[[MHDownload alloc] init] autorelease];
    download.identifier = message.download.id;
    download.address = stringFromText(message.text);
    download.referrer = stringFromText(message.defaultText);
    download.name = safeFileName(stringFromText(message.download.name));
    download.total = message.download.total;
    download.kept = message.repeatable;
    return download;
}

- (void)acceptDownload:(MHDownload*)download
{
    [_unfinished insertObject:download atIndex:0];
    [self saveList];
    [self prepareDownload:download];
    _host->acceptDownload(download.identifier, [download.path fileSystemRepresentation]);
    [_delegate downloadsDidChange:self];
}

- (void)declineDownload:(MHDownload*)download
{
    _host->cancelDownload(download.identifier);
}

- (void)prepareDownload:(MHDownload*)download
{
    CFUUIDRef uuid = CFUUIDCreate(kCFAllocatorDefault);
    NSString* name = [(NSString*)CFUUIDCreateString(kCFAllocatorDefault, uuid) autorelease];
    CFRelease(uuid);
    download.path = [NSTemporaryDirectory() stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"download"]];
    download.failed = NO;
    download.received = 0;
    download.total = 0;
}

- (void)retryDownload:(MHDownload*)download
{
    if (!download.failed || [_unfinished indexOfObjectIdenticalTo:download] == NSNotFound)
        return;
    [self prepareDownload:download];
    if (download.identifier)
        _host->acceptDownload(download.identifier, [download.path fileSystemRepresentation]);
    else
        download.identifier = _host->startDownload(viewOf(download.address), viewOf(download.referrer), [download.path fileSystemRepresentation]);
    [_delegate downloadsDidChange:self];
}

- (void)removeDownload:(MHDownload*)download
{
    [[download retain] autorelease];
    if (download.finished) {
        [[NSFileManager defaultManager] removeItemAtPath:download.path error:NULL];
    } else {
        if (download.identifier)
            _host->cancelDownload(download.identifier);
        [_unfinished removeObjectIdenticalTo:download];
        [self saveList];
    }
    [_delegate downloadsDidChange:self];
}

- (NSString*)freePathForName:(NSString*)name
{
    NSFileManager* files = [NSFileManager defaultManager];
    NSString* path = [_directory stringByAppendingPathComponent:name];
    for (NSUInteger number = 2; [files fileExistsAtPath:path]; ++number) {
        NSString* numbered = [NSString stringWithFormat:@"%@ (%lu)", [name stringByDeletingPathExtension], static_cast<unsigned long>(number)];
        if ([[name pathExtension] length])
            numbered = [numbered stringByAppendingPathExtension:[name pathExtension]];
        path = [_directory stringByAppendingPathComponent:numbered];
    }
    return path;
}

- (void)applyState:(const mh::app::DownloadState&)state
{
    MHDownload* download = nil;
    for (MHDownload* candidate in _unfinished) {
        if (candidate.identifier == state.id)
            download = candidate;
    }
    if (!download || download.failed) {
        return;
    }
    download.received = state.received;
    download.total = state.total;
    NSString* name = stringFromText(state.name);
    if ([name length])
        download.name = safeFileName(name);
    if (state.finished) {
        NSFileManager* files = [NSFileManager defaultManager];
        [files createDirectoryAtPath:_directory withIntermediateDirectories:YES attributes:nil error:NULL];
        NSError* error = nil;
        if (state.failed || ![files moveItemAtPath:download.path toPath:[self freePathForName:download.name] error:&error]) {
            if (error)
                NSLog(@"Matterhorn could not keep a downloaded file: %@", error);
            [files removeItemAtPath:download.path error:NULL];
            download.failed = YES;
        } else {
            [_unfinished removeObjectIdenticalTo:download];
        }
        [self saveList];
    }
    [_delegate downloadsDidChange:self];
}

- (NSArray*)savedDownloads
{
    NSFileManager* files = [NSFileManager defaultManager];
    NSMutableArray* found = [NSMutableArray array];
    for (NSString* name in [files contentsOfDirectoryAtPath:_directory error:NULL]) {
        NSString* path = [_directory stringByAppendingPathComponent:name];
        NSDictionary* attributes = [files attributesOfItemAtPath:path error:NULL];
        if ([name hasPrefix:@"."] || ![[attributes fileType] isEqualToString:NSFileTypeRegular])
            continue;
        MHDownload* download = [[MHDownload alloc] init];
        download.name = name;
        download.path = path;
        download.received = [attributes fileSize];
        download.finished = YES;
        [found addObject:[NSDictionary dictionaryWithObjectsAndKeys:download, @"download", [attributes fileModificationDate], @"date", nil]];
        [download release];
    }
    NSSortDescriptor* newestFirst = [[[NSSortDescriptor alloc] initWithKey:@"date" ascending:NO] autorelease];
    [found sortUsingDescriptors:[NSArray arrayWithObject:newestFirst]];
    return [found valueForKey:@"download"];
}

- (NSArray*)allDownloads
{
    return [_unfinished arrayByAddingObjectsFromArray:[self savedDownloads]];
}

- (NSUInteger)activeCount
{
    NSUInteger count = 0;
    for (MHDownload* download in _unfinished)
        count += download.failed ? 0 : 1;
    return count;
}

@end
