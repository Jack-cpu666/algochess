#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EmberAnalysis : NSObject
@property (nonatomic, copy) NSString *fen;
@property (nonatomic, copy) NSString *best;
@property (nonatomic, copy) NSString *san;
@property (nonatomic, copy) NSString *endReason;
@property (nonatomic, copy) NSString *mode;
@property (nonatomic, copy) NSString *error;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *moves;
@end

@interface EmberBridge : NSObject
+ (instancetype)shared;
- (BOOL)loadWeightsAtPath:(NSString *)path;
- (BOOL)hasRound119;
- (EmberAnalysis *)analyzeFEN:(NSString *)fen movetimeMs:(NSInteger)movetimeMs;
@end

NS_ASSUME_NONNULL_END
