#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace algochess {

struct ScanResult {
    bool valid = false;
    std::string placement;     // FEN piece-placement field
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

    /// Scan a 256x256 RGBA cropped chess board (bytesPerRow = 256 * 4).
    /// orientationOverride: -1 = auto, 0 = white on bottom, 1 = black on bottom (flipped)
    /// fallbackTurn: 'w' or 'b' used when no last-move highlight is detected
    ScanResult scanBoard256RGBA(
        const uint8_t* rgba256,
        int orientationOverride = -1,
        char fallbackTurn = 'w'
    ) const;

private:
    struct Template {
        char symbol = '.';
        // Stored on interior 28x30 window (x=2..29, y=1..30) for fast full-silhouette matching.
        std::vector<float> r;
        std::vector<float> g;
        std::vector<float> b;
        std::vector<float> a; // alpha in [0..1]
    };

    bool loaded_ = false;
    std::vector<Template> templates_;
};

} // namespace algochess
