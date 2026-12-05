#include "DampedWave.h"

void DampedWave::prepareToPlay(double sampleRate, int samplesPerBlock)
{
    _fs = static_cast<float>(sampleRate);
    _f0 = 100; // fundamental frequency 
    _T60 = 8; // time to decay by 60dB

    _k = 1.f / _fs;
    _pi = 3.14159265358979323846f;
    
    // y = c/L.  f0 = c/2L.   y = (2*L*f0) / L.  therefore gamma = 2 * _f0
    float gamma = 2.f * _f0; // wave speed divided by length
    float sigma0 = 3.f * std::log(10.f) / _T60; // loss coefficient

    _N = static_cast<int>(std::floor(1.f / (gamma * _k)));
    _h = 1.f / static_cast<float>(_N);

    _courant = gamma * _k / _h;

    // create the tridiagonal matrix (1, -2, 1)
    Eigen::MatrixXf denseB = Eigen::MatrixXf::Zero(_N, _N);
    float maindiag = (-2.f * pow(_courant, 2.f) + 2.f) / (sigma0 * _k + 1.f);
    float offdiag = pow(_courant, 2.f) / (sigma0 * _k + 1.f);
    denseB.diagonal(0).setConstant(maindiag);
    denseB.diagonal(1).setConstant(offdiag);
    denseB.diagonal(-1).setConstant(offdiag);

    _B = denseB.sparseView(); // convert to sparse matrix

    _c = (1 - sigma0 * _k) / (1 + sigma0 * _k);

    _uNext = Eigen::VectorXf::Zero(_N);
    _u     = Eigen::VectorXf::Zero(_N);
    _uPrev = Eigen::VectorXf::Zero(_N);

    _outIndex = static_cast<int>(.8 * _N); // measure from index towards the end

    juce::ignoreUnused (samplesPerBlock);
}

void DampedWave::excite(int samp_index, float value)
{
    _u[samp_index] = value;
    _u[samp_index + 1] = value/2.f;
    _u[samp_index - 1] = value/2.f;
    _u[samp_index + 2] = value/4.f;
    _u[samp_index - 2] = value/4.f;
}

void DampedWave::processBlock (juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi)
{
    buffer.clear();
    juce::ignoreUnused (midi);

    for (int i = 0; i < buffer.getNumSamples(); i++)
    {
        _uNext = (_B * _u) - (_c * _uPrev);
        for (int j = 0; j < buffer.getNumChannels(); j++)
        {
            buffer.setSample(j, i, _u[_outIndex]);
        }

        _uPrev.swap(_u);
        _u.swap(_uNext);
    }
}
