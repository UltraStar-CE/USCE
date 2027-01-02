// The worker owns all native model state. A decoder can abandon an inference
// without interrupting the audio callback or another editor request.
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif
#ifdef __MINGW32__
#ifndef _stdcall
#define _stdcall __stdcall
#endif
#endif
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <stdexcept>
#include <string>
#include <vector>

using Samples = std::vector<float>;

static Ort::Env env(ORT_LOGGING_LEVEL_ERROR, "USCE");

static Ort::Session model(const ORTCHAR_T* name) {
    Ort::SessionOptions options;
    options.SetIntraOpNumThreads(2);
    options.AddConfigEntry("session.intra_op.allow_spinning", "0");
    return Ort::Session(env, name, options);
}

static auto run(Ort::Session& session, const char* name, Samples& samples,
                std::vector<int64_t> shape, std::vector<const char*> names) {
    const auto cpu = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    auto input = Ort::Value::CreateTensor<float>(cpu, samples.data(), samples.size(),
                                                 shape.data(), shape.size());
    return session.Run(Ort::RunOptions{}, &name, &input, 1, names.data(), names.size());
}

static const float* tensor(const Ort::Value& value, size_t count) {
    const auto info = value.GetTensorTypeAndShapeInfo();
    if (info.GetElementType() != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT ||
        info.GetElementCount() != count)
        throw std::runtime_error("Unexpected vocal model output");
    return value.GetTensorData<float>();
}

// Interleaved stereo. Keep sample zero fixed across seeks and rate changes.
static Samples convert(const Samples& in, int from, int to) {
    if (from == to) return in;
    size_t frames = in.size() / 2;
    Samples out(2 * std::llround(double(frames) * to / from));
    for (size_t i = 0; i < out.size() / 2; ++i) {
        double t = double(i) * from / to;
        size_t a = std::min(size_t(t), frames - 1), b = std::min(a + 1, frames - 1);
        for (int c : {0, 1})
            out[2*i+c] = in[2*a+c] + (t - a) * (in[2*b+c] - in[2*a+c]);
    }
    return out;
}

#include "split.hpp"
#include "pitch.hpp"
#include "timing.hpp"

// Expected times are used only after alignment. They cannot steer the model.
static float rapTiming(const Samples& wave, const std::string& text) {
    auto parts = sync4::fields(text);
    if (parts.size() < 2) return 0;
    float threshold = std::stof(parts.front()) / 1000000;
    parts.erase(parts.begin());
    Samples expected;
    for (auto& part : parts) {
        auto sep = part.find(':');
        if (sep == std::string::npos) return 0;
        expected.push_back(std::stof(part.substr(0, sep))/1000);
        part.erase(0, sep+1);
    }
    auto contour = pitch(wave);
    auto audio = mono(wave, 44100);
    std::vector<bool> voiced(contour.size());
    bool any = false;
    for (int i = 0; i < int(contour.size()); ++i) {
        if (contour[i] <= -50) continue;
        int left = std::max(0, i*441-1411), right = std::min(int(audio.size()), i*441+1411);
        voiced[i] = std::any_of(audio.begin()+left, audio.begin()+right,
                                [threshold](float x) { return std::abs(x) >= threshold; });
        any |= voiced[i];
    }
    if (!any) return 0;
    auto aligned = sync4::align(mono(wave, 16000), parts, -1);
    if (aligned.words.empty()) return 0;
    float points = 0;
    for (auto& word : aligned.words) {
        if (word.score < -3) continue;
        int first = std::lround(word.start*100);
        int last = std::min(int(voiced.size()), int(std::lround(std::min(word.end, word.start+.35f)*100)));
        if (first >= last || std::find(voiced.begin()+first, voiced.begin()+last, true) == voiced.begin()+last)
            continue;
        float error = std::abs(word.start - expected[word.owner]);
        points += std::clamp((.18f-error)/.14f, 0.f, 1.f);
    }
    return std::round(100*points/aligned.words.size());
}

static Samples request(unsigned kind, int rate, const Samples& pcm, const std::string& text) {
    if (kind == 6) return {rapTiming(convert(pcm, rate, 44100), text)};
    if (kind == 0) return pcm;
    if (kind == 1) return split::isolate(pcm, rate);
    if (kind >= 2 && kind <= 5) {
        auto wave = convert((kind == 2 || kind == 4) ? split::isolate(pcm, rate) : pcm, rate, 44100);
        auto contour = pitch(wave);
        if (kind >= 4) return contour;
        Samples marks;
        if (!text.empty()) {
            try { marks = sync4::timing(wave, text); }
            catch (const std::exception& e) { std::fprintf(stderr, "WordSync: %s\n", e.what()); }
        }
        Samples out{float(contour.size()), float(marks.size())};
        out.insert(out.end(), contour.begin(), contour.end());
        out.insert(out.end(), marks.begin(), marks.end());
        out.insert(out.end(), wave.begin(), wave.end());
        return out;
    }
    throw std::runtime_error("Unknown vocal request");
}

static bool finite(const Samples& samples) {
    return std::all_of(samples.begin(), samples.end(), [](float v) { return std::isfinite(v); });
}

int main() try {
#ifdef _WIN32
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    for (;;) {
        uint32_t header[4];
        size_t n = std::fread(header, 1, sizeof(header), stdin);
        if (!n && std::feof(stdin)) return 0;
        if (n != sizeof(header)) return 1;
        const auto [kind, rate, frames, bytes] = header;
        if (rate < 8000 || rate > 192000 || !frames || frames > rate * 16 || bytes > 65536)
            return 1;
        Samples pcm(2 * frames);
        std::string text(bytes, 0);
        if (std::fread(pcm.data(), sizeof(float), pcm.size(), stdin) != pcm.size() ||
            std::fread(text.data(), 1, bytes, stdin) != bytes || !finite(pcm)) return 1;
        Samples out = request(kind, rate, pcm, text);
        if (out.size() > 2 * 192000 * 16 || !finite(out)) return 1;
        uint32_t count = out.size();
        if (std::fwrite(&count, sizeof(count), 1, stdout) != 1 ||
            std::fwrite(out.data(), sizeof(float), count, stdout) != count ||
            std::fflush(stdout)) return 1;
    }
} catch (const std::exception& e) {
    std::fprintf(stderr, "Vocal worker: %s\n", e.what());
    return 1;
}
