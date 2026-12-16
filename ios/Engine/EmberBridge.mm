#import "EmberBridge.h"
#include "EmberEngine.hpp"

@implementation EmberAnalysis
@end

@implementation EmberBridge {
    algochess::EmberEngine _engine;
}

+ (instancetype)shared {
    static EmberBridge *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[EmberBridge alloc] init];
        NSString *path = [[NSBundle mainBundle] pathForResource:@"round119" ofType:@"bin"];
        if (path) {
            [instance loadWeightsAtPath:path];
        }
    });
    return instance;
}

- (BOOL)loadWeightsAtPath:(NSString *)path {
    return _engine.loadRound119Weights(std::string([path UTF8String])) ? YES : NO;
}

- (BOOL)hasRound119 {
    return _engine.hasRound119() ? YES : NO;
}

- (EmberAnalysis *)analyzeFEN:(NSString *)fen movetimeMs:(NSInteger)movetimeMs {
    algochess::AnalysisResult r = _engine.analyze(std::string([fen UTF8String]), (int)movetimeMs);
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

@end
