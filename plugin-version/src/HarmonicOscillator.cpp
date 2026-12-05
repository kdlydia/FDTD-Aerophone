#include "HarmonicOscillator.h"

void HarmonicOscillator::prepareToPlay (double sampleRate, int samplesPerBlock)
{
    _fs = static_cast<float>(sampleRate);
    _f0 = 200;

    _u = 0.003f;
    _u1 = _u;
    _u2 = _u;

    _pi = 3.14159265358979323846f;

    _k = 1.f / _fs;
    _coef = static_cast<float>(2 - (pow(_k, 2) * pow(2 * _pi * _f0, 2)));

    
    juce::ignoreUnused (samplesPerBlock);
}

void HarmonicOscillator::processBlock (juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi)
{
    buffer.clear();
    juce::ignoreUnused (midi);

    for (int i = 0; i < buffer.getNumSamples(); ++i)
    {

        _u = _coef * _u1 - _u2;
        _u2 = _u1;
        _u1 = _u;

        for (int ch = 0; ch < buffer.getNumChannels(); ++ch)
            buffer.setSample (ch, i, _u);
    }
}
