#include <jni.h>
#include <fluidsynth.h>
#include <android/log.h>
#include <unistd.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <mutex>
#include <string>

// Global FluidSynth synthesizer instance
fluid_synth_t* synth = NULL;
std::map<int, int> soundfonts;
fluid_audio_driver_t* driver = NULL;
fluid_settings_t* settings = NULL;
bool isInitialized = false;
std::mutex engineMutex;

struct ActiveNote {
    int channel;
    int key;
    int internalChannel;
};

std::map<int, ActiveNote> activeNotes;
int nextNoteId = 1;

static constexpr int kPublicMidiChannels = 16;
static constexpr int kInternalMidiChannels = 256;

static void throw_java_exception(JNIEnv* env, const char* className, const char* message) {
    jclass exceptionClass = env->FindClass(className);
    if (exceptionClass != nullptr) {
        env->ThrowNew(exceptionClass, message);
        env->DeleteLocalRef(exceptionClass);
    }
}

static bool ensure_synth(JNIEnv* env) {
    if (isInitialized && synth != nullptr) {
        return true;
    }
    throw_java_exception(env, "java/lang/IllegalStateException", "FluidSynth is not initialized");
    return false;
}

static bool validate_channel(JNIEnv* env, int channel) {
    if (channel >= 0 && channel < 16) {
        return true;
    }
    throw_java_exception(env, "java/lang/IllegalArgumentException", "MIDI channel must be between 0 and 15");
    return false;
}

static bool validate_midi_value(JNIEnv* env, int value, const char* message) {
    if (value >= 0 && value <= 127) {
        return true;
    }
    throw_java_exception(env, "java/lang/IllegalArgumentException", message);
    return false;
}

extern "C" JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM* vm, void* reserved) {
    __android_log_print(ANDROID_LOG_INFO, "FlutterMidiProNative", "JNI_OnLoad native-lib loaded");
    return JNI_VERSION_1_6;
}

static void log_memory(const char* label) {
    long rssKb = -1;
    long vmSizeKb = -1;
    FILE* status = fopen("/proc/self/status", "r");
    if (status != nullptr) {
        char line[256];
        while (fgets(line, sizeof(line), status) != nullptr) {
            if (strncmp(line, "VmRSS:", 6) == 0) {
                rssKb = strtol(line + 6, nullptr, 10);
            } else if (strncmp(line, "VmSize:", 7) == 0) {
                vmSizeKb = strtol(line + 7, nullptr, 10);
            }
        }
        fclose(status);
    }
    __android_log_print(
        ANDROID_LOG_INFO,
        "FlutterMidiProNative",
        "memory [%s]: VmRSS=%ldKB VmSize=%ldKB soundfonts=%zu initialized=%d",
        label,
        rssKb,
        vmSizeKb,
        soundfonts.size(),
        isInitialized ? 1 : 0
    );
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_nativePing(JNIEnv* env, jclass clazz) {
    __android_log_print(ANDROID_LOG_INFO, "FlutterMidiProNative", "nativePing");
    return env->NewStringUTF("native pong");
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_fluidsynthInit(JNIEnv* env,jclass clazz) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    __android_log_print(ANDROID_LOG_INFO, "FlutterMidiProNative", "fluidsynthInit");
    log_memory("before fluidsynthInit");
    if (isInitialized) {
        return;
    }
    settings = new_fluid_settings();
    if (settings == nullptr) {
        throw_java_exception(env, "java/lang/IllegalStateException", "Unable to create FluidSynth settings");
        return;
    }
    // Keep the public 16 MIDI channels intact and reserve the remaining
    // channels for note IDs. Each note ID gets its own channel so identical
    // pitches can be released independently.
    fluid_settings_setint(settings, "synth.midi-channels", kInternalMidiChannels);
    fluid_settings_setint(settings, "synth.dynamic-sample-loading", 1);
    synth = new_fluid_synth(settings);
    if (synth == nullptr) {
        delete_fluid_settings(settings);
        settings = nullptr;
        throw_java_exception(env, "java/lang/IllegalStateException", "Unable to create FluidSynth synthesizer");
        return;
    }
    driver = new_fluid_audio_driver(settings, synth);
    if (driver == nullptr) {
        delete_fluid_synth(synth);
        delete_fluid_settings(settings);
        synth = nullptr;
        settings = nullptr;
        throw_java_exception(env, "java/lang/IllegalStateException", "Unable to create FluidSynth audio driver");
        return;
    }
    isInitialized = true;
    log_memory("after fluidsynthInit");
}

extern "C" JNIEXPORT int JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_loadSoundfont(JNIEnv* env, jclass clazz, jstring path, jboolean resetPresets) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    if (!ensure_synth(env) || path == nullptr) {
        return -1;
    }
    const char *nativePath = env->GetStringUTFChars(path, nullptr);
    if (nativePath == nullptr) {
        return -1;
    }
    __android_log_print(ANDROID_LOG_INFO, "FlutterMidiProNative", "loadSoundfont path=%s resetPresets=%d", nativePath, resetPresets ? 1 : 0);
    log_memory("before fluid_synth_sfload");
    int sfId = fluid_synth_sfload(synth, nativePath, resetPresets);
    log_memory("after fluid_synth_sfload");
    env->ReleaseStringUTFChars(path, nativePath);
    if (sfId != -1) {
        soundfonts[sfId] = sfId;
    }
    log_memory("after loadSoundfont map update");
    return sfId;
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_selectInstrument(JNIEnv* env, jclass clazz, jint sfId, jint channel, jint bank, jint program) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    if (!ensure_synth(env) || !validate_channel(env, channel) ||
        !validate_midi_value(env, program, "MIDI program must be between 0 and 127")) {
        return;
    }
    if (bank < 0 || bank > 16383) {
        throw_java_exception(env, "java/lang/IllegalArgumentException", "MIDI bank must be between 0 and 16383");
        return;
    }
    const auto soundfont = soundfonts.find(sfId);
    if (soundfont == soundfonts.end()) {
        throw_java_exception(env, "java/lang/IllegalArgumentException", "Unknown SoundFont ID");
        return;
    }
    __android_log_print(ANDROID_LOG_INFO, "FlutterMidiProNative", "selectInstrument sfId=%d channel=%d bank=%d program=%d", sfId, channel, bank, program);
    log_memory("before fluid_synth_program_select");
    if (fluid_synth_program_select(synth, channel, soundfont->second, bank, program) != FLUID_OK) {
        throw_java_exception(env, "java/lang/IllegalStateException", "Unable to select FluidSynth program");
        return;
    }
    log_memory("after fluid_synth_program_select");
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_playNote(JNIEnv* env, jclass clazz, jint channel, jint key, jint velocity) {
    // Keep the original API as a compatibility alias. Its returned note ID is
    // intentionally ignored by the old method-channel contract.
    const std::lock_guard<std::mutex> lock(engineMutex);
    if (!ensure_synth(env) || !validate_channel(env, channel) ||
        !validate_midi_value(env, key, "MIDI key must be between 0 and 127") ||
        !validate_midi_value(env, velocity, "MIDI velocity must be between 0 and 127")) {
        return;
    }
    // Use the note-ID routing internally while retaining the void JNI signature.

    int internalChannel = -1;
    for (int candidate = kPublicMidiChannels; candidate < kInternalMidiChannels; ++candidate) {
        bool used = false;
        for (const auto& entry : activeNotes) {
            if (entry.second.internalChannel == candidate) {
                used = true;
                break;
            }
        }
        if (!used) {
            internalChannel = candidate;
            break;
        }
    }
    if (internalChannel < 0) {
        throw_java_exception(env, "java/lang/IllegalStateException", "No internal MIDI channel is available");
        return;
    }
    int sfontId = 0;
    int bank = 0;
    int program = 0;
    if (fluid_synth_get_program(synth, channel, &sfontId, &bank, &program) != FLUID_OK ||
        fluid_synth_program_select(synth, internalChannel, sfontId, bank, program) != FLUID_OK ||
        fluid_synth_noteon(synth, internalChannel, key, velocity) != FLUID_OK) {
        throw_java_exception(env, "java/lang/IllegalStateException", "Unable to start FluidSynth note");
        return;
    }
    int noteId = nextNoteId++;
    if (nextNoteId <= 0) {
        nextNoteId = 1;
    }
    while (activeNotes.find(noteId) != activeNotes.end()) {
        noteId = nextNoteId++;
        if (nextNoteId <= 0) {
            nextNoteId = 1;
        }
    }
    activeNotes[noteId] = {channel, key, internalChannel};
}

extern "C" JNIEXPORT jint JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_startNote(JNIEnv* env, jclass clazz, jint channel, jint key, jint velocity) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    if (!ensure_synth(env) || !validate_channel(env, channel) ||
        !validate_midi_value(env, key, "MIDI key must be between 0 and 127") ||
        !validate_midi_value(env, velocity, "MIDI velocity must be between 0 and 127")) {
        return -1;
    }
    int internalChannel = -1;
    for (int candidate = kPublicMidiChannels; candidate < kInternalMidiChannels; ++candidate) {
        bool used = false;
        for (const auto& entry : activeNotes) {
            if (entry.second.internalChannel == candidate) {
                used = true;
                break;
            }
        }
        if (!used) {
            internalChannel = candidate;
            break;
        }
    }
    if (internalChannel < 0) {
        throw_java_exception(env, "java/lang/IllegalStateException", "No internal MIDI channel is available");
        return -1;
    }
    int sfontId = 0;
    int bank = 0;
    int program = 0;
    if (fluid_synth_get_program(synth, channel, &sfontId, &bank, &program) != FLUID_OK ||
        fluid_synth_program_select(synth, internalChannel, sfontId, bank, program) != FLUID_OK ||
        fluid_synth_noteon(synth, internalChannel, key, velocity) != FLUID_OK) {
        throw_java_exception(env, "java/lang/IllegalStateException", "Unable to start FluidSynth note");
        return -1;
    }
    int noteId = nextNoteId++;
    if (nextNoteId <= 0) {
        nextNoteId = 1;
    }
    while (activeNotes.find(noteId) != activeNotes.end()) {
        noteId = nextNoteId++;
        if (nextNoteId <= 0) {
            nextNoteId = 1;
        }
    }
    activeNotes[noteId] = {channel, key, internalChannel};
    return noteId;
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_stopNote(JNIEnv* env, jclass clazz, jint channel, jint key) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    if (!ensure_synth(env) || !validate_channel(env, channel) ||
        !validate_midi_value(env, key, "MIDI key must be between 0 and 127")) {
        return;
    }
    // Stop every note-ID instance matching this public channel and key.
    for (auto it = activeNotes.begin(); it != activeNotes.end();) {
        if (it->second.channel == channel && it->second.key == key) {
            fluid_synth_noteoff(synth, it->second.internalChannel, key);
            it = activeNotes.erase(it);
        } else {
            ++it;
        }
    }
    // Also preserve the old behavior for notes created by older/native users.
    fluid_synth_noteoff(synth, channel, key);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_stopNoteById(JNIEnv* env, jclass clazz, jint noteId) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    if (!ensure_synth(env)) {
        return;
    }
    const auto note = activeNotes.find(noteId);
    if (note == activeNotes.end()) {
        // Stopping an already stopped ID is intentionally idempotent.
        return;
    }
    fluid_synth_noteoff(synth, note->second.internalChannel, note->second.key);
    activeNotes.erase(note);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_unloadSoundfont(JNIEnv* env, jclass clazz, jint sfId, jboolean resetPresets) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    if (!ensure_synth(env)) {
        return;
    }
    const auto soundfont = soundfonts.find(sfId);
    if (soundfont == soundfonts.end()) {
        throw_java_exception(env, "java/lang/IllegalArgumentException", "Unknown SoundFont ID");
        return;
    }
    log_memory("before fluid_synth_sfunload");
    if (fluid_synth_sfunload(synth, soundfont->second, resetPresets) != FLUID_OK) {
        throw_java_exception(env, "java/lang/IllegalStateException", "Unable to unload FluidSynth SoundFont");
        return;
    }
    soundfonts.erase(sfId);
    log_memory("after fluid_synth_sfunload");
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_dispose(JNIEnv* env, jclass clazz) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    log_memory("before dispose");
    if (driver != nullptr) {
        delete_fluid_audio_driver(driver);
    }
    if (synth != nullptr) {
        delete_fluid_synth(synth);
    }
    if (settings != nullptr) {
        delete_fluid_settings(settings);
    }
    synth = NULL;
    driver = NULL;
    settings = NULL;
    soundfonts.clear();
    activeNotes.clear();
    nextNoteId = 1;
    isInitialized = false;
    log_memory("after dispose");
}

extern "C" JNIEXPORT jobject JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_listBanksAndPrograms(JNIEnv* env, jclass clazz, jint sfId) {
    const std::lock_guard<std::mutex> lock(engineMutex);
    log_memory("before listBanksAndPrograms");
    if (!ensure_synth(env)) {
        return NULL;
    }
    fluid_sfont_t* sfont = fluid_synth_get_sfont_by_id(synth, sfId);
    if (!sfont) {
        return NULL;
    }

    std::map<int, std::map<int, std::string>> bankProgramMap;
    fluid_preset_t* preset = NULL;
    fluid_sfont_iteration_start(sfont);
    while ((preset = fluid_sfont_iteration_next(sfont)) != NULL) {
        int bankNum = fluid_preset_get_banknum(preset);
        int programNum = fluid_preset_get_num(preset);
        std::string programName = fluid_preset_get_name(preset);
        bankProgramMap[bankNum][programNum] = programName;
    }

    jclass mapClass = env->FindClass("java/util/HashMap");
    jmethodID mapConstructor = env->GetMethodID(mapClass, "<init>", "()V");
    jmethodID mapPut = env->GetMethodID(mapClass, "put", "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;");
    jclass integerClass = env->FindClass("java/lang/Integer");
    jmethodID integerConstructor = env->GetMethodID(integerClass, "<init>", "(I)V");

    jobject outerMap = env->NewObject(mapClass, mapConstructor);

    for (const auto& bankEntry : bankProgramMap) {
        jobject innerMap = env->NewObject(mapClass, mapConstructor);
        for (const auto& programEntry : bankEntry.second) {
            jint programNum = programEntry.first;
            jstring programName = env->NewStringUTF(programEntry.second.c_str());
            jobject programKey = env->NewObject(integerClass, integerConstructor, programNum);
            env->CallObjectMethod(innerMap, mapPut, programKey, programName);
            env->DeleteLocalRef(programKey);
            env->DeleteLocalRef(programName);
        }
        jobject bankKey = env->NewObject(integerClass, integerConstructor, bankEntry.first);
        env->CallObjectMethod(outerMap, mapPut, bankKey, innerMap);
        env->DeleteLocalRef(bankKey);
        env->DeleteLocalRef(innerMap);
    }

    env->DeleteLocalRef(integerClass);
    env->DeleteLocalRef(mapClass);

    log_memory("after listBanksAndPrograms");
    return outerMap;
}
