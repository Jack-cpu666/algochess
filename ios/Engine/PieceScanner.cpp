#include "PieceScanner.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fstream>
#include <sstream>
#include <vector>

namespace algochess {
namespace {

constexpr int kCell = 32;
constexpr int kBoard = kCell * 8; // 256
constexpr int kPad = 3;
constexpr int kPatch = kCell + 2 * kPad; // 38

// Matching window inside each 32x32 cell: avoids outermost border seams while capturing full piece silhouette.
constexpr int kWinX0 = 2;
constexpr int kWinY0 = 1;
constexpr int kWinW = 28;
constexpr int kWinH = 30;
constexpr int kWinN = kWinW * kWinH;

float medianOf(std::vector<float>& v) {
    if (v.empty()) return 0.0f;
    size_t mid = v.size() / 2;
    std::nth_element(v.begin(), v.begin() + mid, v.end());
    return v[mid];
}

struct SquareMeta {
    float bgR = 0, bgG = 0, bgB = 0;
    bool isEmpty = true;
    bool isHighlighted = false;
    char piece = '.';
    float confidence = 0.0f;
};

} // namespace

PieceScanner::PieceScanner() = default;
PieceScanner::~PieceScanner() = default;

bool PieceScanner::loadTemplates(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return false;
    char magic[4] = {};
    in.read(magic, 4);
    if (std::memcmp(magic, "PC32", 4) != 0) return false;
    uint32_t hdr[2] = {};
    in.read(reinterpret_cast<char*>(hdr), sizeof(hdr));
    if (!in || hdr[0] != 12 || hdr[1] != kCell) return false;

    templates_.clear();
    templates_.reserve(12);

    std::vector<uint8_t> rgba(size_t(kCell) * size_t(kCell) * 4);
    for (uint32_t i = 0; i < hdr[0]; i++) {
        char sym = '.';
        uint8_t pad[3] = {};
        in.read(&sym, 1);
        in.read(reinterpret_cast<char*>(pad), 3);
        in.read(reinterpret_cast<char*>(rgba.data()), static_cast<std::streamsize>(rgba.size()));
        if (!in) return false;

        Template t;
        t.symbol = sym;
        t.r.resize(kWinN);
        t.g.resize(kWinN);
        t.b.resize(kWinN);
        t.a.resize(kWinN);

        int outIdx = 0;
        for (int y = kWinY0; y < kWinY0 + kWinH; y++) {
            for (int x = kWinX0; x < kWinX0 + kWinW; x++) {
                int pi = (y * kCell + x) * 4;
                t.r[outIdx] = float(rgba[pi]);
                t.g[outIdx] = float(rgba[pi + 1]);
                t.b[outIdx] = float(rgba[pi + 2]);
                t.a[outIdx] = float(rgba[pi + 3]) / 255.0f;
                outIdx++;
            }
        }
        templates_.push_back(std::move(t));
    }

    loaded_ = true;
    return true;
}

ScanResult PieceScanner::scanBoard256RGBA(
    const uint8_t* rgba256,
    int orientationOverride,
    char fallbackTurn
) const {
    ScanResult res;
    res.inferredTurn = (fallbackTurn == 'b') ? 'b' : 'w';
    if (!loaded_ || !rgba256) return res;

    SquareMeta grid[8][8];

    // Pass 1: estimate each square's edge background RGB and empty status.
    std::vector<float> p0R, p0G, p0B, p1R, p1G, p1B;
    p0R.reserve(32); p0G.reserve(32); p0B.reserve(32);
    p1R.reserve(32); p1G.reserve(32); p1B.reserve(32);

    for (int r = 0; r < 8; r++) {
        for (int c = 0; c < 8; c++) {
            std::vector<float> er, eg, eb;
            er.reserve(40); eg.reserve(40); eb.reserve(40);
            int y0 = r * kCell, x0 = c * kCell;
            for (int x = 8; x <= 26; x += 2) {
                for (int y : {2, 4}) {
                    const uint8_t* p = rgba256 + ((y0 + y) * kBoard + (x0 + x)) * 4;
                    er.push_back(p[0]); eg.push_back(p[1]); eb.push_back(p[2]);
                }
            }
            for (int y = 8; y <= 24; y += 2) {
                for (int x : {2, 29}) {
                    const uint8_t* p = rgba256 + ((y0 + y) * kBoard + (x0 + x)) * 4;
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

            // Interior standard deviation check (empty squares have low spatial variance).
            double sR = 0, sG = 0, sB = 0, qR = 0, qG = 0, qB = 0;
            int n = 0;
            for (int y = 5; y < 27; y++) {
                for (int x = 6; x < 26; x++) {
                    const uint8_t* p = rgba256 + ((y0 + y) * kBoard + (x0 + x)) * 4;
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
        }
    }

    float l0R = medianOf(p0R), l0G = medianOf(p0G), l0B = medianOf(p0B);
    float l1R = medianOf(p1R), l1G = medianOf(p1G), l1B = medianOf(p1B);

    // Pass 2: composite each transparent template onto each square's live background RGB
    // and evaluate full-silhouette Normalized Cross-Correlation (exact match on both piece & background!).
    float patchR[kPatch * kPatch];
    float patchG[kPatch * kPatch];
    float patchB[kPatch * kPatch];
    float compR[kWinN], compG[kWinN], compB[kWinN];

    int topWhite = 0, botWhite = 0, topBlack = 0, botBlack = 0;
    bool hlWhite = false, hlBlack = false;
    float confSum = 0.0f;
    int pieceTotal = 0;

    for (int r = 0; r < 8; r++) {
        for (int c = 0; c < 8; c++) {
            SquareMeta& sq = grid[r][c];
            float refR = ((r + c) & 1) == 0 ? l0R : l1R;
            float refG = ((r + c) & 1) == 0 ? l0G : l1G;
            float refB = ((r + c) & 1) == 0 ? l0B : l1B;
            float bgDist = std::sqrt(
                (sq.bgR - refR) * (sq.bgR - refR) +
                (sq.bgG - refG) * (sq.bgG - refG) +
                (sq.bgB - refB) * (sq.bgB - refB)
            );
            sq.isHighlighted = (bgDist > 26.0f);

            if (sq.isEmpty) continue;

            for (int i = 0; i < kPatch * kPatch; i++) {
                patchR[i] = sq.bgR;
                patchG[i] = sq.bgG;
                patchB[i] = sq.bgB;
            }
            int y0 = r * kCell, x0 = c * kCell;
            for (int y = 0; y < kCell; y++) {
                for (int x = 0; x < kCell; x++) {
                    const uint8_t* p = rgba256 + ((y0 + y) * kBoard + (x0 + x)) * 4;
                    int idx = (y + kPad) * kPatch + (x + kPad);
                    patchR[idx] = p[0];
                    patchG[idx] = p[1];
                    patchB[idx] = p[2];
                }
            }

            char bestSym = '.';
            float bestScore = -2.0f;

            for (const auto& t : templates_) {
                // Composite piece template onto THIS square's live background color (handles light, dark, and highlights!).
                double tSumR = 0, tSumG = 0, tSumB = 0;
                for (int k = 0; k < kWinN; k++) {
                    float a = t.a[k];
                    float inv = 1.0f - a;
                    float cr = a * t.r[k] + inv * sq.bgR;
                    float cg = a * t.g[k] + inv * sq.bgG;
                    float cb = a * t.b[k] + inv * sq.bgB;
                    compR[k] = cr; compG[k] = cg; compB[k] = cb;
                    tSumR += cr; tSumG += cg; tSumB += cb;
                }
                float tmR = float(tSumR / kWinN), tmG = float(tSumG / kWinN), tmB = float(tSumB / kWinN);
                double tSq = 0;
                for (int k = 0; k < kWinN; k++) {
                    compR[k] -= tmR;
                    compG[k] -= tmG;
                    compB[k] -= tmB;
                    tSq += double(compR[k]) * compR[k] + double(compG[k]) * compG[k] + double(compB[k]) * compB[k];
                }
                double tDenom = std::sqrt(std::max(1.0, tSq));

                auto evalShift = [&](int dx, int dy) -> float {
                    int ox = kPad + kWinX0 + dx;
                    int oy = kPad + kWinY0 + dy;
                    double pSumR = 0, pSumG = 0, pSumB = 0, pSq = 0, dot = 0;
                    int k = 0;
                    for (int y = 0; y < kWinH; y++) {
                        int rowBase = (oy + y) * kPatch + ox;
                        for (int x = 0; x < kWinW; x++, k++) {
                            int pi = rowBase + x;
                            float R = patchR[pi], G = patchG[pi], B = patchB[pi];
                            pSumR += R; pSumG += G; pSumB += B;
                            pSq += double(R) * R + double(G) * G + double(B) * B;
                            dot += double(R) * compR[k] + double(G) * compG[k] + double(B) * compB[k];
                        }
                    }
                    double pmR = pSumR / kWinN, pmG = pSumG / kWinN, pmB = pSumB / kWinN;
                    double pVar = std::max(1.0, pSq - kWinN * (pmR * pmR + pmG * pmG + pmB * pmB));
                    return float(dot / (std::sqrt(pVar) * tDenom));
                };

                // Coarse step-2 search over [-2..+2], then refine +-1 within [-3..+3].
                int bestDx = 0, bestDy = 0;
                float tplBest = -2.0f;
                for (int dy = -2; dy <= 2; dy += 2) {
                    for (int dx = -2; dx <= 2; dx += 2) {
                        float sc = evalShift(dx, dy);
                        if (sc > tplBest) { tplBest = sc; bestDx = dx; bestDy = dy; }
                    }
                }
                for (int dy = std::max(-3, bestDy - 1); dy <= std::min(3, bestDy + 1); dy++) {
                    for (int dx = std::max(-3, bestDx - 1); dx <= std::min(3, bestDx + 1); dx++) {
                        float sc = evalShift(dx, dy);
                        if (sc > tplBest) tplBest = sc;
                    }
                }

                if (tplBest > bestScore) {
                    bestScore = tplBest;
                    bestSym = t.symbol;
                }
            }

            if (bestScore >= 0.55f && bestSym != '.') {
                sq.piece = bestSym;
                sq.confidence = bestScore;
                confSum += bestScore;
                pieceTotal++;
                bool isWhite = (bestSym >= 'A' && bestSym <= 'Z');
                if (isWhite) {
                    res.whiteCount++;
                    if (r >= 4) botWhite++; else topWhite++;
                    if (sq.isHighlighted) hlWhite = true;
                } else {
                    res.blackCount++;
                    if (r >= 4) botBlack++; else topBlack++;
                    if (sq.isHighlighted) hlBlack = true;
                }
            }
        }
    }

    if (orientationOverride == 0) {
        res.whiteOnBottom = true;
    } else if (orientationOverride == 1) {
        res.whiteOnBottom = false;
    } else {
        if (botWhite != topWhite) res.whiteOnBottom = (botWhite > topWhite);
        else res.whiteOnBottom = (topBlack >= botBlack);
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
