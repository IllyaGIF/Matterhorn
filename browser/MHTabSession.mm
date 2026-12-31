#import "MHTabSession.h"

#import "MHTab.h"
#import "MHTabList.h"
#import "MHTabStore.h"

namespace {

constexpr NSTimeInterval kSaveDelay = 1;
constexpr unsigned long long kMegabyte = 1024 * 1024;

NSUInteger maximumLiveTabs()
{
    const unsigned long long memory = [[NSProcessInfo processInfo] physicalMemory];
    if (memory < 384 * kMegabyte)
        return 1;
    return memory < 768 * kMegabyte ? 2 : 5;
}

NSString* stringFromText(mh::StringView text)
{
    return [[[NSString alloc] initWithBytes:text.data() length:text.length() encoding:NSUTF8StringEncoding] autorelease];
}

NSString* stringFromText(const mh::Vector<char>& text)
{
    return stringFromText(mh::StringView(text.data(), text.size()));
}

mh::StringView viewOf(NSString* text)
{
    return mh::StringView::fromCString(text ? [text UTF8String] : "");
}

NSArray* historyFromEntries(const mh::Vector<mh::page::HistoryEntry>& entries, NSUInteger failedIndex)
{
    NSMutableArray* history = [NSMutableArray arrayWithCapacity:entries.size()];
    for (const mh::page::HistoryEntry& entry : entries) {
        NSString* title = [history count] == failedIndex ? nil : stringFromText(entry.title);
        MHHistoryEntry* item = [[MHHistoryEntry alloc] initWithAddress:stringFromText(entry.url.href()) title:title
            scrollOffset:CGPointMake(entry.scrollX, entry.scrollY)];
        item.state = [NSData dataWithBytes:entry.state.data() length:entry.state.size()];
        item.document = entry.document;
        item.keepsOwnScroll = entry.manualScrollRestoration;
        [history addObject:item];
        [item release];
    }
    return history;
}

bool appendEntry(MHHistoryEntry* item, mh::Vector<mh::page::HistoryEntry>& entries)
{
    mh::page::HistoryEntry entry;
    if (!mh::net::Url::parse(viewOf(item.address), nullptr, entry.url))
        return false;
    const mh::StringView title = viewOf(item.title);
    entry.title.append(title.data(), title.length());
    entry.state.append(static_cast<const mh::u8*>([item.state bytes]), [item.state length]);
    entry.document = item.document;
    entry.scrollX = static_cast<float>(item.scrollOffset.x);
    entry.scrollY = static_cast<float>(item.scrollOffset.y);
    entry.manualScrollRestoration = item.keepsOwnScroll;
    entries.push(mh::move(entry));
    return true;
}

BOOL isWebAddress(NSString* address)
{
    return [address hasPrefix:@"http://"] || [address hasPrefix:@"https://"];
}

}

@interface MHTabSession ()

- (MHTab*)tabWithEngineTab:(uint32_t)engineTab;
- (void)startEngineTab:(MHTab*)tab;
- (void)loadTab:(MHTab*)tab;
- (void)restoreTab:(MHTab*)tab;
- (void)showSelectedTab;
- (void)unloadTab:(MHTab*)tab;
- (NSArray*)liveBackgroundTabs;
- (void)unloadBackgroundTabsBeyond:(NSUInteger)count;
- (void)applyUpdate:(mh::app::HostMessage&)message;
- (void)applyClosedEngineTab:(uint32_t)engineTab;
- (void)tabsChanged;

@end

@implementation MHTabSession

@synthesize delegate = _delegate;
@synthesize tabList = _tabList;

- (id)initWithHost:(mh::app::EngineHost*)host store:(MHTabStore*)store
{
    self = [super init];
    if (self) {
        _host = host;
        _store = [store retain];
        _tabList = [[store loadTabList] retain];
    }
    return self;
}

- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_store release];
    [_tabList release];
    [super dealloc];
}

- (void)startHoldingPage:(BOOL)holding
{
    MHTab* tab = _tabList.selectedTab;
    tab.engineTab = mh::app::EngineHost::kFirstTab;
    tab.held = holding && [tab.history count];
    if (!tab.held)
        [self restoreTab:tab];
}

- (BOOL)openHeldPage
{
    MHTab* tab = _tabList.selectedTab;
    if (!tab.held)
        return NO;
    [self loadTab:tab];
    return YES;
}

- (MHTab*)tabWithEngineTab:(uint32_t)engineTab
{
    if (!engineTab)
        return nil;
    for (NSArray* tabs in [NSArray arrayWithObjects:_tabList.tabs, _tabList.closedTabs, nil]) {
        for (MHTab* tab in tabs) {
            if (tab.engineTab == engineTab)
                return tab;
        }
    }
    return nil;
}

- (void)restoreTab:(MHTab*)tab
{
    mh::Vector<mh::page::HistoryEntry> entries;
    NSUInteger position = 0;
    mh::usize index = 0;
    for (MHHistoryEntry* item in tab.history) {
        if (appendEntry(item, entries) && position <= tab.historyIndex)
            index = entries.size() - 1;
        ++position;
    }
    if (!entries.isEmpty())
        _host->restoreTab(tab.engineTab, mh::move(entries), index);
}

- (void)startEngineTab:(MHTab*)tab
{
    tab.engineTab = _host->openTab(tab.confidential);
}

- (void)loadTab:(MHTab*)tab
{
    if (tab.engineTab && !tab.held)
        return;
    if (!tab.engineTab)
        [self startEngineTab:tab];
    tab.held = NO;
    [self restoreTab:tab];
}

- (void)unloadTab:(MHTab*)tab
{
    if (!tab.engineTab)
        return;
    _host->closeTab(tab.engineTab);
    tab.engineTab = 0;
    tab.loading = NO;
}

- (NSArray*)liveBackgroundTabs
{
    NSMutableArray* live = [NSMutableArray array];
    for (MHTab* tab in _tabList.tabs) {
        if (tab.engineTab && tab != _tabList.selectedTab)
            [live addObject:tab];
    }
    NSSortDescriptor* recentFirst = [[[NSSortDescriptor alloc] initWithKey:@"lastUsed" ascending:NO] autorelease];
    return [live sortedArrayUsingDescriptors:[NSArray arrayWithObject:recentFirst]];
}

- (void)unloadBackgroundTabsBeyond:(NSUInteger)count
{
    NSArray* live = [self liveBackgroundTabs];
    for (NSUInteger index = count; index < [live count]; ++index)
        [self unloadTab:[live objectAtIndex:index]];
}

- (void)unloadBackgroundTabs
{
    [self unloadBackgroundTabsBeyond:0];
}

- (void)showSelectedTab
{
    MHTab* tab = _tabList.selectedTab;
    [self unloadBackgroundTabsBeyond:maximumLiveTabs() - 1];
    [self loadTab:tab];
    _activation = _host->selectTab(tab.engineTab);
    [_delegate tabSessionDidSelectTab:self];
    [self tabsChanged];
}

- (void)tabsChanged
{
    const BOOL browsingPrivately = [_tabList hasConfidentialTabs];
    if (_browsingPrivately && !browsingPrivately)
        _host->endPrivateBrowsing();
    _browsingPrivately = browsingPrivately;
    [_delegate tabSessionDidChangeTabs:self];
    if (_savePending)
        return;
    _savePending = YES;
    [self performSelector:@selector(save) withObject:nil afterDelay:kSaveDelay inModes:[NSArray arrayWithObject:NSRunLoopCommonModes]];
}

- (void)openTabConfidential:(BOOL)confidential
{
    [_delegate tabSessionWillLeaveSelectedTab:self];
    [_tabList openTabConfidential:confidential];
    [self showSelectedTab];
}

- (void)openAddress:(NSString*)address inBackground:(BOOL)background
{
    if (!background)
        [_delegate tabSessionWillLeaveSelectedTab:self];
    MHTab* tab = [_tabList openTabFromTab:_tabList.selectedTab];
    const NSUInteger maximum = maximumLiveTabs();
    if (background && maximum == 1) {
        MHHistoryEntry* entry = [[MHHistoryEntry alloc] initWithAddress:address title:nil scrollOffset:CGPointZero];
        [tab setHistory:[NSArray arrayWithObject:entry] index:0];
        [entry release];
        [self tabsChanged];
        return;
    }
    [self startEngineTab:tab];
    _host->loadInput(viewOf(address), tab.engineTab);
    if (background) {
        [self unloadBackgroundTabsBeyond:maximum - 1];
        [self tabsChanged];
        return;
    }
    [_tabList selectTab:tab];
    [self showSelectedTab];
}

- (void)selectTab:(MHTab*)tab
{
    if (tab == _tabList.selectedTab)
        return;
    [_delegate tabSessionWillLeaveSelectedTab:self];
    [_tabList selectTab:tab];
    [self showSelectedTab];
}

- (BOOL)selectEngineTab:(uint32_t)engineTab
{
    for (MHTab* tab in _tabList.tabs) {
        if (engineTab && tab.engineTab == engineTab) {
            [self selectTab:tab];
            return YES;
        }
    }
    return NO;
}

- (void)closeTab:(MHTab*)tab
{
    const uint32_t engineTab = tab.engineTab;
    if (tab != _tabList.selectedTab) {
        [_tabList closeTab:tab];
        if (engineTab)
            _host->closeTab(engineTab);
        [self tabsChanged];
        return;
    }
    [_delegate tabSessionWillLeaveSelectedTab:self];
    [_tabList closeTab:tab];
    MHTab* successor = _tabList.selectedTab;
    [self loadTab:successor];
    _activation = _host->closeTab(engineTab, successor.engineTab);
    [_delegate tabSessionDidSelectTab:self];
    [self tabsChanged];
}

- (void)closeAllTabs
{
    NSArray* tabs = [NSArray arrayWithArray:_tabList.tabs];
    MHTab* selected = _tabList.selectedTab;
    [_delegate tabSessionWillLeaveSelectedTab:self];
    [_tabList closeAllTabs];
    [self loadTab:_tabList.selectedTab];
    _activation = _host->closeTab(selected.engineTab, _tabList.selectedTab.engineTab);
    for (MHTab* tab in tabs) {
        if (tab != selected && tab.engineTab)
            _host->closeTab(tab.engineTab);
    }
    [_delegate tabSessionDidSelectTab:self];
    [self tabsChanged];
}

- (void)reopenClosedTab:(MHTab*)tab
{
    [_delegate tabSessionWillLeaveSelectedTab:self];
    tab.engineTab = 0;
    if ([_tabList reopenClosedTab:tab])
        [self showSelectedTab];
}

- (void)forgetClosedTabs
{
    [_tabList forgetClosedTabs];
    [self tabsChanged];
}

- (BOOL)showsTabOfState:(const mh::app::PageState&)state
{
    return state.tab && state.tab == _tabList.selectedTab.engineTab && !_tabList.selectedTab.held;
}

- (void)applyMessage:(mh::app::HostMessage&)message
{
    switch (message.type) {
    case mh::app::MessageType::TabOpened: {
        MHTab* tab = [_tabList openTabFromTab:[self tabWithEngineTab:message.openerTab]];
        tab.engineTab = message.tab;
        [self tabsChanged];
        break;
    }
    case mh::app::MessageType::TabActivated: {
        MHTab* tab = [self tabWithEngineTab:message.tab];
        if (message.activation != _activation || !tab || tab == _tabList.selectedTab || [_tabList.tabs indexOfObjectIdenticalTo:tab] == NSNotFound)
            break;
        [_delegate tabSessionWillLeaveSelectedTab:self];
        [_tabList selectTab:tab];
        [self unloadBackgroundTabsBeyond:maximumLiveTabs() - 1];
        [_delegate tabSessionDidSelectTab:self];
        [self tabsChanged];
        break;
    }
    case mh::app::MessageType::TabUpdated:
        [self applyUpdate:message];
        break;
    case mh::app::MessageType::TabClosed:
        [self applyClosedEngineTab:message.tab];
        break;
    default:
        break;
    }
}

- (void)applyUpdate:(mh::app::HostMessage&)message
{
    MHTab* tab = [self tabWithEngineTab:message.tab];
    if (!tab || tab.held)
        return;
    tab.loading = message.loading;
    if (!message.history.isEmpty()) {
        const BOOL failed = message.error != mh::net::NetError::None;
        [tab setHistory:historyFromEntries(message.history, failed ? message.historyIndex : NSNotFound) index:message.historyIndex];
    } else if (![tab.history count] && !message.text.isEmpty()) {
        MHHistoryEntry* entry = [[MHHistoryEntry alloc] initWithAddress:stringFromText(message.text) title:nil scrollOffset:CGPointZero];
        [tab setHistory:[NSArray arrayWithObject:entry] index:0];
        [entry release];
    } else if (!message.loading && message.error == mh::net::NetError::None) {
        [tab setHistory:nil index:0];
    }
    MHHistoryEntry* entry = [tab currentEntry];
    if (!tab.confidential && !message.loading && message.error == mh::net::NetError::None && isWebAddress(entry.address)
        && ![entry.address isEqualToString:tab.visitedAddress]) {
        tab.visitedAddress = entry.address;
        tab.visitedTitle = entry.title;
        [_delegate tabSession:self didVisitAddress:entry.address title:entry.title inTab:tab];
    }
    [self tabsChanged];
}

- (void)applyClosedEngineTab:(uint32_t)engineTab
{
    MHTab* tab = [self tabWithEngineTab:engineTab];
    if (!tab)
        return;
    tab.engineTab = 0;
    tab.loading = NO;
    if ([_tabList.tabs indexOfObjectIdenticalTo:tab] == NSNotFound)
        return;
    const BOOL selected = tab == _tabList.selectedTab;
    if (selected)
        [_delegate tabSessionWillLeaveSelectedTab:self];
    [_tabList closeTab:tab];
    if (selected)
        [self showSelectedTab];
    else
        [self tabsChanged];
}

- (void)save
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(save) object:nil];
    _savePending = NO;
    for (MHTab* tab in _tabList.tabs) {
        MHHistoryEntry* entry = [tab currentEntry];
        if (![entry.address isEqualToString:tab.visitedAddress] || [entry.title isEqualToString:tab.visitedTitle])
            continue;
        tab.visitedTitle = entry.title;
        [_delegate tabSession:self didRetitleAddress:entry.address title:entry.title];
    }
    [_store saveTabList:_tabList];
}

- (void)saveAndWait
{
    [self save];
    [_store waitUntilSaved];
}

@end
