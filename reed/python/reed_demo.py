import numpy as np
import scipy as sp
import matplotlib as mpl
import matplotlib.pyplot as plt
import matplotlib.animation
import soundfile as sf

L = 0.9    # Bore length [m]
c = 343    # Wave speed [m/s]
rho = 1.2  # Air density [kg / m^3]
p_m = 3e3  # Blowing pressure [Pa]

# Discretization
fs = 48e3
dt = 1/fs
dx = dt * c
nx = int(L / dx)
dx = L/nx
lam = c * dt/dx

R0 = 0.255e-2  # Bore input radius [m]
RN = 3e-2    # Bore output radius [m]
R = np.linspace(R0, RN, num=nx+1)
S = np.pi * R**2
S_ext = np.concatenate([[S[0]], S, [S[-1]]])

# [S] grid function (mu_xx S)
S_mu = 0.5*S + 0.25*S_ext[2:] + 0.25*S_ext[:-2]

# Radiating boundary
alpha1 = 1 / (4 * 0.6133**2 * c)
alpha2 = 1 / (0.6133 * RN)

# Coefficients at right (radiating) end
a1_r = lam**2 * (S[-1] + S[-1]) / 2 / S_mu[-1]
a2_r = lam**2 * (S[-1] + S[-2]) / 2 / S_mu[-1]
a3_r = 2 - lam**2 * (S[-1] + 2*S[-1] + S[-2]) / 2 / S_mu[-1]

# Coefficients at left end
a1_l = lam**2 * (S[1] + S[0]) / 2 / S_mu[0]
a2_l = lam**2 * (S[0] + S[0]) / 2 / S_mu[0]
a3_l = 2 - lam**2 * (S[1] + 2*S[0] + S[0]) / 2 / S_mu[0]

# Reed
R_S = 100e-6     # Area [m^2]
R_w = 2e-2       # Flow width [m]
R_m = 8e-6       # Mass [kg]
R_k = 1200       # Stiffness [N/m]
R_w02 = R_k/R_m  # Natural frequency squared [rad^2/s^2]
R_d = 9e3        # Damping [1/s]  (sigma_0 in Bilbao book)
R_kc = 82.5e6    # Collision stiffness [N/m^alpha]  (omega_1 in Bilbao book)
R_alpha = 2.5    # Collision exponent
R_H0 = 0.3e-3    # Equilibrium position [m]

# Time evolution matrix
diag_c = 2 - lam**2 * (S_ext[2:] + 2*S + S_ext[:-2]) / 2 / S_mu
diag_t = lam**2 * (S[1:] + S[:-1]) / 2 / S_mu[:-1]
diag_b = lam**2 * (S[1:] + S[:-1]) / 2 / S_mu[1:]
M = sp.sparse.diags_array(
    (diag_c, diag_t, diag_b),
    offsets=(0, 1, -1)
)

# Bore state
psi_next = np.zeros(nx+1)
psi_curr = np.zeros(nx+1)
psi_prev = np.zeros(nx+1)
#psi_prev[4] = 1000  # Impulse into the system

# Reed state
R_y_curr = R_H0
R_y_prev = R_H0
R_zeta = 0

SIM_T = 6  # Simulation time [s]
SIM_N = int(SIM_T * fs)

pressure = np.zeros((SIM_N, nx+1))
reed_y = np.zeros(SIM_N)


def pos(x):
    # Positive part of x
    return (x + np.abs(x))/2


def stft(input_sound, dft_size, hop_size, window):
    # Pad input_sound and determine the number of DFT hops
    n_hops = (len(input_sound) - (dft_size - hop_size)) / hop_size
    n_hops_int = int(n_hops)
    if n_hops > n_hops_int:
        n_hops = n_hops_int + 1
        samples_to_append = int((n_hops*hop_size + dft_size-hop_size) - len(input_sound))
        input_sound = np.concatenate([input_sound, np.zeros(samples_to_append)])
    else:
        n_hops = n_hops_int

    hop_starts = np.arange(0, n_hops*hop_size, hop_size)
    n = np.linspace(hop_starts, hop_starts+dft_size, num=dft_size, endpoint=False, dtype=int)
    n = n.T

    x = input_sound[n]
    win = np.zeros(x.shape)
    win[:] = window
    x *= win

    f = np.fft.rfft(x).T

    return f


def plot_stft(f, hop_size, sr, ax=None):
    t = np.arange(f.shape[1]) * hop_size / sr
    freqs = np.linspace(0, sr/2, f.shape[0])
    X, Y = np.meshgrid(t, freqs)

    if ax is None:
        save = True
        fig, ax = plt.subplots(1, 1, figsize=(8, 2.5), layout='constrained')
    else:
        save = False

    logmag = 20*np.log10(np.abs(f) + 1e-12)
    logmag -= np.max(logmag)
    ax.pcolormesh(X, Y, logmag, cmap='inferno', vmin=-80, vmax=0)
    ax.set_ylabel('Frequency [Hz]')
    ax.set_xlabel('Time [s]')
    ax.set_yscale('log')
    ax.set_ylim([20, sr/2])

    if save:
        fig.savefig('./reed_demo_stft.png', dpi=800)


for n in range(SIM_N):
    psi_next = M @ psi_curr - psi_prev

    # At the boundaries, the matrix M does not produce the correct psi_next.
    # Overwrite the values at the boundary using the correct boundary conditions.

    # Radiating boundary at right end
    psi_next[-1] = (
        dx*a1_r*alpha1*psi_prev[-1]/2/dt - \
        dx*a1_r*alpha2*psi_prev[-1]/2 + \
        a1_r*psi_curr[-1] + \
        a2_r*psi_curr[-2] + \
        a3_r*psi_curr[-1] - \
        psi_prev[-1]
    ) / (1 + dx*a1_r*alpha1/2/dt + dx*a1_r*alpha2/2)

    # Closed boundary at right end
    #psi_next[-1] = a1_r*psi_curr[-2] + a2_r*psi_curr[-1] + a3_r*psi_curr[-1] - psi_prev[-1]

    # Closed boundary at left end
    #psi_next[0] = a1_l*psi_curr[1] + a2_l*psi_curr[0] + a3_l*psi_curr[0] - psi_prev[0]

    # Reed
    g = np.sqrt((R_alpha+1) * R_kc * pos(-R_y_curr)**(R_alpha-1) / 2)

    R_a1 = -2/dt * (R_y_curr-R_y_prev)/dt + R_w02*R_y_prev - R_w02*R_H0 - g*R_zeta/R_m
    R_a2 = 2/dt + 2*R_d + R_w02*dt + dt*(g**2)/2/R_m

    R_b3 = R_a2 * R_m / R_S**2
    R_b1 = R_w * pos(R_y_curr) * np.sqrt(2/rho) * R_b3
    R_b2 = R_S*R_a1/R_a2 * R_b3

    R_beta = 2*(c**2) / dx
    R_c1 = -2*S_mu[0] / (rho*R_beta*dt)
    R_c2 = -R_c1*p_m - \
        2*(c**2)*S_mu[0] / (R_beta*dx) * (psi_curr[1]-psi_curr[0])/dx - \
        2*S_mu[0] / (R_beta*dt) * (psi_curr[0]-psi_prev[0])/dt

    R_d1 = R_b1 / (1 - R_b3*R_c1)
    R_d2 = (R_b2 - R_b3*R_c2) / (1 - R_b3*R_c1)
    p_delta = -np.sign(R_d2) * (-R_d1 + np.sqrt(R_d1**2 + 4*np.abs(R_d2)))**2 / 4
    p_in = p_m-p_delta

    R_e1 = 1/dt**2 + R_d/dt + R_w02/2 + g**2/4/R_m
    R_e2 = -2/dt**2
    R_e3 = 1/dt**2 - R_d/dt + R_w02/2 - g**2/4/R_m
    R_e4 = -R_w02*R_H0 - g*R_zeta/R_m
    R_y_next = (-R_S*p_delta/R_m - R_e2*R_y_curr - R_e3*R_y_prev - R_e4) / R_e1
    R_zeta_next = -g * (R_y_next-R_y_prev)/2 + R_zeta

    psi_next[0] = p_in*2*dt/rho + psi_prev[0]

    f_c = -dt * g**2 / 2 * (R_y_next-R_y_prev) / (2*dt) + g*R_zeta

    # Pressure is related to the time derivative of psi
    pressure[n,:] = rho * (psi_next - psi_prev) / (2*dt)
    reed_y[n] = R_y_curr

    psi_prev[:] = psi_curr[:]
    psi_curr[:] = psi_next[:]

    R_zeta = R_zeta_next

    R_y_prev = R_y_curr
    R_y_curr = R_y_next


fig_anim, ax_anim = plt.subplots(1, 1)
def f_anim(n):
    t = n*dt
    ax_anim.clear()
    ax_anim.plot(np.linspace(0, L, nx+1), pressure[n], color='black', marker='.')
    ax_anim.set_ylim([np.min(pressure), np.max(pressure)])
    ax_anim.set_xlabel('Bore Position [m]')
    ax_anim.set_ylabel('Air Pressure [Pa]')
    fig_anim.suptitle(f'Time = {1000*t:.2f} ms')
    fig_anim.tight_layout()
anim = matplotlib.animation.FuncAnimation(
    fig_anim,
    f_anim,
    frames=len(pressure),
    interval=0.1
)

audio_out = pressure[:,-1]
out_normalized = audio_out / np.max(np.abs(audio_out))
sf.write('./reed_demo.mp3', 0.7 * out_normalized, int(fs))

ir_logmag = np.load('./cone_ir.npy')

audio_ranges_s = [(1, 2), (5, 6)]
fft_colors = ['red', 'blue']
fft_labels = ['1-2 s', '5-6 s']
fig, ax = plt.subplots(1, 1, figsize=(8, 2.5), layout='constrained')
for i, audio_range in enumerate(audio_ranges_s):
    ni = int(audio_range[0]*fs)
    nf = int(audio_range[1]*fs)
    audio_fft = np.fft.rfft(reed_y[ni:nf])
    audio_logmag = 20*np.log10(np.abs(audio_fft) + 1e-9)
    audio_logmag -= np.max(audio_logmag)
    freqs = np.linspace(0, fs/2, num=len(audio_fft))
    ax.semilogx(freqs, audio_logmag, color=fft_colors[i], label=fft_labels[i])
freqs = np.linspace(0, fs/2, num=len(ir_logmag))
ax.semilogx(freqs, ir_logmag, color='black', label='Impulse Response')
ax.set_xlabel('Frequency [Hz]')
ax.set_ylabel('Pressure Magnitude [dB]')
ax.set_xlim([20, 20e3])
ax.set_ylim([-100, 5])
ax.legend()
fig.savefig('./reed_demo_fft.png', dpi=800)

dft_size = 1024
hop_size = dft_size//2
audio_stft = stft(audio_out, dft_size, hop_size, np.hanning(dft_size))
plot_stft(audio_stft, hop_size, fs)

plt.show()


