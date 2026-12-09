juce_add_plugin(Aerophone
    PRODUCT_NAME "Aerophone"
    PLUGIN_MANUFACTURER_CODE Fdtd   # 4 chars, at least one upper-case
    PLUGIN_CODE Aer1                # 4 chars, exactly one upper-case
    FORMATS AU VST3 Standalone
    IS_SYNTH TRUE
    NEEDS_MIDI_INPUT TRUE)

target_sources(Aerophone PRIVATE
    AerophoneProcessor.cpp
    AerophoneEditor.cpp
    HarmonicOscillator.cpp
    DampedWave.cpp
    AerophoneSolver.cpp)
target_compile_features(Aerophone PRIVATE cxx_std_17)

target_compile_definitions(Aerophone PUBLIC
    JUCE_WEB_BROWSER=0
    JUCE_USE_CURL=0
    JUCE_VST3_CAN_REPLACE_VST2=0)

target_link_libraries(Aerophone
    PRIVATE juce::juce_audio_utils
            Eigen3::Eigen
    PUBLIC  juce::juce_recommended_config_flags
            juce::juce_recommended_warning_flags)
