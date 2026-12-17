#include "PieceScanner.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <sstream>
#include <utility>
#include <vector>

namespace algochess {
namespace {

constexpr int kCell = 44;
constexpr int kBoard = kCell * 8; // 352
constexpr int kPad = 4;
constexpr int kPatch = kCell + 2 * kPad; // 52

// Exact RoChess default square RGB (converted from detector.py BGR [242,234,227] & [160,127,94]).
constexpr float kRoLightR = 227.0f, kRoLightG = 234.0f, kRoLightB = 242.0f;
constexpr float kRoDarkR  =  94.0f, kRoDarkG  = 127.0f, kRoDarkB  = 160.0f;

// Transparent full-silhouette window inside 44x44 cell
constexpr int kTWinX0 = 3;
constexpr int kTWinY0 = 1;
constexpr int kTWinW  = 38;
constexpr int kTWinH  = 42;
constexpr int kTWinN  = kTWinW * kTWinH;

float medianOf(std::vector<float>& v) {
    if (v.empty()) return 0.0f;
    size_t mid = v.size() / 2;
    std::nth_element(v.begin(), v.begin() + mid, v.end());
    return v[mid];
}

inline float rgbDist(float r1, float g1, float b1, float r2, float g2, float b2) {
    float dr = r1 - r2, dg = g1 - g2, db = b1 - b2;
    return std::sqrt(dr * dr + dg * dg + db * db);
}

struct SquareMeta {
    float bgR = 0, bgG = 0, bgB = 0;
    bool isLight = false;
    bool isEmpty = true;
    bool isHighlighted = false;
    char piece = '.';
    char rawBest = '.';
    float confidence = 0.0f;
};

void buildZeroMeanRGB(
    const std::vector<uint8_t>& rgb,
    int count,
    std::vector<float>& outR,
    std::vector<float>& outG,
    std::vector<float>& outB,
    double& outDenom
) {
    outR.resize(count);
    outG.resize(count);
    outB.resize(count);
    double sR = 0, sG = 0, sB = 0;
    for (int i = 0; i < count; i++) {
        float r = rgb[i * 3], g = rgb[i * 3 + 1], b = rgb[i * 3 + 2];
        outR[i] = r; outG[i] = g; outB[i] = b;
        sR += r; sG += g; sB += b;
    }
    float mR = float(sR / count), mG = float(sG / count), mB = float(sB / count);
    double sq = 0;
    for (int i = 0; i < count; i++) {
        outR[i] -= mR;
        outG[i] -= mG;
        outB[i] -= mB;
        sq += double(outR[i]) * outR[i] + double(outG[i]) * outG[i] + double(outB[i]) * outB[i];
    }
    outDenom = std::sqrt(std::max(1.0, sq));
}

void buildCenteredTrans(
    const std::vector<uint8_t>& transRGBA,
    int tw,
    int th,
    std::vector<float>& outR,
    std::vector<float>& outG,
    std::vector<float>& outB,
    std::vector<float>& outA
) {
    std::vector<float> fullR(kCell * kCell, 0.0f);
    std::vector<float> fullG(kCell * kCell, 0.0f);
    std::vector<float> fullB(kCell * kCell, 0.0f);
    std::vector<float> fullA(kCell * kCell, 0.0f);
    int ox = (kCell - tw) / 2;
    int oy = (kCell - th) / 2;
    for (int y = 0; y < th; y++) {
        for (int x = 0; x < tw; x++) {
            int si = (y * tw + x) * 4;
            int di = (oy + y) * kCell + (ox + x);
            fullR[di] = float(transRGBA[si]);
            fullG[di] = float(transRGBA[si + 1]);
            fullB[di] = float(transRGBA[si + 2]);
            fullA[di] = float(transRGBA[si + 3]) / 255.0f;
        }
    }
    outR.resize(kTWinN);
    outG.resize(kTWinN);
    outB.resize(kTWinN);
    outA.resize(kTWinN);
    int k = 0;
    for (int y = kTWinY0; y < kTWinY0 + kTWinH; y++) {
        for (int x = kTWinX0; x < kTWinX0 + kTWinW; x++, k++) {
            int di = y * kCell + x;
            outR[k] = fullR[di];
            outG[k] = fullG[di];
            outB[k] = fullB[di];
            outA[k] = fullA[di];
        }
    }
}

void buildPatch(
    const uint8_t* rgba352,
    int r,
    int c,
    float bgR,
    float bgG,
    float bgB,
    float* patchR,
    float* patchG,
    float* patchB
) {
    for (int i = 0; i < kPatch * kPatch; i++) {
        patchR[i] = bgR;
        patchG[i] = bgG;
        patchB[i] = bgB;
    }
    int y0 = r * kCell, x0 = c * kCell;
    for (int y = 0; y < kCell; y++) {
        for (int x = 0; x < kCell; x++) {
            const uint8_t* p = rgba352 + ((y0 + y) * kBoard + (x0 + x)) * 4;
            int idx = (y + kPad) * kPatch + (x + kPad);
            patchR[idx] = p[0];
            patchG[idx] = p[1];
            patchB[idx] = p[2];
        }
    }
}

} // namespace

PieceScanner::PieceScanner() = default;
PieceScanner::~PieceScanner() = default;

bool PieceScanner::loadTemplates(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return false;
    char magic[4] = {};
    in.read(magic, 4);
    bool isV45 = (std::memcmp(magic, "RC45", 4) == 0);
    bool isV44 = (std::memcmp(magic, "RC44", 4) == 0);
    if (!isV45 && !isV44) return false;

    uint32_t hdr[5] = {};
    in.read(reinterpret_cast<char*>(hdr), isV45 ? 20 : 16);
    if (!in || hdr[0] != 12 || hdr[1] != kCell) return false;

    int cropW = int(hdr[2]);
    int cropH = int(hdr[3]);
    int cropN = cropW * cropH;
    uint32_t extraBanks = isV45 ? hdr[4] : 0;
    if (cropW < 8 || cropW > kCell || cropH < 8 || cropH > kCell || extraBanks > 8) return false;

    roOnSquare_.clear();
    roOnSquare_.reserve(12);
    banks_.clear();
    banks_.resize(1 + extraBanks);
    banks_[0].reserve(12);

    std::vector<uint8_t> lightRGB(size_t(cropN) * 3);
    std::vector<uint8_t> darkRGB(size_t(cropN) * 3);

    // Bank 0: RoChess (on_squares + transparent)
    for (uint32_t i = 0; i < hdr[0]; i++) {
        char sym = '.';
        uint8_t dims[3] = {};
        in.read(&sym, 1);
        in.read(reinterpret_cast<char*>(dims), 3);
        int tw = dims[0], th = dims[1];
        if (!in || tw < 4 || tw > kCell || th < 4 || th > kCell) return false;

        in.read(reinterpret_cast<char*>(lightRGB.data()), static_cast<std::streamsize>(lightRGB.size()));
        in.read(reinterpret_cast<char*>(darkRGB.data()), static_cast<std::streamsize>(darkRGB.size()));
        std::vector<uint8_t> transRGBA(size_t(tw) * size_t(th) * 4);
        in.read(reinterpret_cast<char*>(transRGBA.data()), static_cast<std::streamsize>(transRGBA.size()));
        if (!in) return false;

        OnSquareTemplate os;
        os.symbol = sym;
        os.cropW = cropW;
        os.cropH = cropH;
        buildZeroMeanRGB(lightRGB, cropN, os.lightR, os.lightG, os.lightB, os.lightDenom);
        buildZeroMeanRGB(darkRGB, cropN, os.darkR, os.darkG, os.darkB, os.darkDenom);
        roOnSquare_.push_back(std::move(os));

        TransTemplate tt;
        tt.symbol = sym;
        buildCenteredTrans(transRGBA, tw, th, tt.transR, tt.transG, tt.transB, tt.transA);
        banks_[0].push_back(std::move(tt));
    }

    // Extra banks (e.g. Bank 1: Chess.com Neo transparent)
    for (uint32_t b = 0; b < extraBanks; b++) {
        banks_[1 + b].reserve(12);
        for (uint32_t i = 0; i < hdr[0]; i++) {
            char sym = '.';
            uint8_t dims[3] = {};
            in.read(&sym, 1);
            in.read(reinterpret_cast<char*>(dims), 3);
            int tw = dims[0], th = dims[1];
            if (!in || tw < 4 || tw > kCell || th < 4 || th > kCell) return false;
            std::vector<uint8_t> transRGBA(size_t(tw) * size_t(th) * 4);
            in.read(reinterpret_cast<char*>(transRGBA.data()), static_cast<std::streamsize>(transRGBA.size()));
            if (!in) return false;

            TransTemplate tt;
            tt.symbol = sym;
            buildCenteredTrans(transRGBA, tw, th, tt.transR, tt.transG, tt.transB, tt.transA);
            banks_[1 + b].push_back(std::move(tt));
        }
    }

    loaded_ = true;
    return true;
}

ScanResult PieceScanner::scanBoard352RGBA(
    const uint8_t* rgba352,
    int orientationOverride,
    char fallbackTurn
) const {
    ScanResult res;
    res.inferredTurn = (fallbackTurn == 'b') ? 'b' : 'w';
    if (!loaded_ || !rgba352 || banks_.empty()) return res;

    SquareMeta grid[8][8];

    // Pass 1: measure square backgrounds (matching detector.py _square_appearance & _is_empty_square).
    std::vector<float> p0R, p0G, p0B, p1R, p1G, p1B;
    p0R.reserve(32); p0G.reserve(32); p0B.reserve(32);
    p1R.reserve(32); p1G.reserve(32); p1B.reserve(32);
    std::vector<std::pair<int, int>> nonEmptyCells;
    nonEmptyCells.reserve(32);

    for (int r = 0; r < 8; r++) {
        for (int c = 0; c < 8; c++) {
            int y0 = r * kCell, x0 = c * kCell;
            std::vector<float> er, eg, eb;
            er.reserve(80); eg.reserve(80); eb.reserve(80);
            for (int y = 3; y <= 7; y += 2) {
                for (int x = 11; x <= 33; x += 2) {
                    const uint8_t* p = rgba352 + ((y0 + y) * kBoard + (x0 + x)) * 4;
                    er.push_back(p[0]); eg.push_back(p[1]); eb.push_back(p[2]);
                }
            }
            for (int y = 11; y <= 32; y += 2) {
                for (int x : {3, 5, 39}) {
                    const uint8_t* p = rgba352 + ((y0 + y) * kBoard + (x0 + x)) * 4;
                    er.push_back(p[0]); eg.push_back(p[1]); eb.push_back(p[2]);
                }
            }
            float bgR = medianOf(er), bgG = medianOf(eg), bgB = medianOf(eb);
            grid[r][c].bgR = bgR;
            grid[r][c].bgG = bgG;
            grid[r][c].bgB = bgB;

            if (((r + c) & 1) == 0) {
                p0R.push_back(bgR); p0G.push_back(bgG); p0B.push_back(bgB);
            } else {
                p1R.push_back(bgR); p1G.push_back(bgG); p1B.push_back(bgB);
            }

            // Interior standard deviation check (avoids rank/file corner labels & border seams)
            double sR = 0, sG = 0, sB = 0, qR = 0, qG = 0, qB = 0;
            int n = 0;
            for (int y = 7; y < 35; y++) {
                for (int x = 8; x < 36; x++) {
                    const uint8_t* p = rgba352 + ((y0 + y) * kBoard + (x0 + x)) * 4;
                    double R = p[0], G = p[1], B = p[2];
                    sR += R; sG += G; sB += B;
                    qR += R * R; qG += G * G; qB += B * B;
                    n++;
                }
            }
            double vR = std::max(0.0, qR / n - (sR / n) * (sR / n));
            double vG = std::max(0.0, qG / n - (sG / n) * (sG / n));
            double vB = std::max(0.0, qB / n - (sB / n) * (sB / n));
            double maxStd = std::sqrt(std::max({vR, vG, vB}));
            grid[r][c].isEmpty = (maxStd < 8.5);
            if (!grid[r][c].isEmpty) nonEmptyCells.emplace_back(r, c);
        }
    }

    float m0R = medianOf(p0R), m0G = medianOf(p0G), m0B = medianOf(p0B);
    float m1R = medianOf(p1R), m1G = medianOf(p1G), m1B = medianOf(p1B);
    bool isRoChessTheme =
        (rgbDist(m0R, m0G, m0B, kRoLightR, kRoLightG, kRoLightB) < 35.0f &&
         rgbDist(m1R, m1G, m1B, kRoDarkR, kRoDarkG, kRoDarkB) < 35.0f);

    float patchR[kPatch * kPatch];
    float patchG[kPatch * kPatch];
    float patchB[kPatch * kPatch];
    float compR[kTWinN], compG[kTWinN], compB[kTWinN];

    auto matchCompositedBank = [&](
        const std::vector<TransTemplate>& bank,
        float bgR, float bgG, float bgB,
        char& outSym, float& outScore
    ) {
        outSym = '.';
        outScore = -2.0f;
        for (const auto& t : bank) {
            double tSR = 0, tSG = 0, tSB = 0;
            for (int k = 0; k < kTWinN; k++) {
                float a = t.transA[k], inv = 1.0f - a;
                float cr = a * t.transR[k] + inv * bgR;
                float cg = a * t.transG[k] + inv * bgG;
                float cb = a * t.transB[k] + inv * bgB;
                compR[k] = cr; compG[k] = cg; compB[k] = cb;
                tSR += cr; tSG += cg; tSB += cb;
            }
            float tmR = float(tSR / kTWinN), tmG = float(tSG / kTWinN), tmB = float(tSB / kTWinN);
            double tSq = 0;
            for (int k = 0; k < kTWinN; k++) {
                compR[k] -= tmR; compG[k] -= tmG; compB[k] -= tmB;
                tSq += double(compR[k]) * compR[k] + double(compG[k]) * compG[k] + double(compB[k]) * compB[k];
            }
            double tDenom = std::sqrt(std::max(1.0, tSq));

            auto evalShift = [&](int dx, int dy) -> float {
                int ox = kPad + kTWinX0 + dx;
                int oy = kPad + kTWinY0 + dy;
                if (ox < 0 || oy < 0 || ox + kTWinW > kPatch || oy + kTWinH > kPatch) return -2.0f;
                double pSR = 0, pSG = 0, pSB = 0, pSq = 0, dot = 0;
                int k = 0;
                for (int y = 0; y < kTWinH; y++) {
                    int rb = (oy + y) * kPatch + ox;
                    for (int x = 0; x < kTWinW; x++, k++) {
                        int pi = rb + x;
                        float R = patchR[pi], G = patchG[pi], B = patchB[pi];
                        pSR += R; pSG += G; pSB += B;
                        pSq += double(R) * R + double(G) * G + double(B) * B;
                        dot += double(R) * compR[k] + double(G) * compG[k] + double(B) * compB[k];
                    }
                }
                double pmR = pSR / kTWinN, pmG = pSG / kTWinN, pmB = pSB / kTWinN;
                double pVar = std::max(1.0, pSq - kTWinN * (pmR * pmR + pmG * pmG + pmB * pmB));
                return float(dot / (std::sqrt(pVar) * tDenom));
            };

            int bestDx = 0, bestDy = 0;
            float tplBest = -2.0f;
            for (int dy = -4; dy <= 4; dy += 2) {
                for (int dx = -4; dx <= 4; dx += 2) {
                    float sc = evalShift(dx, dy);
                    if (sc > tplBest) { tplBest = sc; bestDx = dx; bestDy = dy; }
                }
            }
            for (int dy = bestDy - 1; dy <= bestDy + 1; dy++) {
                for (int dx = bestDx - 1; dx <= bestDx + 1; dx++) {
                    float sc = evalShift(dx, dy);
                    if (sc > tplBest) tplBest = sc;
                }
            }
            if (tplBest > outScore) {
                outScore = tplBest;
                outSym = t.symbol;
            }
        }
    };

    // Auto-select piece template bank (RoChess vs Chess.com Neo) once per board on non-RoChess themes!
    size_t selectedBank = 0;
    if (!isRoChessTheme && banks_.size() > 1 && !nonEmptyCells.empty()) {
        std::vector<float> bankScoreSum(banks_.size(), 0.0f);
        size_t total = nonEmptyCells.size();
        size_t sampleCount = std::min<size_t>(6, total);
        for (size_t s = 0; s < sampleCount; s++) {
            size_t idx = (sampleCount == 1) ? 0 : (s * (total - 1)) / (sampleCount - 1);
            int r = nonEmptyCells[idx].first;
            int c = nonEmptyCells[idx].second;
            const auto& sq = grid[r][c];
            buildPatch(rgba352, r, c, sq.bgR, sq.bgG, sq.bgB, patchR, patchG, patchB);
            for (size_t b = 0; b < banks_.size(); b++) {
                char sym = '.';
                float sc = 0.0f;
                matchCompositedBank(banks_[b], sq.bgR, sq.bgG, sq.bgB, sym, sc);
                bankScoreSum[b] += std::max(0.0f, sc);
            }
        }
        float bestSum = -1.0f;
        for (size_t b = 0; b < banks_.size(); b++) {
            if (bankScoreSum[b] > bestSum) {
                bestSum = bankScoreSum[b];
                selectedBank = b;
            }
        }
    }

    int topWhite = 0, botWhite = 0, topBlack = 0, botBlack = 0;
    int whiteRowSum = 0, blackRowSum = 0;
    int wkRow = -1, bkRow = -1;
    bool hlWhite = false, hlBlack = false;
    bool checkWhite = false, checkBlack = false;
    float confSum = 0.0f;
    int pieceTotal = 0;

    constexpr float kConfidenceThreshold = 0.64f;

    // Pass 2: exact piece recognition across all 64 squares.
    for (int r = 0; r < 8; r++) {
        for (int c = 0; c < 8; c++) {
            SquareMeta& sq = grid[r][c];
            if (isRoChessTheme) {
                float dL = rgbDist(sq.bgR, sq.bgG, sq.bgB, kRoLightR, kRoLightG, kRoLightB);
                float dD = rgbDist(sq.bgR, sq.bgG, sq.bgB, kRoDarkR, kRoDarkG, kRoDarkB);
                sq.isHighlighted = (std::min(dL, dD) > 25.0f);
                sq.isLight = sq.isHighlighted ? (((r + c) & 1) == 0) : (dL <= dD);
            } else {
                float refR = ((r + c) & 1) == 0 ? m0R : m1R;
                float refG = ((r + c) & 1) == 0 ? m0G : m1G;
                float refB = ((r + c) & 1) == 0 ? m0B : m1B;
                sq.isHighlighted = (rgbDist(sq.bgR, sq.bgG, sq.bgB, refR, refG, refB) > 25.0f);
                sq.isLight = (((r + c) & 1) == 0);
            }

            if (sq.isEmpty) continue;

            buildPatch(rgba352, r, c, sq.bgR, sq.bgG, sq.bgB, patchR, patchG, patchB);

            auto matchUnmasked = [&](char& outSym, float& outScore) {
                outSym = '.';
                outScore = -2.0f;
                for (const auto& t : roOnSquare_) {
                    const auto& tR = sq.isLight ? t.lightR : t.darkR;
                    const auto& tG = sq.isLight ? t.lightG : t.darkG;
                    const auto& tB = sq.isLight ? t.lightB : t.darkB;
                    const double tDenom = sq.isLight ? t.lightDenom : t.darkDenom;
                    const int w = t.cropW, h = t.cropH, n = w * h;
                    const int baseOx = kPad + (kCell - w) / 2;
                    const int baseOy = kPad + (kCell - h) / 2;

                    auto evalShift = [&](int dx, int dy) -> float {
                        int ox = baseOx + dx, oy = baseOy + dy;
                        if (ox < 0 || oy < 0 || ox + w > kPatch || oy + h > kPatch) return -2.0f;
                        double pSR = 0, pSG = 0, pSB = 0, pSq = 0, dot = 0;
                        int k = 0;
                        for (int y = 0; y < h; y++) {
                            int rb = (oy + y) * kPatch + ox;
                            for (int x = 0; x < w; x++, k++) {
                                int pi = rb + x;
                                float R = patchR[pi], G = patchG[pi], B = patchB[pi];
                                pSR += R; pSG += G; pSB += B;
                                pSq += double(R) * R + double(G) * G + double(B) * B;
                                dot += double(R) * tR[k] + double(G) * tG[k] + double(B) * tB[k];
                            }
                        }
                        double pmR = pSR / n, pmG = pSG / n, pmB = pSB / n;
                        double pVar = std::max(1.0, pSq - n * (pmR * pmR + pmG * pmG + pmB * pmB));
                        return float(dot / (std::sqrt(pVar) * tDenom));
                    };

                    int bestDx = 0, bestDy = 0;
                    float tplBest = -2.0f;
                    for (int dy = -4; dy <= 4; dy += 2) {
                        for (int dx = -4; dx <= 4; dx += 2) {
                            float sc = evalShift(dx, dy);
                            if (sc > tplBest) { tplBest = sc; bestDx = dx; bestDy = dy; }
                        }
                    }
                    for (int dy = bestDy - 1; dy <= bestDy + 1; dy++) {
                        for (int dx = bestDx - 1; dx <= bestDx + 1; dx++) {
                            float sc = evalShift(dx, dy);
                            if (sc > tplBest) tplBest = sc;
                        }
                    }
                    if (tplBest > outScore) {
                        outScore = tplBest;
                        outSym = t.symbol;
                    }
                }
            };

            char bestSym = '.';
            float bestScore = -2.0f;
            if (isRoChessTheme && !sq.isHighlighted) {
                matchUnmasked(bestSym, bestScore);
                if (bestScore < 0.72f) {
                    char mSym = '.';
                    float mScore = -2.0f;
                    matchCompositedBank(banks_[0], sq.bgR, sq.bgG, sq.bgB, mSym, mScore);
                    if (mScore > bestScore) {
                        bestSym = mSym;
                        bestScore = mScore;
                    }
                }
            } else {
                matchCompositedBank(banks_[selectedBank], sq.bgR, sq.bgG, sq.bgB, bestSym, bestScore);
            }

            sq.rawBest = bestSym;
            sq.confidence = std::max(0.0f, bestScore);
            bool isRedCheck = (sq.bgR - sq.bgG > 55.0f && sq.bgR - sq.bgB > 55.0f);
            if (bestScore >= kConfidenceThreshold && bestSym != '.') {
                sq.piece = bestSym;
                confSum += bestScore;
                pieceTotal++;
                bool isWhite = (bestSym >= 'A' && bestSym <= 'Z');
                if (isWhite) {
                    res.whiteCount++;
                    whiteRowSum += r;
                    if (bestSym == 'K') wkRow = r;
                    if (r >= 4) botWhite++; else topWhite++;
                    if (isRedCheck && bestSym == 'K') checkWhite = true;
                    else if (sq.isHighlighted && !isRedCheck) hlWhite = true;
                } else {
                    res.blackCount++;
                    blackRowSum += r;
                    if (bestSym == 'k') bkRow = r;
                    if (r >= 4) botBlack++; else topBlack++;
                    if (isRedCheck && bestSym == 'k') checkBlack = true;
                    else if (sq.isHighlighted && !isRedCheck) hlBlack = true;
                }
            } else if (sq.isHighlighted && bestSym != '.') {
                if (isRedCheck && bestSym == 'K') checkWhite = true;
                else if (isRedCheck && bestSym == 'k') checkBlack = true;
                else if (!isRedCheck) {
                    if (bestSym >= 'A' && bestSym <= 'Z') hlWhite = true;
                    else hlBlack = true;
                }
            }
        }
    }

    // Stage 1 King recovery (matches engine_helper.py _recover_valid_board)
    auto recoverMissingKing = [&](char kingSym) {
        int count = 0;
        for (int r = 0; r < 8; r++)
            for (int c = 0; c < 8; c++)
                if (grid[r][c].piece == kingSym) count++;
        if (count > 0) return;

        int bestR = -1, bestC = -1;
        float bestConf = 0.45f;
        for (int r = 0; r < 8; r++) {
            for (int c = 0; c < 8; c++) {
                const auto& sq = grid[r][c];
                if (sq.piece == '.' && !sq.isEmpty && sq.rawBest == kingSym && sq.confidence >= bestConf) {
                    bestConf = sq.confidence;
                    bestR = r;
                    bestC = c;
                }
            }
        }
        if (bestR >= 0) {
            grid[bestR][bestC].piece = kingSym;
            confSum += bestConf;
            pieceTotal++;
            if (kingSym == 'K') {
                res.whiteCount++;
                whiteRowSum += bestR;
                wkRow = bestR;
                if (bestR >= 4) botWhite++; else topWhite++;
            } else {
                res.blackCount++;
                blackRowSum += bestR;
                bkRow = bestR;
                if (bestR >= 4) botBlack++; else topBlack++;
            }
        }
    };
    recoverMissingKing('K');
    recoverMissingKing('k');

    if (orientationOverride == 0) {
        res.whiteOnBottom = true;
    } else if (orientationOverride == 1) {
        res.whiteOnBottom = false;
    } else {
        // Robust orientation: prefer King home-half positions (almost never swap halves mid-game),
        // then average piece row (meanWhiteRow > meanBlackRow => White is on bottom).
        if (wkRow >= 5 && bkRow >= 0 && bkRow <= 2) {
            res.whiteOnBottom = true;
        } else if (bkRow >= 5 && wkRow >= 0 && wkRow <= 2) {
            res.whiteOnBottom = false;
        } else if (res.whiteCount > 0 && res.blackCount > 0) {
            float meanW = float(whiteRowSum) / float(res.whiteCount);
            float meanB = float(blackRowSum) / float(res.blackCount);
            if (std::abs(meanW - meanB) > 0.25f) {
                res.whiteOnBottom = (meanW > meanB);
            } else if (botWhite != topWhite) {
                res.whiteOnBottom = (botWhite > topWhite);
            } else {
                res.whiteOnBottom = (topBlack >= botBlack);
            }
        } else if (botWhite != topWhite) {
            res.whiteOnBottom = (botWhite > topWhite);
        } else {
            res.whiteOnBottom = (topBlack >= botBlack);
        }
    }

    char board[8][8];
    int wk = 0, bk = 0;
    for (int r = 0; r < 8; r++) {
        for (int c = 0; c < 8; c++) {
            int sr = res.whiteOnBottom ? r : (7 - r);
            int sc = res.whiteOnBottom ? c : (7 - c);
            char ch = grid[sr][sc].piece;
            board[r][c] = ch;
            if (ch == 'K') wk++;
            if (ch == 'k') bk++;
        }
    }

    std::ostringstream place;
    for (int r = 0; r < 8; r++) {
        int empty = 0;
        for (int c = 0; c < 8; c++) {
            if (board[r][c] == '.') {
                empty++;
            } else {
                if (empty) { place << empty; empty = 0; }
                place << board[r][c];
            }
        }
        if (empty) place << empty;
        if (r < 7) place << '/';
    }
    res.placement = place.str();
    res.meanConfidence = pieceTotal > 0 ? (confSum / pieceTotal) : 0.0f;

    if (res.placement == "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR") {
        res.inferredTurn = 'w';
        res.turnCertain = true;
    } else if (checkWhite && !checkBlack) {
        res.inferredTurn = 'w';
        res.turnCertain = true;
    } else if (checkBlack && !checkWhite) {
        res.inferredTurn = 'b';
        res.turnCertain = true;
    } else if (hlBlack && !hlWhite) {
        res.inferredTurn = 'w';
        res.turnCertain = true;
    } else if (hlWhite && !hlBlack) {
        res.inferredTurn = 'b';
        res.turnCertain = true;
    }

    std::string cr;
    if (board[7][4] == 'K') {
        if (board[7][7] == 'R') cr += 'K';
        if (board[7][0] == 'R') cr += 'Q';
    }
    if (board[0][4] == 'k') {
        if (board[0][7] == 'r') cr += 'k';
        if (board[0][0] == 'r') cr += 'q';
    }
    if (cr.empty()) cr = "-";

    res.fen = res.placement + " " + std::string(1, res.inferredTurn) + " " + cr + " - 0 1";
    res.valid = (wk == 1 && bk == 1);
    return res;
}

} // namespace algochess
