#import <Foundation/Foundation.h>

@interface MHSearchEngine : NSObject {
    NSString* _identifier;
    NSString* _name;
    NSString* _addressPrefix;
}

@property (nonatomic, readonly) NSString* identifier;
@property (nonatomic, readonly) NSString* name;

+ (NSArray*)availableEngines;
+ (MHSearchEngine*)selectedEngine;
+ (void)selectEngine:(MHSearchEngine*)engine;
+ (BOOL)isAddress:(NSString*)input;
- (NSString*)addressForQuery:(NSString*)query;

@end
