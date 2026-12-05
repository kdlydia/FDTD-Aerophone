#pragma once
#include <juce_audio_basics/juce_audio_basics.h>
#include <Eigen/Sparse>

class DampedWave
{
public:
    DampedWave() = default;

    void excite (int samp_index, float amplitude);

    void prepareToPlay (double sampleRate, int samplesPerBlock);
    void processBlock (juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi);

    float _fs; // samplerate (Hz)
    float _f0; // fundamental freq (Hz)
    float _T60; // time in seconds to decay 60dB

    float _k; // time step
    float _pi; // pi lol

    int _N; // number of spatial points
    float _h; // spatial step (unitless since bore is normalized to L = 1)
    
    float _courant; // courant number


    // uNext = B(u) - c(uPrev)
    Eigen::SparseMatrix<float> _B; // coef matrix for the n step 
    float _c; // coef for the n-1 step

    // each proccessblock calculates _uNext based on _u and _uPrev
    Eigen::VectorXf _uNext;
    Eigen::VectorXf _u;
    Eigen::VectorXf _uPrev;
    int _outIndex;


};