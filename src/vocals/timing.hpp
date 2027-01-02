// Single-line alignment adapted from WordSync by Tarun (ptaru), Apache-2.0.
// Use only the lead voice. The editor displays onsets, not inferred durations.
#include <sstream>

namespace sync4 {
struct Letter {
    int code, owner;
    bool initial;
    int first = 0, last = 0;
    float total = 0;
};
struct Word {
    int owner;
    float start, end, score;
};
struct Alignment {
    Samples marks;
    std::vector<Word> words;
};

static std::vector<std::string> fields(const std::string& text) {
    std::istringstream input(text);
    std::vector<std::string> result;
    std::string part;
    while (std::getline(input, part, '\t')) result.push_back(part);
    if (!text.empty() && text.back() == '\t') result.emplace_back();
    return result;
}

struct Frame {
    std::array<float, 29> letters;
    float start, gap, hush;
};

static std::vector<Frame> listen(const Samples& audio, int count) {
    static auto net = model(ORT_TSTR("wordsync4.onnx"));
    std::vector<Frame> frames(count);
    // 12 s windows, keeping one second of context on each interior edge.
    for (int base = 0; base < count; base += 500) {
        Samples window(600 * 320 + 160);
        std::copy_n(audio.begin()+base*320, std::min(window.size(), audio.size()-base*320), window.begin());
        auto result = run(net, "audio", window, {1, int64_t(window.size())}, {"letters", "starts"});
        auto probs = tensor(result[0], 600*29);
        auto starts = tensor(result[1], 600);
        bool last = count <= base+600;
        for (int t = base ? 50 : 0; t < (last ? count-base : 550); ++t) {
            Frame& frame = frames[base+t];
            for (int k = 0; k < 29; ++k)
                frame.letters[k] = std::max(-12.f, probs[t*29+k]);
            frame.start = starts[t]*2;
            frame.gap = std::max(*std::max_element(frame.letters.begin(), frame.letters.end()),
                                 probs[t*29+1]+1.5f);
        }
        if (last) break;
    }
    int histogram[61]{}, total = 0;
    float prev = 0;
    for (int t = 0; t < count; ++t) {
        float power = 0;
        for (int j = 0; j < 400; ++j) {
            float x = audio[t*320+j];
            power += x*x/400;
        }
        float db = 10*std::log10((power+prev)/2+1e-12f);
        prev = power;
        if (db > -60) {
            ++histogram[std::min(60, int(db+60))];
            ++total;
        }
        int loud = 60, n = histogram[60];
        while (loud && n*5 < total) n += histogram[--loud];
        frames[t].hush = db < loud-72 ? .25f : 0;
    }
    return frames;
}

// Alternate gap and letter states. Only different letters can skip a gap.
// Work backwards within a frame so the previous row can be updated in place.
static bool place(std::vector<Letter>& letters, const std::vector<Frame>& frames, float hint) {
    constexpr float never = -1e9f;
    const int states = int(letters.size())*2+1;
    Samples scores(states, never);
    scores[0] = 0;
    std::vector<unsigned char> steps(frames.size()*states);
    for (int t = 0; t < int(frames.size()); ++t) {
        const Frame& frame = frames[t];
        for (int j = states-1; j >= 0; --j) {
            int k = j/2;
            float best = scores[j];
            auto& step = steps[t*states+j];
            if (j % 2) {
                const auto& letter = letters[k];
                float bonus = letter.initial ? frames[std::max(0,t-1)].start : 0;
                if (hint >= 0 && !k) {
                    float d = t*.02f-hint;
                    if (d < -2 || d > 2.5f) { scores[j] = never; continue; }
                    bonus -= 8*std::abs(d);
                }
                if (scores[j-1]+bonus > best) { best = scores[j-1]+bonus; step = 1; }
                if (k && letter.code != letters[k-1].code && scores[j-2]+bonus > best) {
                    best = scores[j-2]+bonus;
                    step = 2;
                }
                scores[j] = best + frame.letters[letter.code] - frame.hush;
            } else {
                if (j && scores[j-1] > best) { best = scores[j-1]; step = 1; }
                float gap = frame.gap;
                if (j && j < states-1)
                    gap = letters[k].initial ? gap-.02f : frame.letters[0]-frame.hush;
                scores[j] = best + gap;
            }
        }
    }
    int state = states-1;
    if (scores[state-1] > scores[state]) --state;
    if (scores[state] < never/2) return false;
    for (int t = int(frames.size())-1; t >= 0; --t) {
        if (state%2) {
            auto& letter = letters[state/2];
            if (!letter.last) letter.last = t+1;
            letter.first = t;
            letter.total += frames[t].letters[letter.code];
        }
        state -= steps[t*states+state];
    }
    return state == 0;
}

static Alignment align(const Samples& audio, const std::vector<std::string>& parts, float hint) {
    if (audio.size() < 400) return {};
    int count = 1 + (int(audio.size())-400)/320;
    std::vector<Letter> letters;
    bool initial = true;
    for (int i = 0; i < int(parts.size()); ++i)
        for (char c : parts[i]) {
            if (c == ' ') initial = true;
            if (c >= 'A' && c <= 'Z') c += 'a'-'A';
            if (c < 'a' || c > 'z') continue;
            letters.push_back({c-'a'+3, i, initial});
            initial = false;
        }
    if (letters.empty() || int(letters.size()) > count ||
        !place(letters, listen(audio, count), hint)) return {};
    Alignment result;
    result.marks.resize(3*parts.size());
    auto time = [](int frame) { return std::max(0.f, frame*.02f+.015f-.047f); };
    for (size_t i = 0; i < letters.size();) {
        size_t end = i;
        float sum = 0;
        int n = 0;
        do {
            sum += letters[end].total;
            n += letters[end].last - letters[end].first;
            ++end;
        } while (end < letters.size() && !letters[end].initial);
        float score = sum/n;
        float stop = time(letters[end-1].last);
        result.words.push_back({letters[i].owner, time(letters[i].first), stop, score});
        for (; i < end; ++i) {
            int k = 3*letters[i].owner;
            if (!result.marks[k+1]) result.marks[k] = time(letters[i].first);
            result.marks[k+1] = i+1 < end ? time(letters[i+1].first) : stop;
            result.marks[k+2] = score;
        }
    }
    return result;
}

static Samples timing(const Samples& wave, const std::string& text) {
    auto parts = fields(text);
    if (parts.size() < 3) return {};
    float first = std::stof(parts[0]), stop = std::stof(parts[1]);
    if (!std::isfinite(first) || !(stop > 0 && stop <= 16)) return {};
    parts.erase(parts.begin(), parts.begin()+2);
    auto audio = mono(wave, 16000);
    audio.resize(std::min(audio.size(), size_t(stop*16000)));
    return align(audio, parts, first).marks;
}
} // namespace sync4
