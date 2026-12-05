#pragma once

#include <juce_audio_processors/juce_audio_processors.h>

class AerophoneProcessor;

class AerophoneEditor final : public juce::AudioProcessorEditor
{
public:
    explicit AerophoneEditor (AerophoneProcessor& p);

    void resized() override;

private:
    juce::TextButton _playButton { "Excite 100 Hz" };
};
