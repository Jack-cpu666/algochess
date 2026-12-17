#import "EmberBridge.h"
#include "EmberEngine.hpp"
#include "PieceScanner.hpp"

@implementation EmberAnalysis
@end

@implementation BoardPieceScan
@end

@implementation EmberBridge {
    algochess::EmberEngine _engine;
    algochess::PieceScanner _scanner;
}

+ (instancetype)shared {
    static EmberBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[EmberBridge alloc] init];
        NSString *weightsPath = [[NSBundle mainBundle] pathForResource:@"round119" ofType:@"bin"];
        if (weightsPath) {
            [instance loadWeightsAtPath:weightsPath];
        }
        NSString *piecesPath = [[NSBundle mainBundle] pathForResource:@"pieces" ofType:@"bin"];
        if (piecesPath) {
            [instance loadPieceTemplatesAtPath:piecesPath];
        }
    });
    return instance;
}

- (BOOL)loadWeightsAtPath:(NSString *)path {
    return _engine.loadRound119Weights(std::string([path UTF8String])) ? YES : NO;
}

- (BOOL)loadPieceTemplatesAtPath:(NSString *)path {
    return _scanner.loadTemplates(std::string([path UTF8String])) ? YES : NO;
}

- (BOOL)hasRound119 {
    return _engine.hasRound119() ? YES : NO;
}

- (BOOL)hasPieceScanner {
    return _scanner.isLoaded() ? YES : NO;
}

- (NSInteger)marginCpForFreedom:(NSInteger)modelFreedom {
    return (NSInteger)algochess::EmberEngine::marginCpForFreedom((int)modelFreedom);
}

- (EmberAnalysis *)analyzeFEN:(NSString *)fen
                   movetimeMs:(NSInteger)movetimeMs
                 modelFreedom:(NSInteger)modelFreedom {
    algochess::AnalysisResult r = _engine.analyze(std::string([fen UTF8String]), (int)movetimeMs, (int)modelFreedom);
    EmberAnalysis *out = [[EmberAnalysis alloc] init];
    out.fen = [NSString stringWithUTF8String:r.fen.c_str()];
    out.best = [NSString stringWithUTF8String:r.best.c_str()];
    out.san = [NSString stringWithUTF8String:r.san.c_str()];
    out.endReason = [NSString stringWithUTF8String:r.end.c_str()];
    out.mode = [NSString stringWithUTF8String:r.mode.c_str()];
    out.error = [NSString stringWithUTF8String:r.error.c_str()];
    NSMutableDictionary<NSString *, NSString *> *dict = [NSMutableDictionary dictionaryWithCapacity:r.moves.size()];
    for (const auto &kv : r.moves) {
        NSString *k = [NSString stringWithUTF8String:kv.first.c_str()];
        NSString *v = [NSString stringWithUTF8String:kv.second.c_str()];
        dict[k] = v;
    }
    out.moves = dict;
    return out;
}

- (BoardPieceScan *)scanBoard352RGBA:(NSData *)rgbaData
                 orientationOverride:(NSInteger)orientationOverride
                        fallbackTurn:(NSString *)fallbackTurn {
    BoardPieceScan *out = [[BoardPieceScan alloc] init];
    if (rgbaData.length < 352 * 352 * 4) {
        out.valid = NO;
        out.placement = @"";
        out.fen = @"";
        out.inferredTurn = @"w";
        return out;
    }
    char turnChar = ([fallbackTurn isEqualToString:@"b"]) ? 'b' : 'w';
    algochess::ScanResult r = _scanner.scanBoard352RGBA(
        static_cast<const uint8_t *>(rgbaData.bytes),
        (int)orientationOverride,
        turnChar
    );
    out.valid = r.valid ? YES : NO;
    out.placement = [NSString stringWithUTF8String:r.placement.c_str()];
    out.fen = [NSString stringWithUTF8String:r.fen.c_str()];
    out.whiteOnBottom = r.whiteOnBottom ? YES : NO;
    out.inferredTurn = (r.inferredTurn == 'b') ? @"b" : @"w";
    out.turnCertain = r.turnCertain ? YES : NO;
    out.whiteCount = r.whiteCount;
    out.blackCount = r.blackCount;
    out.meanConfidence = r.meanConfidence;
    return out;
}

@end
