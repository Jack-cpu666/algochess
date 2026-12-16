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
    bool turnCertain = false;  // true if inferred from last-move highlight or starting position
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
    /// Matches /home/hmad/Desktop/chess/detector.py 2-stage logic:
    ///   1. Unmasked TM_CCOEFF_NORMED against exact RoChess on_squares (light/dark) templates
    ///   2. Live-background composited transparent template matching for highlighted squares / fallback
    /// orientationOverride: -1 = auto, 0 = white on bottom, 1 = black on bottom (flipped)
    /// fallbackTurn: 'w' or 'b'
    ScanResult scanBoard352RGBA(
        const uint8_t* rgba352,
        int orientationOverride = -1,
        char fallbackTurn = 'w'
    ) const;

private:
    struct Template {
        char symbol = '.';
        int cropW = 34;
        int cropH = 40;
        // Zero-mean pre-normalized on_squares templates (light & dark)
        std::vector<float> lightR, lightG, lightB;
        double lightDenom = 1.0;
        std::vector<float> darkR, darkG, darkB;
        double darkDenom = 1.0;
        // Centered 44x44 transparent template cropped to 38x42 for live-bg composited matching
        std::vector<float> transR, transG, transB, transA;
    };

    bool loaded_ = false;
    std::vector<Template> templates_;
};

} // namespace algochess
