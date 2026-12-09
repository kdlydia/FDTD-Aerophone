#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <sys/time.h>

#define PI 3.14159265359f
#define N_PIPES 12


// write_wav function generated with ChatGPT
void write_wav(
    const char *filename,
    const float *audio,
    int num_samples,
    int sample_rate
) {
    FILE *fp = fopen(filename, "wb");

    if (!fp) {
        perror("Could not open WAV file");
        return;
    }

    uint16_t audio_format = 1;  // PCM
    uint16_t channels = 1;      // Mono
    uint16_t bits_per_sample = 16;
    uint16_t block_align = channels * bits_per_sample / 8;

    uint32_t fs = sample_rate;
    uint32_t byte_rate = fs * block_align;
    uint32_t data_size = num_samples * block_align;
    uint32_t chunk_size = 36 + data_size;
    uint32_t fmt_size = 16;

    // RIFF header
    fwrite("RIFF", 1, 4, fp);
    fwrite(&chunk_size, 4, 1, fp);
    fwrite("WAVE", 1, 4, fp);

    // Format chunk
    fwrite("fmt ", 1, 4, fp);
    fwrite(&fmt_size, 4, 1, fp);
    fwrite(&audio_format, 2, 1, fp);
    fwrite(&channels, 2, 1, fp);
    fwrite(&fs, 4, 1, fp);
    fwrite(&byte_rate, 4, 1, fp);
    fwrite(&block_align, 2, 1, fp);
    fwrite(&bits_per_sample, 2, 1, fp);

    // Data chunk
    fwrite("data", 1, 4, fp);
    fwrite(&data_size, 4, 1, fp);

    // Find peak amplitude for normalization
    float peak = 0.f;

    for (int i = 0; i < num_samples; ++i) {
        peak = fmaxf(peak, fabsf(audio[i]));
    }

    float gain = peak > 0.f ? 0.7f / peak : 0.f;

    // Convert floating-point samples to 16-bit PCM
    for (int i = 0; i < num_samples; ++i) {
        int16_t sample = (int16_t) (
            audio[i] * gain * 32767.f
        );

        fwrite(&sample, 2, 1, fp);
    }

    fclose(fp);
}


__global__
void evolve(
    float *const psi_next,
    const float *const psi_curr,
    const float *const psi_prev,
    const float *const S,
    const float *const S_mu,
    float lam2
) {
    int i = threadIdx.x + 1;//blockIdx.x + 1;
    psi_next[i] =
        lam2 * (S[i+1] + S[i]) / (2*S_mu[i]) * psi_curr[i+1] +
        lam2 * (S[i] + S[i-1]) / (2*S_mu[i]) * psi_curr[i-1] +
        (2 - lam2 * (S[i+1] + 2*S[i] + S[i-1]) / (2*S_mu[i])) * psi_curr[i] -
        psi_prev[i];
}


float pos(float x) {
    return (x + fabsf(x))/2.f;
}


float sign(float x) {
    return (x > 0.f) - (x < 0.f);
}


int main() {
    float rho = 1.2;  // Air density [kg/m^3]
    float c = 343;    // Wave speed [m/s]
    float L = 1.5;    // Bore length [m]
    float sqrt_2_rho = sqrtf(2.f/rho);

    // Discretization
    float fs = 48e3;
    float dt = 1/fs;
    float dx = dt*c;
    int nx = (int) (L/dx);
    dx = L / (float) nx;
    float lam = c * dt/dx;
    float lam2 = powf(lam,2);
    printf("Spatial intervals: nx=%d\n", nx);

    float R0 = 0.3e-2;  // Bore input radius [m]
    float RN = 4e-2;    // Bore output radius [m]
    float *S;
    cudaMallocManaged(&S, (nx+1) * sizeof(float));
    float *S_mu;
    cudaMallocManaged(&S_mu, (nx+1) * sizeof(float));
    for (int i = 0; i < nx+1; ++i) {
        float R = R0 + i * (RN-R0) / (float) nx;
        S[i] = PI * R*R;
    }
    for (int i = 0; i < nx+1; ++i) {
        float S_l;
        if (i == 0) {
            S_l = S[0];
        } else {
            S_l = S[i-1];
        }

        float S_r;
        if (i == nx) {
            S_r = S[nx];
        } else {
            S_r = S[i+1];
        }

        S_mu[i] = 0.5*S[i] + 0.25*S_l + 0.25*S_r;
    }

    // Radiating boundary
    float alpha1 = 1 / (4 * powf(0.6133,2) * c);
    float alpha2 = 1 / (0.6133 * RN);

    // Coefficients at radiating end
    float a1_r = powf(lam,2) * (S[nx] + S[nx]) / 2.f / S_mu[nx];
    float a2_r = powf(lam,2) * (S[nx] + S[nx-1]) / 2.f / S_mu[nx];
    float a3_r = 2 - powf(lam,2) * (S[nx] + 2*S[nx] + S[nx-1]) / 2.f / S_mu[nx];

    // Reed
    float p_m = 2e3;        // Blowing pressure [Pa]
    float R_S = 100e-6;     // Area [m^2]
    float R_w = 2e-2;       // Flow width [m]
    float R_m = 8e-6;       // Mass [kg]
    float R_k = 1200;       // Stiffness [N/m]
    float R_w02 = R_k/R_m;  // Natural frequency squared [rad^2/s^2]
    float R_d = 9e3;        // Damping [1/s]  (sigma_0 in Bilbao book)
    float R_kc = 82.5e6;    // Collision stiffness [N/m^alpha]  (omega_1 in Bilbao book)
    float R_alpha = 2.5;    // Collision exponent
    float R_H0 = 0.3e-3;    // Equilibrium position [m]

    // Bore state
    float *psi_next_all[N_PIPES];
    float *psi_curr_all[N_PIPES];
    float *psi_prev_all[N_PIPES];

    // Reed state
    float R_y_next_all[N_PIPES];
    float R_y_curr_all[N_PIPES];
    float R_y_prev_all[N_PIPES];
    float R_zeta_all[N_PIPES];  // Auxiliary variable from energy quadratization

    for (int pipe = 0; pipe < N_PIPES; ++pipe) {
        cudaMallocManaged(&psi_next_all[pipe], (nx+1) * sizeof(float));
        memset(psi_next_all[pipe], 0, (nx+1) * sizeof(float));

        cudaMallocManaged(&psi_curr_all[pipe], (nx+1) * sizeof(float));
        memset(psi_curr_all[pipe], 0, (nx+1) * sizeof(float));

        cudaMallocManaged(&psi_prev_all[pipe], (nx+1) * sizeof(float));
        memset(psi_prev_all[pipe], 0, (nx+1) * sizeof(float));

        R_y_curr_all[pipe] = R_H0;
        R_y_prev_all[pipe] = R_H0;
        R_zeta_all[pipe] = 0;
    }

    const float SIM_T = 20;
    const int SIM_N = (int) (SIM_T * fs);

    float *audio_out = (float *) calloc(SIM_N, sizeof(float));

    struct timeval ti, tf;
    double elapsed_time;
    gettimeofday(&ti, NULL);

    for (int n = 0; n < SIM_N; ++n) {
        for (int pipe = 0; pipe < N_PIPES; ++pipe) {
            float *psi_next = psi_next_all[pipe];
            float *psi_curr = psi_curr_all[pipe];
            float *psi_prev = psi_prev_all[pipe];

            float R_y_curr = R_y_curr_all[pipe];
            float R_y_prev = R_y_prev_all[pipe];
            float R_zeta = R_zeta_all[pipe];

            evolve<<<1, nx-1>>>(psi_next, psi_curr, psi_prev, S, S_mu, lam2);

            // Radiating boundary at right end
            psi_next[nx] = (
                dx*a1_r*alpha1*psi_prev[nx]/(2.f*dt) -
                dx*a1_r*alpha2*psi_prev[nx]/2.f +
                a1_r*psi_curr[nx] +
                a2_r*psi_curr[nx-1] +
                a3_r*psi_curr[nx] -
                psi_prev[nx]
            ) / (1.f + dx*a1_r*alpha1/(2.f*dt) + dx*a1_r*alpha2/2.f);

            // Reed
            float g = sqrtf(
                (R_alpha+1.f) * R_kc *
                powf(pos(-R_y_curr), R_alpha-1.f) / 2.f
            );

            float R_a1 = -2.f/dt * (R_y_curr-R_y_prev)/dt + R_w02*R_y_prev - R_w02*R_H0 - g*R_zeta/R_m;
            float R_a2 = 2.f/dt + 2.f*R_d + R_w02*dt + dt*g*g/(2.f*R_m);

            float R_b3 = R_a2*R_m/(R_S*R_S);
            float R_b1 = R_w*pos(R_y_curr)*sqrt_2_rho*R_b3;
            float R_b2 = R_S*R_a1/R_a2*R_b3;

            float R_beta = 2.f*c*c/dx;
            float R_c1 = -2.f*S_mu[0]/(rho*R_beta*dt);
            float R_c2 =
                -R_c1*p_m -
                2.f*c*c*S_mu[0]/(R_beta*dx) * (psi_curr[1]-psi_curr[0])/dx -
                2.f*S_mu[0]/(R_beta*dt) * (psi_curr[0]-psi_prev[0])/dt;

            float R_d1 = R_b1/(1.f-R_b3*R_c1);
            float R_d2 = (R_b2-R_b3*R_c2)/(1.f-R_b3*R_c1);

            float p_delta_C = -R_d1 + sqrtf(R_d1*R_d1 + 4.f*fabsf(R_d2));
            float p_delta = -sign(R_d2) * p_delta_C*p_delta_C / 4.f;
            float p_in = p_m-p_delta;

            float R_e1 = 1.f/(dt*dt) + R_d/dt + R_w02/2.f + g*g/(4.f*R_m);
            float R_e2 = -2.f/(dt*dt);
            float R_e3 = 1.f/(dt*dt) - R_d/dt + R_w02/2.f - g*g/(4.f*R_m);
            float R_e4 = -R_w02*R_H0 - g*R_zeta/R_m;

            R_y_next_all[pipe] = (
                -R_S*p_delta/R_m - R_e2*R_y_curr - R_e3*R_y_prev - R_e4
            ) / R_e1;

            R_zeta_all[pipe] -= g*(R_y_next_all[pipe]-R_y_prev)/2.f;

            // Reed-driven boundary at left end
            psi_next[0] = p_in*2.f*dt/rho + psi_prev[0];

            // Pressure at the radiating end
            audio_out[n] += rho*(psi_next[nx]-psi_prev[nx])/(2.f*dt);
        }

        cudaDeviceSynchronize();


        for (int pipe = 0; pipe < N_PIPES; ++pipe) {
            // Rotate bore-state pointers
            float *tmp1 = psi_prev_all[pipe];
            psi_prev_all[pipe] = psi_curr_all[pipe];
            psi_curr_all[pipe] = psi_next_all[pipe];
            psi_next_all[pipe] = tmp1;

            // Update reed state
            R_y_prev_all[pipe] = R_y_curr_all[pipe];
            R_y_curr_all[pipe] = R_y_next_all[pipe];
        }
    }

    gettimeofday(&tf, NULL);
    elapsed_time = tf.tv_sec - ti.tv_sec;
    elapsed_time += (tf.tv_usec - ti.tv_usec) / 1.0e6;
    printf("Elapsed time: %f\n", elapsed_time);

    write_wav("audio_out_cuda.wav", audio_out, SIM_N, fs);

    return 0;
}
