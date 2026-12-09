#pragma once
#include <juce_audio_basics/juce_audio_basics.h>
#include <Eigen/Sparse>
#include <atomic>

class AerophoneSolver
{
public:
    AerophoneSolver() = default;

    void prepareToPlay (double sampleRate, int samplesPerBlock);
    void processBlock (juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi);
    void excite(bool on);

    // quantities that a user can define the tube with
    float _fs; // samplerate (Hz)
    float _f0; // fundamental (Hz)

    float _PI;

    float _gamma; // c/L (wave speed / Length)
    float _a0h; // useful constant for converting impulse to psi domain

    // scheme quantities
    float _k; // time step
    float _h; // spatial step
    int _N; // number of spatial points

    float _courant2;
    Eigen::SparseMatrix<float> _B; 

    Eigen::VectorXf _psi;
    Eigen::VectorXf _psiNext;
    Eigen::VectorXf _psiPrev;

    // Rosenberg glottal pulse train (volume velocity u_in at x = 0)
    std::atomic<bool> _pulse_train_on { false };

    float _pulse_A;      // peak volume velocity (scaled units)
    float _pulse_f;      // pulse rate (Hz)
    float _pulse_phase;  // position in the current period, [0, 1)

    float _rosenberg_pulse; // excitation of tube

    float _radiant_end_coef;
};