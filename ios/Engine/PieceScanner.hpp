#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace algochess {

struct ScanResult {
    bool valid = false;
    std::string placement;     // Always populated (even if <2 kings) for live debug board display
    std::string fen;           // Full inferred FEN
    bool whiteOnBottom = true;
    char inferredTurn = 'w';   // 'w' or 'b'
    bool turnCertain = false;  // true if inferred from last-move highlight, check, or starting position
    int whiteCount = 0;
    int blackCount = 0;
    float meanConfidence = 0.0f;
};

class PieceScanner {
public:
    PieceScanner();
    ~PieceScanner();

    bool loadTemplates(const std::string& path);
    bool isLoaded() const { return loaded_; }

    /// Scan a 352x352 RGBA cropped chess board (44x44 per square, bytesPerRow = 352 * 4).
    /// Supports both:
    ///   - Exact RoChess 2-stage matching (on_squares light/dark + transparent fallback)
    ///   - Auto-selected multi-bank transparent matching (RoChess & Chess.com Neo) for any board theme!
    /// orientationOverride: -1 = auto, 0 = white on bottom, 1 = black on bottom (flipped)
    /// fallbackTurn: 'w' or 'b'
    ScanResult scanBoard352RGBA(
        const uint8_t* rgba352,
        int orientationOverride = -1,
        char fallbackTurn = 'w'
    ) const;

private:
    struct TransTemplate {
        char symbol = '.';
        // Centered 44x44 transparent template cropped to 38x42 for live-bg composited matching
        std::vector<float> transR, transG, transB, transA;
    };

    struct OnSquareTemplate {
        char symbol = '.';
        int cropW = 34;
        int cropH = 40;
        std::vector<float> lightR, lightG, lightB;
        double lightDenom = 1.0;
        std::vector<float> darkR, darkG, darkB;
        double darkDenom = 1.0;
    };

    bool loaded_ = false;
    std::vector<OnSquareTemplate> roOnSquare_;
    std::vector<std::vector<TransTemplate>> banks_; // banks_[0] = RoChess, banks_[1] = Chess.com Neo
};

} // namespace algochess
