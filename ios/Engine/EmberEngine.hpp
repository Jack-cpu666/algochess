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

    /// Analyze a FEN with configurable Round 119 freedom (0..100):
    ///   0   = Pure Ember V5 (smartest, 0 cp margin, no model override)
    ///   1..99 = Round 119 picks its highest-ranked policy+value move within Ember's centipawn margin
    ///           (smoothly scaling from ~17 cp at 10 to ~313 cp at 50 to ~977 cp at 90; still avoids forced mate)
    ///   100 = Pure Round 119 model (original neural policy+value picks directly, full mistakes & style, zero Ember override)
    AnalysisResult analyze(const std::string& fen, int movetimeMs = 450, int modelFreedom = 50);

    static int marginCpForFreedom(int modelFreedom);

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

    void predictPolicyAndValue(const float* planes64x20, std::vector<float>* outLogits, float* outValue) const;
};

} // namespace algochess
