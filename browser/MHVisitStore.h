#import <Foundation/Foundation.h>

@interface MHVisit : NSObject {
    NSString* _address;
    NSString* _title;
    NSTimeInterval _time;
    BOOL _bookmarked;
}

@property (nonatomic, readonly) NSString* address;
@property (nonatomic, readonly) NSString* title;
@property (nonatomic, readonly) NSTimeInterval time;
@property (nonatomic, readonly) BOOL bookmarked;

- (id)initWithAddress:(NSString*)address title:(NSString*)title time:(NSTimeInterval)time;

@end

@interface MHVisitStore : NSObject {
    struct sqlite3* _database;
}

- (id)initWithPath:(NSString*)path;
- (void)recordVisitToAddress:(NSString*)address title:(NSString*)title;
- (void)setTitle:(NSString*)title ofVisitToAddress:(NSString*)address;
- (NSArray*)recentVisitsBefore:(NSTimeInterval)time limit:(NSUInteger)limit;
- (void)removeVisitToAddress:(NSString*)address;
- (void)removeVisitsSince:(NSTimeInterval)time;
- (NSArray*)frequentSitesWithLimit:(NSUInteger)limit;
- (void)hideFrequentSiteOfAddress:(NSString*)address;
- (NSArray*)bookmarks;
- (BOOL)isBookmarked:(NSString*)address;
- (void)addBookmarkWithAddress:(NSString*)address title:(NSString*)title;
- (void)removeBookmarkWithAddress:(NSString*)address;
- (NSArray*)entriesMatching:(NSString*)text limit:(NSUInteger)limit;

@end
