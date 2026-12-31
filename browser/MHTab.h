#import <UIKit/UIKit.h>

@interface MHHistoryEntry : NSObject {
    NSString* _address;
    NSString* _title;
    CGPoint _scrollOffset;
    NSData* _state;
    uint32_t _document;
    BOOL _keepsOwnScroll;
}

@property (nonatomic, readonly) NSString* address;
@property (nonatomic, readonly) NSString* title;
@property (nonatomic, readonly) CGPoint scrollOffset;
@property (nonatomic, copy) NSData* state;
@property (nonatomic, assign) uint32_t document;
@property (nonatomic, assign) BOOL keepsOwnScroll;

- (id)initWithAddress:(NSString*)address title:(NSString*)title scrollOffset:(CGPoint)scrollOffset;
- (id)initWithPropertyList:(id)propertyList;
- (NSDictionary*)propertyList;

@end

@interface MHTab : NSObject {
    uint32_t _identifier;
    uint32_t _openerIdentifier;
    NSArray* _history;
    NSUInteger _historyIndex;
    NSTimeInterval _lastUsed;
    NSString* _snapshotName;
    NSString* _visitedAddress;
    NSString* _visitedTitle;
    uint32_t _engineTab;
    BOOL _loading;
    BOOL _desktop;
    BOOL _held;
    BOOL _confidential;
}

@property (nonatomic, readonly) uint32_t identifier;
@property (nonatomic, readonly) uint32_t openerIdentifier;
@property (nonatomic, readonly) NSArray* history;
@property (nonatomic, readonly) NSUInteger historyIndex;
@property (nonatomic, assign) NSTimeInterval lastUsed;
@property (nonatomic, copy) NSString* snapshotName;
@property (nonatomic, copy) NSString* visitedAddress;
@property (nonatomic, copy) NSString* visitedTitle;
@property (nonatomic, assign) uint32_t engineTab;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, readonly) BOOL desktop;
@property (nonatomic, assign) BOOL held;
@property (nonatomic, readonly) BOOL confidential;

- (id)initWithIdentifier:(uint32_t)identifier openerIdentifier:(uint32_t)openerIdentifier confidential:(BOOL)confidential;
- (id)initWithIdentifier:(uint32_t)identifier propertyList:(id)propertyList;
- (NSDictionary*)propertyList;
- (void)setHistory:(NSArray*)history index:(NSUInteger)index;
- (MHHistoryEntry*)currentEntry;
- (NSString*)displayTitle;

@end
