#import "MHTabList.h"

#import "MHTab.h"

namespace {

constexpr NSUInteger kMaximumClosedTabs = 20;
NSString* const kTabsKey = @"tabs";
NSString* const kClosedTabsKey = @"closedTabs";
NSString* const kSelectedIndexKey = @"selectedIndex";

NSArray* arrayForKey(NSDictionary* values, NSString* key)
{
    id value = [values objectForKey:key];
    return [value isKindOfClass:[NSArray class]] ? value : nil;
}

NSArray* propertyListsOfTabs(NSArray* tabs)
{
    NSMutableArray* propertyLists = [NSMutableArray arrayWithCapacity:[tabs count]];
    for (MHTab* tab in tabs) {
        if (!tab.confidential)
            [propertyLists addObject:[tab propertyList]];
    }
    return propertyLists;
}

}

@interface MHTabList ()

- (MHTab*)insertTabWithOpener:(MHTab*)opener confidential:(BOOL)confidential atIndex:(NSUInteger)index;
- (MHTab*)successorOfTab:(MHTab*)tab;
- (void)rememberClosedTab:(MHTab*)tab;

@end

@implementation MHTabList

@synthesize tabs = _tabs;
@synthesize closedTabs = _closedTabs;
@synthesize selectedTab = _selectedTab;

- (id)init
{
    return [self initWithPropertyList:nil];
}

- (id)initWithPropertyList:(id)propertyList
{
    self = [super init];
    if (!self)
        return nil;
    _tabs = [[NSMutableArray alloc] init];
    _closedTabs = [[NSMutableArray alloc] init];
    NSDictionary* values = [propertyList isKindOfClass:[NSDictionary class]] ? propertyList : nil;
    id savedSelection = [values objectForKey:kSelectedIndexKey];
    const NSUInteger selectedIndex = [savedSelection isKindOfClass:[NSNumber class]] ? [savedSelection unsignedIntegerValue] : 0;
    NSUInteger position = 0;
    for (id tabValues in arrayForKey(values, kTabsKey)) {
        MHTab* tab = [[MHTab alloc] initWithIdentifier:_lastIdentifier + 1 propertyList:tabValues];
        if (tab) {
            ++_lastIdentifier;
            [_tabs addObject:tab];
            if (!_selectedTab || position <= selectedIndex)
                _selectedTab = tab;
            [tab release];
        }
        ++position;
    }
    for (id tabValues in arrayForKey(values, kClosedTabsKey)) {
        MHTab* tab = [[MHTab alloc] initWithIdentifier:_lastIdentifier + 1 propertyList:tabValues];
        if (tab && [_closedTabs count] < kMaximumClosedTabs) {
            ++_lastIdentifier;
            [_closedTabs addObject:tab];
        }
        [tab release];
    }
    if (!_selectedTab)
        [self openTabConfidential:NO];
    return self;
}

- (void)dealloc
{
    [_tabs release];
    [_closedTabs release];
    [super dealloc];
}

- (NSDictionary*)propertyList
{
    NSUInteger selectedIndex = 0;
    for (MHTab* tab in _tabs) {
        if (tab == _selectedTab)
            break;
        selectedIndex += tab.confidential ? 0 : 1;
    }
    return [NSDictionary dictionaryWithObjectsAndKeys:propertyListsOfTabs(_tabs), kTabsKey, propertyListsOfTabs(_closedTabs), kClosedTabsKey,
        [NSNumber numberWithUnsignedInteger:selectedIndex], kSelectedIndexKey, nil];
}

- (BOOL)hasConfidentialTabs
{
    for (MHTab* tab in _tabs) {
        if (tab.confidential)
            return YES;
    }
    return NO;
}

- (MHTab*)tabWithIdentifier:(uint32_t)identifier
{
    for (MHTab* tab in _tabs) {
        if (tab.identifier == identifier)
            return tab;
    }
    return nil;
}

- (MHTab*)insertTabWithOpener:(MHTab*)opener confidential:(BOOL)confidential atIndex:(NSUInteger)index
{
    MHTab* tab = [[MHTab alloc] initWithIdentifier:++_lastIdentifier openerIdentifier:opener.identifier confidential:confidential];
    tab.lastUsed = [NSDate timeIntervalSinceReferenceDate];
    [_tabs insertObject:tab atIndex:index];
    [tab release];
    return tab;
}

- (MHTab*)openTabConfidential:(BOOL)confidential
{
    MHTab* tab = [self insertTabWithOpener:nil confidential:confidential atIndex:[_tabs count]];
    [self selectTab:tab];
    return tab;
}

- (MHTab*)openTabFromTab:(MHTab*)opener
{
    NSUInteger index = [_tabs indexOfObjectIdenticalTo:opener];
    if (index == NSNotFound)
        return [self insertTabWithOpener:nil confidential:opener.confidential atIndex:[_tabs count]];
    do {
        ++index;
    } while (index < [_tabs count] && [[_tabs objectAtIndex:index] openerIdentifier] == opener.identifier);
    return [self insertTabWithOpener:opener confidential:opener.confidential atIndex:index];
}

- (void)selectTab:(MHTab*)tab
{
    if ([_tabs indexOfObjectIdenticalTo:tab] == NSNotFound)
        return;
    const NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if ([_tabs indexOfObjectIdenticalTo:_selectedTab] != NSNotFound)
        _selectedTab.lastUsed = now;
    _selectedTab = tab;
    tab.lastUsed = now;
}

- (void)moveTab:(MHTab*)tab toIndex:(NSUInteger)index
{
    const NSUInteger current = [_tabs indexOfObjectIdenticalTo:tab];
    if (current == NSNotFound || index >= [_tabs count] || index == current)
        return;
    [tab retain];
    [_tabs removeObjectAtIndex:current];
    [_tabs insertObject:tab atIndex:index];
    [tab release];
}

- (MHTab*)successorOfTab:(MHTab*)tab
{
    const NSUInteger index = [_tabs indexOfObjectIdenticalTo:tab];
    MHTab* next = index + 1 < [_tabs count] ? [_tabs objectAtIndex:index + 1] : nil;
    if (tab.openerIdentifier && next.openerIdentifier != tab.openerIdentifier) {
        MHTab* opener = [self tabWithIdentifier:tab.openerIdentifier];
        if (opener)
            return opener;
    }
    if (next)
        return next;
    return index ? [_tabs objectAtIndex:index - 1] : nil;
}

- (void)rememberClosedTab:(MHTab*)tab
{
    if (tab.confidential || ![tab currentEntry])
        return;
    [_closedTabs insertObject:tab atIndex:0];
    if ([_closedTabs count] > kMaximumClosedTabs)
        [_closedTabs removeLastObject];
}

- (void)closeTab:(MHTab*)tab
{
    const NSUInteger index = [_tabs indexOfObjectIdenticalTo:tab];
    if (index == NSNotFound)
        return;
    MHTab* selection = tab == _selectedTab ? [self successorOfTab:tab] : _selectedTab;
    [self rememberClosedTab:tab];
    [_tabs removeObjectAtIndex:index];
    if (!selection)
        [self openTabConfidential:NO];
    else if (selection != _selectedTab)
        [self selectTab:selection];
}

- (void)closeAllTabs
{
    for (MHTab* tab in [_tabs reverseObjectEnumerator])
        [self rememberClosedTab:tab];
    [_tabs removeAllObjects];
    [self openTabConfidential:NO];
}

- (MHTab*)reopenClosedTab:(MHTab*)closedTab
{
    const NSUInteger index = [_closedTabs indexOfObjectIdenticalTo:closedTab];
    if (index == NSNotFound)
        return nil;
    [_tabs addObject:closedTab];
    [_closedTabs removeObjectAtIndex:index];
    [self selectTab:closedTab];
    return closedTab;
}

- (void)forgetClosedTabs
{
    [_closedTabs removeAllObjects];
}

@end
