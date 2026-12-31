#import "MHTab.h"

namespace {

NSString* const kAddressKey = @"address";
NSString* const kTitleKey = @"title";
NSString* const kScrollXKey = @"scrollX";
NSString* const kScrollYKey = @"scrollY";
NSString* const kStateKey = @"state";
NSString* const kDocumentKey = @"document";
NSString* const kKeepsOwnScrollKey = @"keepsOwnScroll";
NSString* const kSnapshotNameKey = @"snapshot";
NSString* const kHistoryKey = @"history";
NSString* const kHistoryIndexKey = @"historyIndex";
NSString* const kLastUsedKey = @"lastUsed";
NSString* const kDesktopKey = @"desktop";

id valueOfClass(NSDictionary* values, NSString* key, Class expected)
{
    id value = [values objectForKey:key];
    return [value isKindOfClass:expected] ? value : nil;
}

CGFloat scrollCoordinate(NSDictionary* values, NSString* key)
{
    const float coordinate = [valueOfClass(values, key, [NSNumber class]) floatValue];
    return coordinate > 0 && coordinate < CGFLOAT_MAX ? coordinate : 0;
}

}

@implementation MHHistoryEntry

@synthesize address = _address;
@synthesize title = _title;
@synthesize scrollOffset = _scrollOffset;
@synthesize state = _state;
@synthesize document = _document;
@synthesize keepsOwnScroll = _keepsOwnScroll;

- (id)initWithAddress:(NSString*)address title:(NSString*)title scrollOffset:(CGPoint)scrollOffset
{
    self = [super init];
    if (self) {
        _address = [address copy];
        _title = [title copy];
        _scrollOffset = scrollOffset;
    }
    return self;
}

- (id)initWithPropertyList:(id)propertyList
{
    NSDictionary* values = [propertyList isKindOfClass:[NSDictionary class]] ? propertyList : nil;
    NSString* address = valueOfClass(values, kAddressKey, [NSString class]);
    if (![address length]) {
        [self release];
        return nil;
    }
    self = [self initWithAddress:address title:valueOfClass(values, kTitleKey, [NSString class])
        scrollOffset:CGPointMake(scrollCoordinate(values, kScrollXKey), scrollCoordinate(values, kScrollYKey))];
    if (self) {
        self.state = valueOfClass(values, kStateKey, [NSData class]);
        _document = [valueOfClass(values, kDocumentKey, [NSNumber class]) unsignedIntValue];
        _keepsOwnScroll = [valueOfClass(values, kKeepsOwnScrollKey, [NSNumber class]) boolValue];
    }
    return self;
}

- (void)dealloc
{
    [_address release];
    [_title release];
    [_state release];
    [super dealloc];
}

- (NSDictionary*)propertyList
{
    return [NSDictionary dictionaryWithObjectsAndKeys:_address, kAddressKey, _title ? _title : @"", kTitleKey,
        [NSNumber numberWithFloat:_scrollOffset.x], kScrollXKey, [NSNumber numberWithFloat:_scrollOffset.y], kScrollYKey,
        [NSNumber numberWithUnsignedInt:_document], kDocumentKey, [NSNumber numberWithBool:_keepsOwnScroll], kKeepsOwnScrollKey,
        _state ? _state : [NSData data], kStateKey, nil];
}

@end

@implementation MHTab

@synthesize identifier = _identifier;
@synthesize openerIdentifier = _openerIdentifier;
@synthesize history = _history;
@synthesize historyIndex = _historyIndex;
@synthesize lastUsed = _lastUsed;
@synthesize snapshotName = _snapshotName;
@synthesize visitedAddress = _visitedAddress;
@synthesize visitedTitle = _visitedTitle;
@synthesize engineTab = _engineTab;
@synthesize loading = _loading;
@synthesize desktop = _desktop;
@synthesize held = _held;
@synthesize confidential = _confidential;

- (id)initWithIdentifier:(uint32_t)identifier openerIdentifier:(uint32_t)openerIdentifier confidential:(BOOL)confidential
{
    self = [super init];
    if (self) {
        _identifier = identifier;
        _openerIdentifier = openerIdentifier;
        _confidential = confidential;
        _history = [[NSArray alloc] init];
    }
    return self;
}

- (id)initWithIdentifier:(uint32_t)identifier propertyList:(id)propertyList
{
    if (![propertyList isKindOfClass:[NSDictionary class]]) {
        [self release];
        return nil;
    }
    self = [self initWithIdentifier:identifier openerIdentifier:0 confidential:NO];
    if (!self)
        return nil;
    const NSUInteger savedIndex = [valueOfClass(propertyList, kHistoryIndexKey, [NSNumber class]) unsignedIntegerValue];
    NSMutableArray* history = [NSMutableArray array];
    NSUInteger position = 0;
    NSUInteger index = 0;
    for (id entryValues in valueOfClass(propertyList, kHistoryKey, [NSArray class])) {
        MHHistoryEntry* entry = [[MHHistoryEntry alloc] initWithPropertyList:entryValues];
        if (entry) {
            if (position <= savedIndex)
                index = [history count];
            [history addObject:entry];
            [entry release];
        }
        ++position;
    }
    [self setHistory:history index:index];
    self.snapshotName = valueOfClass(propertyList, kSnapshotNameKey, [NSString class]);
    self.visitedAddress = [self currentEntry].address;
    self.visitedTitle = [self currentEntry].title;
    _desktop = [valueOfClass(propertyList, kDesktopKey, [NSNumber class]) boolValue];
    _lastUsed = [valueOfClass(propertyList, kLastUsedKey, [NSNumber class]) doubleValue];
    return self;
}

- (void)dealloc
{
    [_history release];
    [_snapshotName release];
    [_visitedAddress release];
    [_visitedTitle release];
    [super dealloc];
}

- (NSDictionary*)propertyList
{
    NSMutableArray* history = [NSMutableArray arrayWithCapacity:[_history count]];
    for (MHHistoryEntry* entry in _history)
        [history addObject:[entry propertyList]];
    return [NSDictionary dictionaryWithObjectsAndKeys:history, kHistoryKey, [NSNumber numberWithUnsignedInteger:_historyIndex], kHistoryIndexKey,
        [NSNumber numberWithDouble:_lastUsed], kLastUsedKey, _snapshotName, kSnapshotNameKey, nil];
}

- (void)setHistory:(NSArray*)history index:(NSUInteger)index
{
    NSArray* entries = [history copy];
    [_history release];
    _history = entries;
    _historyIndex = [entries count] ? MIN(index, [entries count] - 1) : 0;
}

- (MHHistoryEntry*)currentEntry
{
    return [_history count] ? [_history objectAtIndex:_historyIndex] : nil;
}

- (NSString*)displayTitle
{
    MHHistoryEntry* entry = [self currentEntry];
    if ([entry.title length])
        return entry.title;
    NSString* host = [[NSURL URLWithString:entry.address] host];
    if ([host length])
        return host;
    return entry ? entry.address : _confidential ? NSLocalizedString(@"Private tab", nil) : NSLocalizedString(@"New tab", nil);
}

@end
