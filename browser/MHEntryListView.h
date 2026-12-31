#import <UIKit/UIKit.h>

@interface MHListEntry : NSObject {
    NSString* _title;
    NSString* _detail;
    id _value;
    NSString* _iconAddress;
}

@property (nonatomic, readonly) NSString* title;
@property (nonatomic, readonly) NSString* detail;
@property (nonatomic, readonly) id value;
@property (nonatomic, copy) NSString* iconAddress;

+ (MHListEntry*)entryWithTitle:(NSString*)title detail:(NSString*)detail value:(id)value;

@end

@class MHEntryListView;

@protocol MHEntryListViewDelegate <NSObject>

- (void)entryList:(MHEntryListView*)entryList didSelectEntry:(MHListEntry*)entry;

@optional
- (BOOL)entryList:(MHEntryListView*)entryList canRemoveEntry:(MHListEntry*)entry;
- (void)entryList:(MHEntryListView*)entryList didRequestRemovalOfEntry:(MHListEntry*)entry;

@end

@interface MHEntryListView : UIView <UITableViewDataSource, UITableViewDelegate> {
    id<MHEntryListViewDelegate> _delegate;
    UITableView* _tableView;
    UILabel* _emptyLabel;
    NSMutableArray* _entries;
}

@property (nonatomic, assign) id<MHEntryListViewDelegate> delegate;

- (id)initWithFrame:(CGRect)frame emptyText:(NSString*)emptyText;
- (void)setEntries:(NSArray*)entries;
- (void)removeEntry:(MHListEntry*)entry;

@end
