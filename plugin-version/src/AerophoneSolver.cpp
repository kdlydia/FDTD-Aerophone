#include "AerophoneSolver.h"

void AerophoneSolver::prepareToPlay(double sampleRate, int samplesPerBlock)
{
    _PI = 3.14159265358979323846f;

    _fs = static_cast<float>(sampleRate);
    _f0 = 100;

    float r0 = 0.0100f; // mouthpiece radius (m)

    float taper_ratio = 3; // value of S[n]/S[0] or size of open end of cone vs size of start of cone
    float eps = sqrt(taper_ratio) - 1; // S[x] = (1 + ex)^2

    float wavespeed = 343.f;
    _gamma = 4.f * _f0; // c/L (wave speed / Length)
    float L = wavespeed / _gamma; // length of cone

    _k = 1.f / _fs; // time step

    _N = static_cast<int>(std::floor(1.f / (_gamma * _k)));
    _h = 1.f / static_cast<float>(_N); // spatial step

    _courant2 = pow(_gamma * _k / _h, 2.f);

    _psi = Eigen::VectorXf::Zero(_N + 1);
    _psiNext = Eigen::VectorXf::Zero(_N + 1);
    _psiPrev = Eigen::VectorXf::Zero(_N + 1);

    Eigen::VectorXf S = Eigen::VectorXf::NullaryExpr(_N + 3, [eps, this](Eigen::Index i) {
        // defined over x = -h, 0, h, ..., 1, 1+h
        float x = (static_cast<float>(i) - 1.f) * _h;
        return pow(1.f + eps * x, 2.f);
    });

    // [S]_l = mu_xx S_l = (S_(l-1) + 2S_l + S_(l+1)) / 4    SPATIAL AVERAGE
    // defined over x = 0, h, 2h, ..., 1
    Eigen::VectorXf Savg = (S.segment(0, _N+1) + (2.f * S.segment(1, _N+1)) + S.segment(2, _N+1)) / 4.f;

    // define matrix B 
    Eigen::VectorXf a = _courant2 * (S.segment(1, _N + 1) + S.segment(0, _N + 1)).cwiseQuotient(2.f * Savg);
    Eigen::VectorXf c = _courant2 * (S.segment(1, _N + 1) + S.segment(2, _N + 1)).cwiseQuotient(2.f * Savg);
    Eigen::VectorXf b = 2.f - (a + c).array();

    _a0h = a(0) * _h;
    
    float alpha1 = 1.f / (4.f * pow(0.6133f, 2.f) * _gamma);
    float alpha2 = L / (0.6133f * r0 * sqrt(taper_ratio));
    float beta1 = _h * alpha1 / (2.f * _k);
    float beta2 = _h * alpha2 / 2.f;
    float d = 1.f + c(_N) * (beta1 + beta2);

    Eigen::MatrixXf denseB = Eigen::MatrixXf::Zero(_N + 1, _N + 1);
    denseB.diagonal(0) = b;
    denseB.diagonal(-1) = a.segment(1, _N);
    denseB.diagonal(1) = c.segment(0, _N);

    denseB(0, 0) += a(0);
    denseB(_N, _N-1) = a(_N) / d;
    denseB(_N, _N) = (b(_N) + c(_N)) / d;

    _B = denseB.sparseView();

    _radiant_end_coef = (1.f - c(_N) * (beta1 - beta2)) / d;

    _pulse_train_on = false;
    _pulse_A = .5f;
    _pulse_f = 100.f;
    _pulse_phase = 0.f;

    _rosenberg_pulse = 0.f;
}

void AerophoneSolver::excite(bool on)
{
    _pulse_train_on = on;
}

void AerophoneSolver::processBlock(juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi)
{
    buffer.clear();
    juce::ignoreUnused(midi);
    juce::ScopedNoDenormals noDenormals;

    for (int i = 0; i < buffer.getNumSamples(); i++)
    {
        _rosenberg_pulse = 0.f;
        if (_pulse_train_on)
        {
            if (_pulse_phase >= .75f)
            {
                _rosenberg_pulse = _pulse_A * std::cos(2.f * _PI * _pulse_phase);
            }

            _pulse_phase += _pulse_f / _fs;
            if (_pulse_phase > 1.f)
            {
                _pulse_phase -= 1.f;
            }
            
        }

        _psiNext.noalias() = _B * _psi;
        _psiNext.segment(0, _N) -= _psiPrev.segment(0, _N);
        _psiNext(_N) -= _radiant_end_coef * _psiPrev(_N);

        // volume-velocity source at x = 0: Psi_{-1} = Psi_0 + h u_in, entering row 0 through a_0
        _psiNext(0) += _a0h * _rosenberg_pulse;

        // pressure at the bell: p = Psi_t / gamma (centred difference)
        const float p = (_psiNext(_N) - _psiPrev(_N)) / (2.f * _k * _gamma);
        for (int j = 0; j < buffer.getNumChannels(); j++)
        {
            buffer.setSample(j, i, p);
        }
        _psiPrev.swap(_psi);
        _psi.swap(_psiNext);
    }
}