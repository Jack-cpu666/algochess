#include "EmberEngine.hpp"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <mutex>
#include <sstream>

namespace algochess {
namespace {

using Clock = std::chrono::steady_clock;

const std::string kTypes = ".pnbrqk";
constexpr int kDirs[16] = {1, -1, 16, -16, 15, -15, 17, -17, 14, -14, 18, -18, 31, -31, 33, -33};
constexpr int kVal[7] = {0, 100, 320, 335, 510, 940, 20000};

inline std::string sqName(int i) {
    return std::string(1, char('a' + (i % 16))) + char('1' + (i / 16));
}

inline int sqIdx(const std::string& s) {
    return (s[0] - 'a') + 16 * (s[1] - '1');
}

struct Move {
    int a = 0, b = 0, p = 0, order = 0;
    std::string name() const {
        return sqName(a) + sqName(b) + (p ? kTypes.substr(p, 1) : "");
    }
};

struct Board {
    signed char x[128] = {};
    int s = 1, rights = 0, ep = -1, half = 0, full = 1;
    bool valid = false;

    explicit Board(const std::string& fen) {
        std::istringstream in(fen);
        std::string a, b, c, d;
        if (!(in >> a >> b >> c >> d)) return;
        if (!(in >> half)) half = 0;
        if (!(in >> full)) full = 1;
        int i = 112, ranks = 0, files = 0;
        int wk = 0, bk = 0;
        for (char t : a) {
            if (t == '/') {
                if (files != 8) return;
                i -= 24;
                files = 0;
                ranks++;
            } else if (t >= '1' && t <= '8') {
                int n = t - '0';
                i += n;
                files += n;
            } else {
                size_t pos = kTypes.find(char(std::tolower(static_cast<unsigned char>(t))));
                if (pos == std::string::npos || pos == 0 || files >= 8 || i < 0 || i >= 128) return;
                int sign = std::isupper(static_cast<unsigned char>(t)) ? 1 : -1;
                x[i++] = static_cast<signed char>(sign * int(pos));
                if (pos == 6) {
                    if (sign > 0) wk++;
                    else bk++;
                }
                files++;
            }
        }
        if (ranks != 7 || files != 8 || wk != 1 || bk != 1) return;
        if (b != "w" && b != "b") return;
        s = (b == "w") ? 1 : -1;
        for (char t : c) {
            if (t == '-') continue;
            size_t p = std::string("KQkq").find(t);
            if (p != std::string::npos) rights |= (1 << p);
        }
        if (d.size() == 2 && d[0] >= 'a' && d[0] <= 'h' && d[1] >= '1' && d[1] <= '8') {
            ep = sqIdx(d);
        }
        // Opponent king must not be in check on our turn.
        if (check(-s)) return;
        valid = true;
    }

    bool attacked(int k, int side) const {
        for (int i = 0; i < 16; i++) {
            int d = kDirs[i];
            for (int j = k + d; !(j & 136); j += d) {
                int t = -side * x[j];
                if (t) {
                    if (i >= 8) {
                        if (t == 2) return true;
                    } else if (t == 5 || t == (i < 4 ? 4 : 3) ||
                               (j == k + d && (t == 6 || (t == 1 && std::abs(d - side * 16) == 1)))) {
                        return true;
                    }
                    break;
                }
                if (i >= 8) break;
            }
        }
        return false;
    }

    bool check(int side) const {
        int k = int(std::find(x, x + 128, 6 * side) - x);
        if (k >= 128) return true;
        return attacked(k, side);
    }

    Board play(Move m) const {
        Board y = *this;
        int a = m.a, b = m.b, t = s * x[a];
        y.half = (t == 1 || x[b]) ? 0 : half + 1;
        if (s == -1) y.full = full + 1;
        y.ep = -1;
        if (t == 1) {
            if (b == ep) y.x[b - s * 16] = 0;
            if (std::abs(a - b) == 32) y.ep = (a + b) / 2;
        }
        if (t == 6) {
            y.rights &= (s == 1 ? 12 : 3);
            if (std::abs(a - b) == 2) {
                y.x[b > a ? a + 3 : a - 4] = 0;
                y.x[(a + b) / 2] = static_cast<signed char>(4 * s);
            }
        }
        constexpr int corners[4] = {7, 0, 119, 112};
        for (int i = 0; i < 4; i++) {
            if (a == corners[i] || b == corners[i]) y.rights &= ~(1 << i);
        }
        y.x[a] = 0;
        y.x[b] = m.p ? static_cast<signed char>(s * m.p) : x[a];
        y.s = -s;
        return y;
    }

    std::vector<Move> moves() const {
        std::vector<Move> v;
        v.reserve(48);
        for (int a = 0; a < 120; a++) {
            if (a & 136) continue;
            int t = x[a] * s;
            if (t <= 0) continue;
            auto add = [&](int b, int p = 0) {
                Move m{a, b, p, 16 * kVal[std::abs(x[b])] + kVal[p] - kVal[t]};
                if (!play(m).check(s)) v.push_back(m);
            };
            if (t == 1) {
                int h = a + 16 * s;
                for (int d : {0, -1, 1}) {
                    int b = h + d;
                    if (b & 136) continue;
                    if (d ? (x[b] * s < 0 || b == ep) : !x[b]) {
                        if (b < 8 || b >= 112) {
                            for (int p = 2; p <= 5; p++) add(b, p);
                        } else {
                            add(b);
                        }
                        if (!d && a / 16 == (s == 1 ? 1 : 6) && !x[b + s * 16]) {
                            add(b + s * 16);
                        }
                    }
                }
            } else {
                for (int i = (t == 2 ? 8 : t == 3 ? 4 : 0); i < (t == 2 ? 16 : t == 4 ? 4 : 8); i++) {
                    int d = kDirs[i];
                    for (int b = a + d; !(b & 136) && s * x[b] <= 0; b += d) {
                        add(b);
                        if (x[b] || t == 2 || t == 6) break;
                    }
                }
                if (t == 6 && rights && !check(s)) {
                    int r = rights >> (s == 1 ? 0 : 2);
                    if ((r & 1) && !x[a + 1] && !x[a + 2] && !attacked(a + 1, s)) add(a + 2);
                    if ((r & 2) && !x[a - 1] && !x[a - 2] && !x[a - 3] && !attacked(a - 1, s)) add(a - 2);
                }
            }
        }
        return v;
    }

    std::string toFen() const {
        std::ostringstream out;
        for (int r = 7; r >= 0; r--) {
            int empty = 0;
            for (int f = 0; f < 8; f++) {
                int p = x[r * 16 + f];
                if (!p) {
                    empty++;
                } else {
                    if (empty) { out << empty; empty = 0; }
                    char ch = kTypes[std::abs(p)];
                    out << (p > 0 ? char(std::toupper(static_cast<unsigned char>(ch))) : ch);
                }
            }
            if (empty) out << empty;
            if (r > 0) out << '/';
        }
        out << ' ' << (s == 1 ? 'w' : 'b') << ' ';
        std::string cr;
        if (rights & 1) cr += 'K';
        if (rights & 2) cr += 'Q';
        if (rights & 4) cr += 'k';
        if (rights & 8) cr += 'q';
        out << (cr.empty() ? "-" : cr) << ' ';
        out << (ep >= 0 ? sqName(ep) : "-") << ' ' << half << ' ' << full;
        return out.str();
    }

    std::string key() const {
        std::string k(reinterpret_cast<const char*>(x), 120);
        k += char(s);
        k += char(rights);
        if (ep >= 0) {
            for (auto m : moves()) {
                if (m.b == ep && std::abs(x[m.a]) == 1) {
                    k += char(ep);
                    break;
                }
            }
        }
        return k;
    }

    bool dead() const {
        int n = 0, colors = 0, knights = 0;
        for (int i = 0; i < 120; i++) {
            if (i & 136) continue;
            if (x[i] && std::abs(x[i]) != 6) {
                int t = std::abs(x[i]);
                if (t != 2 && t != 3) return false;
                n++;
                knights += (t == 2);
                colors |= 1 << ((i + i / 16) & 1);
            }
        }
        return n <= 1 || (!knights && colors != 3);
    }

    int eval() const {
        int score = 0, phase = 0, kings = 0, bish[2] = {}, pawns[2][10] = {};
        for (int a = 0; a < 120; a++) {
            if (!(a & 136) && x[a] && std::abs(x[a]) != 6) phase += kVal[std::abs(x[a])];
        }
        int middle = std::min(256, phase * 256 / 7800);
        for (int i = 0; i < 120; i++) {
            if ((i & 136) || !x[i]) continue;
            int w = x[i] > 0, c = w ? 1 : -1, t = std::abs(x[i]), f = i % 16, r = w ? i / 16 : 7 - i / 16;
            int center = 14 - std::abs(2 * f - 7) - std::abs(2 * r - 7), bonus = 0;
            if (t == 1) {
                bonus = (f >= 2 && f <= 5 ? center * 2 : 0) + r * 3;
                bool passed = true;
                for (int j = i + 16 * c; !(j & 136); j += 16 * c) {
                    for (int d = -1; d <= 1; d++) {
                        if (!((j + d) & 136) && x[j + d] == -c) passed = false;
                    }
                }
                if (passed) bonus += r * r * (512 - middle) / 128;
                if (f <= 1 || f >= 6) bonus -= r * r * middle / 128;
                pawns[w][f + 1]++;
            }
            if (t == 2) bonus = 5 * center;
            if (t == 5 && r > 1) bonus -= 15;
            if (t == 3) { bonus = 3 * center; bish[w]++; }
            if (t == 4) {
                bonus = (r == 6 ? 24 : 0);
                bool own = false, enemy = false;
                for (int j = f; j < 120; j += 16) {
                    own |= (x[j] == c);
                    enemy |= (x[j] == -c);
                }
                if (!own) bonus += enemy ? 12 : 24;
            }
            if (t == 2 || t == 3 || t == 4 || t == 5) {
                int mobility = 0;
                for (int d = (t == 2 ? 8 : t == 3 ? 4 : 0); d < (t == 2 ? 16 : t == 4 ? 4 : 8); d++) {
                    for (int j = i + kDirs[d]; !(j & 136) && x[j] * c <= 0; j += kDirs[d]) {
                        bool unsafe = false;
                        for (int offset : {15, 17}) {
                            int a = j + offset * c;
                            if (!(a & 136) && x[a] == -c) unsafe = true;
                        }
                        if (!unsafe) mobility++;
                        if (x[j] || t == 2) break;
                    }
                }
                bonus += mobility * (t == 5 ? 1 : 3);
            }
            if (t == 6) {
                kings += c * center;
                bonus = (r == 0 && (f == 6 || f == 2)) ? 35 : 0;
            }
            if ((t == 2 || t == 3) && r == 0) bonus -= 22;
            score += c * (kVal[t] + bonus);
        }
        for (int w : {0, 1}) {
            int c = w ? 1 : -1;
            if (bish[w] >= 2) score += c * 32;
            for (int f = 1; f <= 8; f++) {
                if (pawns[w][f]) {
                    if (pawns[w][f] > 1) score -= c * 16;
                    if (!pawns[w][f - 1] && !pawns[w][f + 1]) score -= c * 12;
                }
            }
        }
        for (int c : {1, -1}) {
            int a = int(std::find(x, x + 128, 6 * c) - x);
            int danger = 0;
            for (int j = 0; j < 8; j++) {
                int b = a + kDirs[j];
                if (!(b & 136) && attacked(b, c)) danger++;
            }
            for (int d = -1; d <= 1; d++) {
                int b = a + 16 * c + d;
                if (!(b & 136) && x[b] == c) score += 14 * c * middle / 256;
            }
            score -= c * (danger * danger * 7 + ((a % 16 >= 3 && a % 16 <= 5) ? 35 : 0)) * middle / 256;
        }
        return s * (score + kings * (1536 - 10 * middle) / 256);
    }

    std::string toSan(Move m, const std::vector<Move>& allMoves) const {
        int t = std::abs(x[m.a]);
        if (t == 6 && std::abs(m.b - m.a) == 2) {
            std::string sstr = (m.b > m.a) ? "O-O" : "O-O-O";
            Board nxt = play(m);
            if (nxt.check(nxt.s)) sstr += nxt.moves().empty() ? "#" : "+";
            return sstr;
        }
        std::string out;
        bool capture = (x[m.b] != 0) || (t == 1 && m.b == ep);
        if (t == 1) {
            if (capture) out += char('a' + (m.a % 16));
        } else {
            out += char(std::toupper(static_cast<unsigned char>(kTypes[t])));
            bool sameFile = false, sameRank = false, ambig = false;
            for (auto o : allMoves) {
                if (o.a != m.a && o.b == m.b && std::abs(x[o.a]) == t) {
                    ambig = true;
                    if ((o.a % 16) == (m.a % 16)) sameFile = true;
                    if ((o.a / 16) == (m.a / 16)) sameRank = true;
                }
            }
            if (ambig) {
                if (!sameFile) out += char('a' + (m.a % 16));
                else if (!sameRank) out += char('1' + (m.a / 16));
                else out += sqName(m.a);
            }
        }
        if (capture) out += 'x';
        out += sqName(m.b);
        if (m.p) {
            out += '=';
            out += char(std::toupper(static_cast<unsigned char>(kTypes[m.p])));
        }
        Board nxt = play(m);
        if (nxt.check(nxt.s)) out += nxt.moves().empty() ? "#" : "+";
        return out;
    }
};

struct Entry {
    size_t key = 0;
    Move m;
    int depth = 0, score = 0, bound = 0;
};

struct SearchContext {
    Clock::time_point endTime;
    std::vector<std::string> historyKeys;
    int nodes = 0;
    Move best;
    std::unordered_map<std::string, int> rootPreference;
    int historyScore[2][128][128] = {};
    std::vector<Entry> table;
    Move killers[65];

    SearchContext() : table(1 << 18) {}

    int search(const Board& b, int d, int lo, int hi, int ply) {
        if ((++nodes & 255) == 0 && Clock::now() >= endTime) throw 1;
        auto v = b.moves();
        bool inCheck = b.check(b.s);
        if (v.empty()) return inCheck ? ply - 30000 : 0;
        std::string k = b.key();
        if (ply && (b.half >= 100 || b.dead() ||
                    std::count(historyKeys.begin(), historyKeys.end(), k) >= 2)) {
            return 0;
        }
        if (ply >= 64) return b.eval();
        if (d <= 0 && !inCheck) {
            lo = std::max(lo, b.eval());
            if (lo >= hi) return lo;
        }
        size_t h = std::hash<std::string>{}(k) ^ size_t(b.half);
        Entry& e = table[h % table.size()];
        bool hit = (e.key == h && e.depth > 0);
        if (ply && hit && e.depth >= d && d > 0 && std::abs(e.score) < 29000 &&
            (!e.bound || (e.bound == 1 ? e.score >= hi : e.score <= lo))) {
            return e.score;
        }
        Move hint = !ply ? best : (hit ? e.m : Move{});
        for (auto& m : v) {
            if (m.a == hint.a && m.b == hint.b && m.p == hint.p) {
                m.order += 100000;
            } else if (!b.x[m.b] && !m.p) {
                m.order += historyScore[b.s == 1][m.a][m.b];
                if (m.a == killers[ply].a && m.b == killers[ply].b) m.order += 1200;
            }
        }
        int initial = lo;
        Move chosen{};
        std::sort(v.begin(), v.end(), [](const Move& a, const Move& b) { return a.order > b.order; });
        historyKeys.push_back(k);
        int i = 0;
        for (auto m : v) {
            bool quiet = !b.x[m.b] && !m.p && m.b != b.ep;
            if (d <= 0 && !inCheck && quiet) continue;
            Board y = b.play(m);
            int reduce = (i >= 5 && d >= 3 && quiet && !inCheck && !y.check(y.s)) ? 1 : 0;
            int bonus = 0;
            if (!ply && !rootPreference.empty()) {
                auto it = rootPreference.find(m.name());
                if (it != rootPreference.end()) bonus = it->second;
            }
            int z = i++ ? -search(y, d - 1 - reduce, bonus - lo - 1, bonus - lo, ply + 1) + bonus
                        : -search(y, d - 1, bonus - hi, bonus - lo, ply + 1) + bonus;
            if (i > 1 && z > lo && (reduce || z < hi)) {
                z = -search(y, d - 1, bonus - hi, bonus - lo, ply + 1) + bonus;
            }
            if (z > lo) {
                lo = z;
                chosen = m;
                if (!ply) best = m;
                if (lo >= hi) {
                    if (quiet && d > 0) {
                        killers[ply] = m;
                        int& hs = historyScore[b.s == 1][m.a][m.b];
                        hs += d * d;
                        if (hs > 800) hs /= 2;
                    }
                    break;
                }
            }
        }
        if (d > 0) e = {h, chosen, d, lo, lo >= hi ? 1 : (lo <= initial ? -1 : 0)};
        historyKeys.pop_back();
        return lo;
    }
};

// Encode board into [64, 20] float32 matching ZeroChess-Upload.ipynb encode().
void encodeBoard(const Board& b, float out[64 * 20]) {
    std::memset(out, 0, sizeof(float) * 64 * 20);
    int flip = (b.s == 1) ? 0 : 56;
    for (int r = 0; r < 8; r++) {
        for (int f = 0; f < 8; f++) {
            int p = b.x[r * 16 + f];
            if (!p) continue;
            int sq = r * 8 + f; // python-chess square index (a1=0 .. h8=63)
            int pieceType = std::abs(p); // 1..6
            bool sameColor = (p > 0) == (b.s == 1);
            int plane = (pieceType - 1) + (sameColor ? 0 : 6);
            out[(sq ^ flip) * 20 + plane] = 1.0f;
        }
    }
    bool myK = (b.s == 1) ? (b.rights & 1) : (b.rights & 4);
    bool myQ = (b.s == 1) ? (b.rights & 2) : (b.rights & 8);
    bool opK = (b.s == 1) ? (b.rights & 4) : (b.rights & 1);
    bool opQ = (b.s == 1) ? (b.rights & 8) : (b.rights & 2);
    float clk = float(std::min(150, b.half)) / 150.0f;
    for (int sq = 0; sq < 64; sq++) {
        float* row = out + sq * 20;
        row[12] = myK ? 1.0f : 0.0f;
        row[13] = myQ ? 1.0f : 0.0f;
        row[14] = opK ? 1.0f : 0.0f;
        row[15] = opQ ? 1.0f : 0.0f;
        row[17] = clk;
    }
    if (b.ep >= 0) {
        int epSq = (b.ep / 16) * 8 + (b.ep % 16);
        out[(epSq ^ flip) * 20 + 16] = 1.0f;
    }
}

int actionIndex(const Move& m, int turn) {
    int flip = (turn == 1) ? 0 : 56;
    int fromSq = (m.a / 16) * 8 + (m.a % 16);
    int toSq = (m.b / 16) * 8 + (m.b % 16);
    int dst = toSq ^ flip;
    if (m.p && m.p != 5) { // underpromotion: 2=N, 3=B, 4=R
        dst = 64 + (m.p - 2) * 8 + (dst % 8);
    }
    return (fromSq ^ flip) * 89 + dst;
}

std::mutex gSearchMutex;

} // namespace

EmberEngine::EmberEngine() = default;
EmberEngine::~EmberEngine() = default;

bool EmberEngine::loadRound119Weights(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return false;
    char magic[4] = {};
    in.read(magic, 4);
    if (std::memcmp(magic, "R119", 4) != 0) return false;
    uint32_t hdr[4] = {};
    in.read(reinterpret_cast<char*>(hdr), sizeof(hdr));
    if (!in) return false;
    width_ = int(hdr[0]);
    depth_ = int(hdr[1]);
    planes_ = int(hdr[2]);
    actions_ = int(hdr[3]);
    if (width_ != 64 || depth_ != 4 || planes_ != 20 || actions_ != 89) return false;

    auto readVec = [&](std::vector<float>& dst, size_t n) -> bool {
        dst.resize(n);
        in.read(reinterpret_cast<char*>(dst.data()), static_cast<std::streamsize>(n * sizeof(float)));
        return bool(in);
    };

    if (!readVec(w_in_, 20 * 64)) return false;
    if (!readVec(w_pos_, 64 * 64)) return false;
    w_s_.resize(depth_);
    w_a_.resize(depth_);
    w_b_.resize(depth_);
    for (int i = 0; i < depth_; i++) {
        if (!readVec(w_s_[i], 64 * 64)) return false;
        if (!readVec(w_a_[i], 64 * 64)) return false;
        if (!readVec(w_b_[i], 64 * 64)) return false;
    }
    if (!readVec(w_p_, 64 * 89)) return false;
    if (!readVec(w_v_, 64 * 4)) return false;
    if (!readVec(w_out_, 256)) return false;
    modelLoaded_ = true;
    return true;
}

int EmberEngine::marginCpForFreedom(int modelFreedom) {
    int f = std::max(0, std::min(100, modelFreedom));
    if (f == 0) return 0;
    if (f >= 100) return 100000;
    return int(std::lround(0.115 * double(f) * double(f) + 0.5 * double(f)));
}

void EmberEngine::predictPolicyAndValue(
    const float* planes64x20,
    std::vector<float>* outLogits,
    float* outValue
) const {
    // z[64][64] = planes64x20[64][20] @ w_in[20][64] + w_pos[64][64]
    float z[64][64];
    for (int s = 0; s < 64; s++) {
        const float* xrow = planes64x20 + s * 20;
        const float* prow = w_pos_.data() + s * 64;
        for (int c = 0; c < 64; c++) {
            float acc = prow[c];
            for (int k = 0; k < 20; k++) acc += xrow[k] * w_in_[k * 64 + c];
            z[s][c] = acc;
        }
    }

    float mix[64][64];
    float nextZ[64][64];
    for (int layer = 0; layer < depth_; layer++) {
        const float* ws = w_s_[layer].data();
        const float* wa = w_a_[layer].data();
        const float* wb = w_b_[layer].data();

        // mix = (z^T @ ws)^T => mix[s][c] = sum_k z[k][c] * ws[k][s]
        for (int s = 0; s < 64; s++) {
            for (int c = 0; c < 64; c++) {
                float acc = 0.0f;
                for (int k = 0; k < 64; k++) acc += z[k][c] * ws[k * 64 + s];
                mix[s][c] = acc;
            }
        }

        // h = z @ wa + mix @ wb; res = z + max(h, 0); y = res / sqrt(mean(res^2) + 1e-5)
        for (int s = 0; s < 64; s++) {
            float sqSum = 0.0f;
            float res[64];
            for (int c = 0; c < 64; c++) {
                float h = 0.0f;
                for (int k = 0; k < 64; k++) {
                    h += z[s][k] * wa[k * 64 + c] + mix[s][k] * wb[k * 64 + c];
                }
                float r = z[s][c] + (h > 0.0f ? h : 0.0f);
                res[c] = r;
                sqSum += r * r;
            }
            float inv = 1.0f / std::sqrt(sqSum / 64.0f + 1e-5f);
            for (int c = 0; c < 64; c++) nextZ[s][c] = res[c] * inv;
        }
        std::memcpy(z, nextZ, sizeof(z));
    }

    if (outLogits) {
        outLogits->assign(64 * 89, 0.0f);
        for (int s = 0; s < 64; s++) {
            float* out = outLogits->data() + s * 89;
            for (int a = 0; a < 89; a++) {
                float acc = 0.0f;
                for (int k = 0; k < 64; k++) acc += z[s][k] * w_p_[k * 89 + a];
                out[a] = acc;
            }
        }
    }

    if (outValue) {
        // v[64][4] = tanh(z[64][64] @ w_v[64][4]); value = tanh(flatten(v) @ w_out)
        float vdot = 0.0f;
        for (int s = 0; s < 64; s++) {
            for (int j = 0; j < 4; j++) {
                float acc = 0.0f;
                for (int k = 0; k < 64; k++) acc += z[s][k] * w_v_[k * 4 + j];
                vdot += std::tanh(acc) * w_out_[s * 4 + j];
            }
        }
        *outValue = std::tanh(vdot);
    }
}

AnalysisResult EmberEngine::analyze(const std::string& fen, int movetimeMs, int modelFreedom) {
    std::lock_guard<std::mutex> guard(gSearchMutex);
    int freedom = std::max(0, std::min(100, modelFreedom));
    int marginCp = marginCpForFreedom(freedom);

    AnalysisResult res;
    if (!modelLoaded_ || freedom == 0) {
        res.mode = "Ember V5 (0 · Smart)";
    } else if (freedom >= 100) {
        res.mode = "Pure Round 119 (100)";
    } else {
        res.mode = "R119 " + std::to_string(freedom) + " (±" + std::to_string(marginCp) + "cp)";
    }

    Board b(fen);
    if (!b.valid) {
        res.error = "Invalid position. Check kings, castling and side to move.";
        return res;
    }
    res.fen = b.toFen();

    auto legal = b.moves();
    for (const auto& m : legal) {
        res.moves[m.name()] = b.play(m).toFen();
    }

    if (legal.empty()) {
        res.end = b.check(b.s) ? "Checkmate" : "Stalemate";
        return res;
    }
    if (b.half >= 100) {
        res.end = "Fifty Moves";
        return res;
    }
    if (b.dead()) {
        res.end = "Insufficient Material";
        return res;
    }

    // 1. Rank all legal moves using Round 119's real neural network (policy head + child value head,
    //    matching ZeroChess-Upload.ipynb's exact 0.018*prob - 0.012*child_value ratio!).
    struct RankedMove {
        Move move;
        float score;
    };
    std::vector<RankedMove> modelRanked;
    if (modelLoaded_ && freedom > 0) {
        float planes[64 * 20];
        encodeBoard(b, planes);
        std::vector<float> logits;
        predictPolicyAndValue(planes, &logits, nullptr);

        // Softmax policy probabilities over legal moves
        float maxLogit = -1e30f;
        std::vector<float> rawLogits(legal.size(), 0.0f);
        for (size_t i = 0; i < legal.size(); i++) {
            float lg = logits[actionIndex(legal[i], b.s)];
            rawLogits[i] = lg;
            if (lg > maxLogit) maxLogit = lg;
        }
        double sumExp = 0.0;
        std::vector<float> probs(legal.size(), 0.0f);
        for (size_t i = 0; i < legal.size(); i++) {
            double e = std::exp(double(rawLogits[i] - maxLogit));
            probs[i] = float(e);
            sumExp += e;
        }
        if (sumExp > 0.0) {
            for (float& p : probs) p = float(p / sumExp);
        }

        modelRanked.reserve(legal.size());
        for (size_t i = 0; i < legal.size(); i++) {
            Board child = b.play(legal[i]);
            float childVal = 0.0f;
            if (child.check(child.s) && child.moves().empty()) {
                // Immediate checkmate in 1 (always recognized by ZeroChess!)
                modelRanked.push_back({legal[i], 1000.0f + probs[i]});
                continue;
            }
            encodeBoard(child, planes);
            predictPolicyAndValue(planes, nullptr, &childVal);
            // ZeroChess-Upload.ipynb line 143: 0.018 * prob - 0.012 * childVal (3:2 policy-to-value blend)
            float neuralScore = 0.018f * probs[i] - 0.012f * childVal;
            modelRanked.push_back({legal[i], neuralScore});
        }
        std::sort(modelRanked.begin(), modelRanked.end(),
                  [](const RankedMove& a, const RankedMove& b) { return a.score > b.score; });

        // Freedom == 100: Pure Round 119! Zero Ember search or veto — plays Round 119's raw choice directly.
        if (freedom >= 100 && !modelRanked.empty()) {
            Move chosen = modelRanked[0].move;
            res.best = chosen.name();
            res.san = b.toSan(chosen, legal);
            return res;
        }
    }

    // 2. Run pure Ember V5 iterative deepening to get Ember's honest best move & score.
    SearchContext ctx;
    ctx.best = legal.front();
    Move emberBest = ctx.best;
    int emberBestScore = 0;
    int completedDepth = 1;
    int totalMs = std::max(50, movetimeMs);
    int searchMs = (modelLoaded_ && freedom > 0) ? std::max(40, (totalMs * 7) / 10) : totalMs;
    ctx.endTime = Clock::now() + std::chrono::milliseconds(searchMs);
    try {
        for (int d = 1; d <= 50; d++) {
            int z = ctx.search(b, d, -32000, 32000, 0);
            emberBest = ctx.best;
            emberBestScore = z;
            completedDepth = d;
            if (z > 29000) break;
        }
    } catch (int) {
        // Time limit reached; keep last completed depth.
    }

    Move chosen = emberBest;

    // 3. Freedom 1..99: Walk down Round 119's ranked moves (#1, #2, #3...) and pick the FIRST
    //    model-preferred move that Ember rates within marginCp of emberBestScore!
    if (modelLoaded_ && freedom > 0 && !modelRanked.empty()) {
        int threshold = emberBestScore - marginCp;
        // Never allow walking into forced checkmate if Ember has a non-mate move (unless at 100 pure model).
        if (emberBestScore > -25000) {
            threshold = std::max(threshold, -25000);
        }
        // If Ember already sees a forced checkmate for us, only override if freedom >= 75 allows missing mate.
        if (emberBestScore > 25000 && freedom < 75) {
            threshold = 25000;
        }

        int verifyDepth = std::max(1, completedDepth - 1);
        int verifyBudgetMs = std::max(35, totalMs - searchMs);
        ctx.historyKeys.clear();
        ctx.historyKeys.push_back(b.key());
        ctx.endTime = Clock::now() + std::chrono::milliseconds(verifyBudgetMs);

        for (const auto& cand : modelRanked) {
            if (cand.move.a == emberBest.a && cand.move.b == emberBest.b && cand.move.p == emberBest.p) {
                chosen = emberBest;
                break;
            }
            try {
                Board child = b.play(cand.move);
                // Fail-hard null-window check for "is our score >= threshold?"
                // (equivalently "is opponent score <= -threshold?"):
                //   passes iff raw <= -threshold  <=>  -raw >= threshold!
                int candScore = -ctx.search(child, verifyDepth, -threshold, -threshold + 1, 1);
                if (candScore >= threshold) {
                    chosen = cand.move;
                    break;
                }
            } catch (int) {
                // Out of verification time; fall back cleanly to Ember's best move.
                ctx.historyKeys.clear();
                break;
            }
        }
    }

    res.best = chosen.name();
    res.san = b.toSan(chosen, legal);
    return res;
}

} // namespace algochess
