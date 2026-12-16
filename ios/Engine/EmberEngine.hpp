#pragma once
#include <string>
#include <unordered_map>
#include <vector>

namespace algochess {

struct AnalysisResult {
    std::string fen;
    std::string best;
    std::string san;
    std::string end;
    std::string mode;
    std::string error;
    std::unordered_map<std::string, std::string> moves;
};

class EmberEngine {
public:
    EmberEngine();
    ~EmberEngine();

    bool loadRound119Weights(const std::string& path);
    bool hasRound119() const { return modelLoaded_; }

    AnalysisResult analyze(const std::string& fen, int movetimeMs = 450);

private:
    bool modelLoaded_ = false;
    int width_ = 64;
    int depth_ = 4;
    int planes_ = 20;
    int actions_ = 89;

    std::vector<float> w_in_;
    std::vector<float> w_pos_;
    std::vector<std::vector<float>> w_s_;
    std::vector<std::vector<float>> w_a_;
    std::vector<std::vector<float>> w_b_;
    std::vector<float> w_p_;
    std::vector<float> w_v_;
    std::vector<float> w_out_;

    std::vector<float> predictPolicyLogits(const float* planes64x20) const;
};

} // namespace algochess
