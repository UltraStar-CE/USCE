// Native adaptation of Tarun's VocalSplit preprocessing and reconstruction.
// Copyright 2026 Tarun (ptaru). Apache-2.0. See VOCALSPLIT-NOTICE.
#include <complex>

namespace split {
constexpr double pi = 3.14159265358979323846;
constexpr int size = 4096, bins = size / 2, hop = 1024, frames = 176;
constexpr int padding = size - hop, chunk = 44100 * 4, overlap = 31752;
using Complex = std::complex<float>;
using Spectrum = std::array<Complex, size>;

// Fixed-size radix-2 transform. Precompute the twiddles once per worker.
struct Transform {
    std::array<float, size> window;
    std::array<Complex, bins> roots;
    std::array<int, size> reverse{};
    Transform() {
        for (int i = 0; i < size; ++i) {
            window[i] = 0.5 - 0.5 * std::cos(2*pi*(i+1)/(size+1));
            reverse[i] = (reverse[i/2] >> 1) | ((i & 1) * bins);
        }
        for (int i = 0; i < bins; ++i)
            roots[i] = std::polar(1.f, float(-2*pi*i/size));
    }
    void fft(Spectrum& x, bool inverse) const {
        for (int i = 0; i < size; ++i)
            if (reverse[i] > i) std::swap(x[i], x[reverse[i]]);
        for (int h = 1; h < size; h *= 2)
            for (int i = 0; i < size; i += 2*h)
                for (int j = 0; j < h; ++j) {
                    auto w = roots[j * bins / h];
                    auto v = x[i+j+h] * (inverse ? std::conj(w) : w);
                    x[i+j+h] = x[i+j] - v;
                    x[i+j] += v;
                }
    }
};

static Samples block(const Samples& pcm, int first) {
    static const Transform tx;
    static auto net = model(ORT_TSTR("vocalsplit.onnx"));
    Samples spec(4 * bins * frames);
    Spectrum x;
    for (int c : {0, 1})
        for (int t = 0; t < frames; ++t) {
            for (int i = 0; i < size; ++i) {
                int k = t*hop + i - padding;
                x[i] = k >= 0 && k < chunk && first+k < int(pcm.size()/2)
                     ? pcm[2*(first+k)+c] * tx.window[i] : 0;
            }
            tx.fft(x, false);
            for (int b = 0; b < bins; ++b) {
                int k = (2*c*bins+b)*frames+t;
                spec[k] = x[b].real();
                spec[k+bins*frames] = x[b].imag();
            }
        }
    auto result = run(net, "spec", spec, {1, 4, bins, frames}, {"mask"});
    auto mask = tensor(result[0], spec.size());
    Samples voice(2*chunk), weight(chunk);
    for (int c : {0, 1})
        for (int t = 0; t < frames; ++t) {
            for (int b = 0; b < bins; ++b) {
                int k = (2*c*bins+b)*frames+t, l = k+bins*frames;
                x[b] = Complex(spec[k], spec[l]) * Complex(mask[k], mask[l]);
                if (b) x[size-b] = std::conj(x[b]);
            }
            x[0].imag(0);
            x[bins] = 0;
            tx.fft(x, true);
            for (int i = 0; i < size; ++i) {
                int k = t*hop + i - padding;
                if (k < 0 || k >= chunk) continue;
                voice[2*k+c] += x[i].real() * tx.window[i] / size;
                if (!c) weight[k] += tx.window[i] * tx.window[i];
            }
        }
    for (int i = 0; i < 2*chunk; ++i) voice[i] /= weight[i/2];
    return voice;
}

static Samples isolate(const Samples& pcm, int rate) {
    auto wave = convert(pcm, rate, 44100);
    Samples voice(wave.size());
    for (int start = 0; start < int(wave.size()/2); start += chunk-overlap) {
        auto part = block(wave, start);
        int n = std::min(chunk, int(wave.size()/2)-start);
        for (int i = 0; i < n; ++i) {
            float fade = start && i < overlap ? 0.5 - 0.5*std::cos(pi*i/(overlap-1)) : 1;
            for (int c : {0, 1}) {
                float& sample = voice[2*(start+i)+c];
                sample += fade * (part[2*i+c] - sample);
            }
        }
        if (start+n == int(wave.size()/2)) break;
    }
    auto result = convert(voice, 44100, rate);
    result.resize(pcm.size());
    return result;
}
} // namespace split
