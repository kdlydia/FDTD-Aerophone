#pragma once

#include <juce_audio_basics/juce_audio_basics.h>

class HarmonicOscillator
{
public:
    HarmonicOscillator() = default;

    void prepareToPlay (double sampleRate, int samplesPerBlock);
    void processBlock (juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi);

private:
    float _fs; // samplerate (Hz)
    float _f0; // fundamental freq (Hz)

    float _u; // displacement
    float _u1; // previous displacement
    float _u2; // 2x previous displacement

    float _k; // time step
    float _coef; // scheme update coefficient

    float _pi; // pi lol 


    JUCE_DECLARE_NON_COPYABLE_WITH_LEAK_DETECTOR (HarmonicOscillator)
};
