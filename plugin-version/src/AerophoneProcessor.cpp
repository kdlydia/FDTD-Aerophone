#include "AerophoneProcessor.h"
#include "AerophoneEditor.h"

AerophoneProcessor::AerophoneProcessor()
    : AudioProcessor (BusesProperties().withOutput ("Output", juce::AudioChannelSet::stereo(), true))
{
}

void AerophoneProcessor::prepareToPlay (double sampleRate, int samplesPerBlock)
{
    _dampedwave.prepareToPlay(sampleRate, samplesPerBlock);
    _oscillator.prepareToPlay (sampleRate, samplesPerBlock);
    _aerophone.prepareToPlay(sampleRate, samplesPerBlock);
}
void AerophoneProcessor::releaseResources() {}

juce::AudioProcessorEditor* AerophoneProcessor::createEditor() { return new AerophoneEditor (*this); }
bool AerophoneProcessor::hasEditor() const { return true; }

const juce::String AerophoneProcessor::getName() const { return JucePlugin_Name; }
bool AerophoneProcessor::acceptsMidi() const { return true; }
bool AerophoneProcessor::producesMidi() const { return false; }
double AerophoneProcessor::getTailLengthSeconds() const { return 0.0; }

int AerophoneProcessor::getNumPrograms() { return 1; }
int AerophoneProcessor::getCurrentProgram() { return 0; }
void AerophoneProcessor::setCurrentProgram (int) {}
const juce::String AerophoneProcessor::getProgramName (int) { return {}; }
void AerophoneProcessor::changeProgramName (int, const juce::String&) {}

void AerophoneProcessor::getStateInformation (juce::MemoryBlock&) {}
void AerophoneProcessor::setStateInformation (const void*, int) {}

// JUCE's plugin wrappers call this to create the processor.
juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new AerophoneProcessor(); }


void AerophoneProcessor::excite()
{
    //_dampedwave.excite(static_cast<int>(static_cast<float>(_dampedwave._N) * .1f), .9f);
    //_aerophone.excite();
}

void AerophoneProcessor::excitePulseTrain(bool on)
{
    _aerophone.excite(on);
}

void AerophoneProcessor::processBlock (juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi)
{   
    //_dampedwave.processBlock(buffer, midi);
    //_oscillator.processBlock (buffer, midi);
    _aerophone.processBlock(buffer, midi);
}
