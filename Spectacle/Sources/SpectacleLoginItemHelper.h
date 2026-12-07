#import <Foundation/Foundation.h>

@interface SpectacleLoginItemHelper : NSObject

+ (BOOL)isLoginItemEnabled;
+ (BOOL)setLoginItemEnabled:(BOOL)enabled error:(NSError **)error;

@end
