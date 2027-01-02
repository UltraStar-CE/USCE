// One estimate per 10 ms, using a centered 64 ms window at 8 kHz.
// Normalized autocorrelation avoids selecting the shortest harmonic on
// unvoiced consonants. -100 marks silence and aperiodic frames.
static Samples mono(const Samples& wave, int rate) {
    auto pcm = convert(wave, 44100, rate);
    for (size_t i = 0; i < pcm.size()/2; ++i)
        pcm[i] = (pcm[2*i] + pcm[2*i+1]) * 0.5f;
    pcm.resize(pcm.size()/2);
    return pcm;
}

static Samples pitch(const Samples& wave) {
    auto audio = mono(wave, 8000);
    Samples contour(audio.size()/80 + 1, -100);
    for (int f = 0; f < int(contour.size()); ++f) {
        float frame[512], energy[513]{}, corr[126];
        float mean = 0;
        for (int i = 0; i < 512; ++i) {
            int k = f*80+i-256;
            frame[i] = k >= 0 && k < int(audio.size()) ? audio[k] : 0;
            mean += frame[i]/512;
        }
        for (int i = 0; i < 512; ++i) {
            frame[i] -= mean;
            energy[i+1] = energy[i] + frame[i]*frame[i];
        }
        if (energy[512] < .004f) continue;
        for (int lag = 7; lag <= 125; ++lag) {
            float sum = 0;
            for (int i = lag; i < 512; ++i)
                sum += frame[i]*frame[i-lag];
            corr[lag] = 2*sum / (energy[512] - energy[lag] + energy[512-lag]);
        }
        float threshold = std::max(.58f, .92f * *std::max_element(corr+8, corr+125));
        for (int k = 8; k < 125; ++k) {
            float a = corr[k-1], b = corr[k], c = corr[k+1];
            if (b <= a || b < c || b < threshold) continue;
            float lag = k + .5f*(a-c)/((a-b)+(c-b));
            contour[f] = 33 + 12*std::log2(8000.f/lag/440);
            break;
        }
    }
    return contour;
}
