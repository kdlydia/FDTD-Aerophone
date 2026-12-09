#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <sys/time.h>

#define PI 3.14159265359f
#define N_PIPES 36
#define THREADS_PER_BLOCK 1024
#define VEC_LEN (N_PIPES*THREADS_PER_BLOCK)
#define BUF_LEN 64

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


__device__ float pos(float x) {
    return (x + fabsf(x))/2.f;
}


__device__ float sign(float x) {
    return (x > 0.f) - (x < 0.f);
}


__global__
void evolve(
    float *psi_next,
    float *psi_curr,
    float *psi_prev,
    const float *const psi_C1,
    const float *const psi_C2,
    const float *const psi_C3,
    const float *const psi_C4,
    float *R_y_next,
    float *R_y_curr,
    float *R_y_prev,
    float *R_zeta,
    const int *const nx_all,
    const float *const dx_all,
    float *const audio_buf,
    const float *const S_mu,
    const float *const p_m,
    float dt, float rho, float c, float sqrt_2_rho,
    float R_S, float R_w, float R_m, float R_w02,
    float R_d, float R_kc, float R_alpha, float R_H0,
    int n_samples
) {
    int p = blockIdx.x;
    int i = blockIdx.x * blockDim.x + threadIdx.x;

    int idxl = blockIdx.x * blockDim.x;
    int idxr = idxl + nx_all[p];
    float dx = dx_all[p];

    for (int n = 0; n < n_samples; ++n) {
        if (threadIdx.x == 0) {
            // Reed
            float g = sqrtf(
                (R_alpha+1.f) * R_kc *
                powf(pos(-R_y_curr[p]), R_alpha-1.f) / 2.f
            );

            float R_a1 = -2.f/dt * (R_y_curr[p]-R_y_prev[p])/dt +
                R_w02*R_y_prev[p] - R_w02*R_H0 - g*R_zeta[p]/R_m;
            float R_a2 = 2.f/dt + 2.f*R_d + R_w02*dt + dt*g*g/(2.f*R_m);

            float R_b3 = R_a2*R_m/(R_S*R_S);
            float R_b1 = R_w*pos(R_y_curr[p])*sqrt_2_rho*R_b3;
            float R_b2 = R_S*R_a1/R_a2*R_b3;

            float R_beta = 2.f*c*c/dx;
            float R_c1 = -2.f*S_mu[idxl]/(rho*R_beta*dt);
            float R_c2 =
                -R_c1*p_m[p] -
                2.f*c*c*S_mu[idxl]/(R_beta*dx) *
                    (psi_curr[idxl+1]-psi_curr[idxl])/dx -
                2.f*S_mu[idxl]/(R_beta*dt) *
                    (psi_curr[idxl]-psi_prev[idxl])/dt;

            float R_d1 = R_b1/(1.f-R_b3*R_c1);
            float R_d2 = (R_b2-R_b3*R_c2)/(1.f-R_b3*R_c1);

            float p_delta_C = -R_d1 + sqrtf(R_d1*R_d1 + 4.f*fabsf(R_d2));
            float p_delta = -sign(R_d2) * p_delta_C*p_delta_C / 4.f;
            float p_in = p_m[p]-p_delta;

            float R_e1 = 1.f/(dt*dt) + R_d/dt + R_w02/2.f + g*g/(4.f*R_m);
            float R_e2 = -2.f/(dt*dt);
            float R_e3 = 1.f/(dt*dt) - R_d/dt + R_w02/2.f - g*g/(4.f*R_m);
            float R_e4 = -R_w02*R_H0 - g*R_zeta[p]/R_m;

            R_y_next[p] = (
                -R_S*p_delta/R_m - R_e2*R_y_curr[p] - R_e3*R_y_prev[p] - R_e4
            ) / R_e1;

            R_zeta[p] -= g*(R_y_next[p]-R_y_prev[p])/2.f;

            psi_next[idxl] = p_in*2.f*dt/rho + psi_prev[idxl];
        } else if (i < idxr) {
            // Bore interior
            psi_next[i] =
                psi_C1[i] * psi_curr[i+1] +
                psi_C2[i] * psi_curr[i-1] +
                psi_C3[i] * psi_curr[i] +
                psi_C4[i] * psi_prev[i];
        } else if (i == idxr) {
            // Radiating boundary
            psi_next[i] =
                psi_C2[i] * psi_curr[i-1] +
                psi_C3[i] * psi_curr[i] +
                psi_C4[i] * psi_prev[i];
            audio_buf[p*BUF_LEN + n] = rho * (
                psi_next[i] - psi_prev[i]
            ) / (2.f*dt);
        }

        __syncthreads();

        float *tmp = psi_prev;
        psi_prev = psi_curr;
        psi_curr = psi_next;
        psi_next = tmp;

        tmp = R_y_prev;
        R_y_prev = R_y_curr;
        R_y_curr = R_y_next;
        R_y_next = tmp;
    }
}


int main() {
    // Blowing pressure [Pa]
    float *p_m;
    cudaMallocManaged(&p_m, N_PIPES * sizeof(float));

    // Bore lengths [m]
    float L_all[N_PIPES];

    for (int p = 0; p < N_PIPES; ++p) {
        if (p % 12 == 0 || (p+9) % 12 == 0 || (p+4) % 12 == 0) {
            p_m[p] = 2.5e3;
        } else {
            p_m[p] = 0e3;
        }

        L_all[p] = 0.7f * powf(2.f, p/12.f);

        //p_m[p] = 2.5e3;
        //L_all[p] = 0.3f * pow(2.f, p/60.f);
    }

    float rho = 1.2;  // Air density [kg/m^3]
    float c = 343;    // Wave speed [m/s]
    float sqrt_2_rho = sqrtf(2.f/rho);

    float lam2_all[N_PIPES];
    float *dx_all;
    int *nx_all;
    cudaMallocManaged(&dx_all, N_PIPES * sizeof(float));
    cudaMallocManaged(&nx_all, N_PIPES * sizeof(int));

    float fs = 48e3;
    float dt = 1/fs;

    for (int p = 0; p < N_PIPES; ++p) {
        // Discretization
        float dx = dt*c;
        float L = L_all[p];

        int nx = (int) (L/dx);
        if (nx < 1 || nx >= THREADS_PER_BLOCK) {
            fprintf(stderr, "Pipe %d does not fit in a thread block\n", p);
            return 1;
        }
        nx_all[p] = nx;

        dx = L_all[p] / (float) nx;
        dx_all[p] = dx;

        float lam2 = powf(c * dt/dx, 2);
        lam2_all[p] = lam2;

        printf("Pipe %d: L=%f m, nx=%d, lam2=%f\n", p, L, nx, lam2);
    }

    float R0 = 0.3e-2;  // Bore input radius [m]
    float RN = 4e-2;    // Bore output radius [m]

    float *S = (float *) malloc(VEC_LEN * sizeof(float));
    float *S_mu;
    cudaMallocManaged(&S_mu, VEC_LEN * sizeof(float));

    float *psi_C1;
    float *psi_C2;
    float *psi_C3;
    float *psi_C4;
    cudaMallocManaged(&psi_C1, VEC_LEN * sizeof(float));
    cudaMallocManaged(&psi_C2, VEC_LEN * sizeof(float));
    cudaMallocManaged(&psi_C3, VEC_LEN * sizeof(float));
    cudaMallocManaged(&psi_C4, VEC_LEN * sizeof(float));

    memset(psi_C1, 0, VEC_LEN * sizeof(float));
    memset(psi_C2, 0, VEC_LEN * sizeof(float));
    memset(psi_C3, 0, VEC_LEN * sizeof(float));
    memset(psi_C4, 0, VEC_LEN * sizeof(float));

    int ni = 0;  // Starting index for current pipe
    for (int p = 0; p < N_PIPES; ++p) {
        int nx = nx_all[p];
        float dx = dx_all[p];
        float lam2 = lam2_all[p];

        for (int i0 = 0; i0 < nx+1; ++i0) {
            int i = i0+ni;
            float R = R0 + i0 * (RN-R0) / (float) nx;
            S[i] = PI * R*R;
        }

        for (int i0 = 0; i0 < nx+1; ++i0) {
            int i = i0+ni;

            float S_l;
            if (i0 == 0) {
                S_l = S[i];
            } else {
                S_l = S[i-1];
            }

            float S_r;
            if (i0 == nx) {
                S_r = S[i];
            } else {
                S_r = S[i+1];
            }

            S_mu[i] = 0.5*S[i] + 0.25*S_l + 0.25*S_r;

            if (i0 == nx) {
                // Radiating boundary
                float alpha1 = 1 / (4 * powf(0.6133,2) * c);
                float alpha2 = 1 / (0.6133 * RN);
                float a1_r = lam2 * (S[ni+nx] + S[ni+nx]) / 2.f / S_mu[ni+nx];
                float a2_r = lam2 * (S[ni+nx] + S[ni+nx-1]) / 2.f / S_mu[ni+nx];
                float a3_r = 2 - lam2 * (S[ni+nx] + 2*S[ni+nx] + S[ni+nx-1]) / 2.f / S_mu[ni+nx];
                float denom = 1.f + dx*a1_r*alpha1/(2.f*dt) + dx*a1_r*alpha2/2.f;
                psi_C1[i] = 0.f;
                psi_C2[i] = a2_r / denom;
                psi_C3[i] = (a1_r + a3_r) / denom;
                psi_C4[i] = (dx*a1_r*alpha1/(2.f*dt) - dx*a1_r*alpha2/2.f - 1.f) / denom;
            } else {
                // Interior of the bore
                psi_C1[i] = lam2 * (S_r + S[i]) / (2*S_mu[i]);
                psi_C2[i] = lam2 * (S[i] + S_l) / (2*S_mu[i]);
                psi_C3[i] = 2 - lam2 * (S_r + 2*S[i] + S_l) / (2*S_mu[i]);
                psi_C4[i] = -1.f;
            }
        }

        ni += THREADS_PER_BLOCK;
    }

    // Reed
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
    float *psi_next;
    float *psi_curr;
    float *psi_prev;
    cudaMallocManaged(&psi_next, VEC_LEN * sizeof(float));
    cudaMallocManaged(&psi_curr, VEC_LEN * sizeof(float));
    cudaMallocManaged(&psi_prev, VEC_LEN * sizeof(float));

    memset(psi_next, 0, VEC_LEN * sizeof(float));
    memset(psi_curr, 0, VEC_LEN * sizeof(float));
    memset(psi_prev, 0, VEC_LEN * sizeof(float));

    // Reed state
    float *R_y_next;
    float *R_y_curr;
    float *R_y_prev;
    float *R_zeta;  // Auxiliary variable from energy quadratization
    cudaMallocManaged(&R_y_next, N_PIPES * sizeof(float));
    cudaMallocManaged(&R_y_curr, N_PIPES * sizeof(float));
    cudaMallocManaged(&R_y_prev, N_PIPES * sizeof(float));
    cudaMallocManaged(&R_zeta, N_PIPES * sizeof(float));

    for (int p = 0; p < N_PIPES; ++p) {
        R_y_curr[p] = R_H0;
        R_y_prev[p] = R_H0;
    }
    memset(R_zeta, 0, N_PIPES * sizeof(float));

    float *audio_buf;
    cudaMallocManaged(&audio_buf, N_PIPES * BUF_LEN * sizeof(float));

    const float SIM_T = 16;
    const int SIM_N = (int) (SIM_T * fs);

    float *audio_out = (float *) calloc(SIM_N, sizeof(float));

    struct timeval ti, tf;
    double elapsed_time;
    gettimeofday(&ti, NULL);

    for (int n = 0; n < SIM_N; n += BUF_LEN) {
        int n_samples = SIM_N - n < BUF_LEN ? SIM_N - n : BUF_LEN;
        evolve<<<N_PIPES, THREADS_PER_BLOCK>>>(
            psi_next, psi_curr, psi_prev,
            psi_C1, psi_C2, psi_C3, psi_C4,
            R_y_next, R_y_curr, R_y_prev, R_zeta,
            nx_all, dx_all, audio_buf, S_mu, p_m,
            dt, rho, c, sqrt_2_rho,
            R_S, R_w, R_m, R_w02, R_d, R_kc, R_alpha, R_H0,
            n_samples
        );

        cudaError_t err = cudaDeviceSynchronize();
        if (err != cudaSuccess) {
            fprintf(stderr, "CUDA error: %s\n", cudaGetErrorString(err));
            return 1;
        }

        // Mix pipe outputs
        for (int k = 0; k < n_samples; ++k) {
            for (int p = 0; p < N_PIPES; ++p) {
                audio_out[n+k] += audio_buf[p*BUF_LEN + k];
            }
        }

        // Rotate state vectors to match GPU
        for (int k = 0; k < n_samples % 3; ++k) {
            float *tmp = psi_prev;
            psi_prev = psi_curr;
            psi_curr = psi_next;
            psi_next = tmp;

            tmp = R_y_prev;
            R_y_prev = R_y_curr;
            R_y_curr = R_y_next;
            R_y_next = tmp;
        }
    }

    gettimeofday(&tf, NULL);
    elapsed_time = tf.tv_sec - ti.tv_sec;
    elapsed_time += (tf.tv_usec - ti.tv_usec) / 1.0e6;
    printf("Elapsed time: %f s\n", elapsed_time);

    write_wav("cuda_audio_out.wav", audio_out, SIM_N, fs);

    return 0;
}
