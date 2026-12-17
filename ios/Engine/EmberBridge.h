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

@interface BoardPieceScan : NSObject
@property (nonatomic, assign) BOOL valid;
@property (nonatomic, copy) NSString *placement;
@property (nonatomic, copy) NSString *fen;
@property (nonatomic, assign) BOOL whiteOnBottom;
@property (nonatomic, copy) NSString *inferredTurn;
@property (nonatomic, assign) BOOL turnCertain;
@property (nonatomic, assign) NSInteger whiteCount;
@property (nonatomic, assign) NSInteger blackCount;
@property (nonatomic, assign) float meanConfidence;
@end

@interface EmberBridge : NSObject
+ (instancetype)shared;
- (BOOL)loadWeightsAtPath:(NSString *)path;
- (BOOL)loadPieceTemplatesAtPath:(NSString *)path;
- (BOOL)hasRound119;
- (BOOL)hasPieceScanner;
- (EmberAnalysis *)analyzeFEN:(NSString *)fen
                   movetimeMs:(NSInteger)movetimeMs
                 modelFreedom:(NSInteger)modelFreedom;
- (NSInteger)marginCpForFreedom:(NSInteger)modelFreedom;
- (BoardPieceScan *)scanBoard352RGBA:(NSData *)rgbaData
                 orientationOverride:(NSInteger)orientationOverride
                        fallbackTurn:(NSString *)fallbackTurn;
@end

NS_ASSUME_NONNULL_END
