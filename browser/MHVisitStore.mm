#import "MHVisitStore.h"

#import "MHSiteIconStore.h"

#include <sqlite3.h>

namespace {

constexpr int kMaximumVisits = 5000;
constexpr int kBusyTimeout = 250;
constexpr int kMinimumFrequentVisits = 2;
constexpr NSUInteger kExaminedVisits = 300;
constexpr const char* kVisitColumns = "SELECT v.address, v.title, v.time, EXISTS(SELECT 1 FROM bookmarks b WHERE b.address = v.address) FROM visits v ";

class Statement {
public:
    Statement(sqlite3* database, const char* sql)
        : m_database(database)
    {
        if (database && sqlite3_prepare_v2(database, sql, -1, &m_statement, nullptr) != SQLITE_OK)
            NSLog(@"Matterhorn history query failed: %s", sqlite3_errmsg(database));
    }

    ~Statement() { sqlite3_finalize(m_statement); }

    Statement(const Statement&) = delete;
    Statement& operator=(const Statement&) = delete;

    Statement& bind(NSString* text)
    {
        if (m_statement)
            sqlite3_bind_text(m_statement, ++m_parameter, text ? [text UTF8String] : "", -1, SQLITE_TRANSIENT);
        return *this;
    }

    Statement& bind(double value)
    {
        if (m_statement)
            sqlite3_bind_double(m_statement, ++m_parameter, value);
        return *this;
    }

    Statement& bind(NSUInteger value)
    {
        if (m_statement)
            sqlite3_bind_int64(m_statement, ++m_parameter, static_cast<sqlite3_int64>(value));
        return *this;
    }

    bool next()
    {
        if (!m_statement)
            return false;
        const int result = sqlite3_step(m_statement);
        if (result != SQLITE_ROW && result != SQLITE_DONE)
            NSLog(@"Matterhorn history step failed: %s", sqlite3_errmsg(m_database));
        return result == SQLITE_ROW;
    }

    NSString* text(int column) const
    {
        const unsigned char* value = sqlite3_column_text(m_statement, column);
        NSString* result = value ? [NSString stringWithUTF8String:reinterpret_cast<const char*>(value)] : nil;
        return result ? result : @"";
    }

    double number(int column) const { return sqlite3_column_double(m_statement, column); }

private:
    sqlite3* m_database;
    sqlite3_stmt* m_statement { nullptr };
    int m_parameter { 0 };
};

void execute(sqlite3* database, const char* sql)
{
    Statement(database, sql).next();
}

void containsIgnoringCase(sqlite3_context* context, int count, sqlite3_value** values)
{
    NSAutoreleasePool* pool = [[NSAutoreleasePool alloc] init];
    const char* needle = reinterpret_cast<const char*>(sqlite3_value_text(values[0]));
    const char* haystack = reinterpret_cast<const char*>(sqlite3_value_text(values[1]));
    NSString* text = haystack ? [NSString stringWithUTF8String:haystack] : nil;
    NSString* wanted = needle ? [NSString stringWithUTF8String:needle] : nil;
    const BOOL found = text && wanted && [text rangeOfString:wanted options:NSCaseInsensitiveSearch].location != NSNotFound;
    sqlite3_result_int(context, found);
    [pool release];
}

}

@interface MHVisit ()

- (id)initWithStatement:(const Statement&)statement;

@end

@implementation MHVisit

@synthesize address = _address;
@synthesize title = _title;
@synthesize time = _time;
@synthesize bookmarked = _bookmarked;

- (id)initWithStatement:(const Statement&)statement
{
    self = [super init];
    if (self) {
        _address = [statement.text(0) copy];
        _title = [statement.text(1) copy];
        _time = statement.number(2);
        _bookmarked = statement.number(3) != 0;
    }
    return self;
}

- (id)initWithAddress:(NSString*)address title:(NSString*)title time:(NSTimeInterval)time
{
    self = [super init];
    if (self) {
        _address = [address copy];
        _title = [title copy];
        _time = time;
    }
    return self;
}

- (void)dealloc
{
    [_address release];
    [_title release];
    [super dealloc];
}

@end

namespace {

NSArray* visitsFrom(Statement& statement)
{
    NSMutableArray* visits = [NSMutableArray array];
    while (statement.next()) {
        MHVisit* visit = [[MHVisit alloc] initWithStatement:statement];
        [visits addObject:visit];
        [visit release];
    }
    return visits;
}

}

@interface MHFrequentSite : NSObject {
@public
    NSString* site;
    NSString* address;
    NSTimeInterval time;
    int visits;
    int addressVisits;
}

- (MHVisit*)visit;
- (NSComparisonResult)compareFrequency:(MHFrequentSite*)other;

@end

@implementation MHFrequentSite

- (void)dealloc
{
    [site release];
    [address release];
    [super dealloc];
}

- (MHVisit*)visit
{
    NSString* shown = addressVisits * 2 >= visits ? address : [[NSURL URLWithString:@"/" relativeToURL:[NSURL URLWithString:address]] absoluteString];
    return [[[MHVisit alloc] initWithAddress:shown title:site time:time] autorelease];
}

- (NSComparisonResult)compareFrequency:(MHFrequentSite*)other
{
    if (visits != other->visits)
        return visits > other->visits ? NSOrderedAscending : NSOrderedDescending;
    return time > other->time ? NSOrderedAscending : time < other->time ? NSOrderedDescending : NSOrderedSame;
}

@end

@implementation MHVisitStore

- (id)initWithPath:(NSString*)path
{
    self = [super init];
    if (!self)
        return nil;
    if (sqlite3_open([path fileSystemRepresentation], &_database) != SQLITE_OK) {
        NSLog(@"Matterhorn could not open history: %s", sqlite3_errmsg(_database));
        sqlite3_close(_database);
        _database = nullptr;
        return self;
    }
    sqlite3_busy_timeout(_database, kBusyTimeout);
    sqlite3_create_function(_database, "contains", 2, SQLITE_UTF8, nullptr, &containsIgnoringCase, nullptr, nullptr);
    execute(_database, "PRAGMA synchronous = NORMAL");
    execute(_database, "CREATE TABLE IF NOT EXISTS visits (address TEXT PRIMARY KEY, title TEXT NOT NULL, time REAL NOT NULL, count INTEGER NOT NULL)");
    execute(_database, "CREATE INDEX IF NOT EXISTS visits_by_time ON visits (time)");
    execute(_database, "CREATE TABLE IF NOT EXISTS bookmarks (address TEXT PRIMARY KEY, title TEXT NOT NULL, time REAL NOT NULL)");
    execute(_database, "CREATE TABLE IF NOT EXISTS hidden_sites (site TEXT PRIMARY KEY)");
    return self;
}

- (void)dealloc
{
    sqlite3_close(_database);
    [super dealloc];
}

- (void)recordVisitToAddress:(NSString*)address title:(NSString*)title
{
    const double now = [NSDate timeIntervalSinceReferenceDate];
    execute(_database, "BEGIN");
    Statement(_database, "INSERT OR IGNORE INTO visits (address, title, time, count) VALUES (?, '', 0, 0)").bind(address).next();
    Statement(_database, "UPDATE visits SET title = ?, time = ?, count = count + 1 WHERE address = ?").bind(title).bind(now).bind(address).next();
    Statement(_database, "DELETE FROM visits WHERE time < (SELECT time FROM visits ORDER BY time DESC LIMIT 1 OFFSET ?)")
        .bind(static_cast<NSUInteger>(kMaximumVisits - 1)).next();
    execute(_database, "COMMIT");
}

- (void)setTitle:(NSString*)title ofVisitToAddress:(NSString*)address
{
    Statement(_database, "UPDATE visits SET title = ? WHERE address = ?").bind(title).bind(address).next();
}

- (NSArray*)recentVisitsBefore:(NSTimeInterval)time limit:(NSUInteger)limit
{
    Statement statement(_database, [[NSString stringWithFormat:@"%sWHERE v.time < ? ORDER BY v.time DESC LIMIT ?", kVisitColumns] UTF8String]);
    statement.bind(time).bind(limit);
    return visitsFrom(statement);
}

- (void)removeVisitToAddress:(NSString*)address
{
    Statement(_database, "DELETE FROM visits WHERE address = ?").bind(address).next();
}

- (void)removeVisitsSince:(NSTimeInterval)time
{
    Statement(_database, "DELETE FROM visits WHERE time >= ?").bind(time).next();
    if (time <= 0)
        execute(_database, "DELETE FROM hidden_sites");
}

- (NSArray*)frequentSitesWithLimit:(NSUInteger)limit
{
    NSMutableSet* hidden = [NSMutableSet set];
    Statement excluded(_database, "SELECT site FROM hidden_sites");
    while (excluded.next())
        [hidden addObject:excluded.text(0)];
    Statement bookmarked(_database, "SELECT address FROM bookmarks");
    while (bookmarked.next()) {
        NSString* site = [MHSiteIconStore siteOfAddress:bookmarked.text(0)];
        if (site)
            [hidden addObject:site];
    }
    NSMutableDictionary* sites = [NSMutableDictionary dictionary];
    Statement visits(_database, "SELECT address, time, count FROM visits ORDER BY count DESC, time DESC LIMIT ?");
    visits.bind(kExaminedVisits);
    while (visits.next()) {
        NSString* address = visits.text(0);
        NSString* name = [MHSiteIconStore siteOfAddress:address];
        if (![name length] || [hidden containsObject:name])
            continue;
        const int count = static_cast<int>(visits.number(2));
        MHFrequentSite* site = [sites objectForKey:name];
        if (!site) {
            site = [[[MHFrequentSite alloc] init] autorelease];
            site->site = [name copy];
            site->address = [address copy];
            site->addressVisits = count;
            [sites setObject:site forKey:name];
        }
        site->visits += count;
        site->time = MAX(site->time, visits.number(1));
    }
    NSMutableArray* frequent = [NSMutableArray array];
    for (MHFrequentSite* site in [[sites allValues] sortedArrayUsingSelector:@selector(compareFrequency:)]) {
        if ([frequent count] == limit || site->visits < kMinimumFrequentVisits)
            break;
        [frequent addObject:[site visit]];
    }
    return frequent;
}

- (void)hideFrequentSiteOfAddress:(NSString*)address
{
    Statement(_database, "INSERT OR IGNORE INTO hidden_sites (site) VALUES (?)").bind([MHSiteIconStore siteOfAddress:address]).next();
}

- (NSArray*)bookmarks
{
    Statement statement(_database, "SELECT address, title, time, 1 FROM bookmarks ORDER BY time");
    return visitsFrom(statement);
}

- (BOOL)isBookmarked:(NSString*)address
{
    return Statement(_database, "SELECT 1 FROM bookmarks WHERE address = ?").bind(address).next();
}

- (void)addBookmarkWithAddress:(NSString*)address title:(NSString*)title
{
    Statement(_database, "INSERT OR REPLACE INTO bookmarks (address, title, time) VALUES (?, ?, ?)")
        .bind(address).bind(title).bind([NSDate timeIntervalSinceReferenceDate]).next();
}

- (void)removeBookmarkWithAddress:(NSString*)address
{
    Statement(_database, "DELETE FROM bookmarks WHERE address = ?").bind(address).next();
}

- (NSArray*)entriesMatching:(NSString*)text limit:(NSUInteger)limit
{
    Statement statement(_database,
        "SELECT found.address, COALESCE(b.title, v.title), COALESCE(v.time, b.time), b.address IS NOT NULL FROM ("
        "SELECT address FROM bookmarks WHERE contains(?1, address) OR contains(?1, title) UNION "
        "SELECT address FROM visits WHERE contains(?1, address) OR contains(?1, title)) found "
        "LEFT JOIN bookmarks b ON b.address = found.address LEFT JOIN visits v ON v.address = found.address "
        "ORDER BY b.address IS NOT NULL DESC, v.count DESC, v.time DESC LIMIT ?2");
    statement.bind(text).bind(limit);
    return visitsFrom(statement);
}

@end
