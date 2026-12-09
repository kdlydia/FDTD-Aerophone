#include "AerophoneEditor.h"
#include "AerophoneProcessor.h"

AerophoneEditor::AerophoneEditor (AerophoneProcessor& p) : AudioProcessorEditor (p)
{
    setSize (600, 600);

    // play a 200 Hz sine while the button is held down
    _playButton.onStateChange = [this, &p] { p.excitePulseTrain( _playButton.isDown() ); };
    
    addAndMakeVisible(&_playButton);
}

void AerophoneEditor::resized()
{
    auto center = getLocalBounds().getCentre();
    _playButton.setBounds(juce::Rectangle<int>(120, 40).withCentre(center));
}