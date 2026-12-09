#pragma once

#include <juce_audio_processors/juce_audio_processors.h>

#include "HarmonicOscillator.h"
#include "DampedWave.h"
#include "AerophoneSolver.h"

class AerophoneProcessor final : public juce::AudioProcessor
{
public:
    AerophoneProcessor();

    void prepareToPlay (double sampleRate, int samplesPerBlock) override;
    void releaseResources() override;

    void processBlock (juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi) override;
    using AudioProcessor::processBlock;

    juce::AudioProcessorEditor* createEditor() override;
    bool hasEditor() const override;

    const juce::String getName() const override;
    bool acceptsMidi() const override;
    bool producesMidi() const override;
    double getTailLengthSeconds() const override;

    int getNumPrograms() override;
    int getCurrentProgram() override;
    void setCurrentProgram (int index) override;
    const juce::String getProgramName (int index) override;
    void changeProgramName (int index, const juce::String& newName) override;

    void getStateInformation (juce::MemoryBlock& destData) override;
    void setStateInformation (const void* data, int sizeInBytes) override;

    // Called from the GUI thread; read on the audio thread.
    void excite();
    void excitePulseTrain(bool on);

private:
    HarmonicOscillator _oscillator;
    DampedWave _dampedwave;
    AerophoneSolver _aerophone;

    JUCE_DECLARE_NON_COPYABLE_WITH_LEAK_DETECTOR (AerophoneProcessor)
};
