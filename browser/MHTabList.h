#import <Foundation/Foundation.h>

@class MHTab;

@interface MHTabList : NSObject {
    NSMutableArray* _tabs;
    NSMutableArray* _closedTabs;
    MHTab* _selectedTab;
    uint32_t _lastIdentifier;
}

@property (nonatomic, readonly) NSArray* tabs;
@property (nonatomic, readonly) NSArray* closedTabs;
@property (nonatomic, readonly) MHTab* selectedTab;

- (id)initWithPropertyList:(id)propertyList;
- (NSDictionary*)propertyList;
- (BOOL)hasConfidentialTabs;
- (MHTab*)tabWithIdentifier:(uint32_t)identifier;
- (MHTab*)openTabConfidential:(BOOL)confidential;
- (MHTab*)openTabFromTab:(MHTab*)opener;
- (void)selectTab:(MHTab*)tab;
- (void)moveTab:(MHTab*)tab toIndex:(NSUInteger)index;
- (void)closeTab:(MHTab*)tab;
- (void)closeAllTabs;
- (MHTab*)reopenClosedTab:(MHTab*)closedTab;
- (void)forgetClosedTabs;

@end
