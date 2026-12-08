#include <napi/native_api.h>

#include <cstdint>
#include <memory>
#include <mutex>

#include "native_player.h"

namespace {
std::unique_ptr<NativePlayer> g_player;
napi_threadsafe_function g_eventFunction = nullptr;
std::mutex g_eventMutex;

struct EventPayload {
    int event;
    int64_t value;
};

void CallJs(napi_env env, napi_value jsCallback, void *context, void *data) {
    (void)context;
    if (env == nullptr || jsCallback == nullptr || data == nullptr) {
        return;
    }
    auto *payload = static_cast<EventPayload *>(data);
    napi_value args[2];
    napi_create_int32(env, payload->event, &args[0]);
    napi_create_double(env, static_cast<double>(payload->value), &args[1]);
    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    napi_call_function(env, undefined, jsCallback, 2, args, nullptr);
    delete payload;
}

void OnPlayerEvent(int event, int64_t value) {
    std::lock_guard<std::mutex> lock(g_eventMutex);
    if (g_eventFunction == nullptr) {
        return;
    }
    auto *payload = new EventPayload{event, value};
    if (napi_call_threadsafe_function(g_eventFunction, payload, napi_tsfn_nonblocking) != napi_ok) {
        delete payload;
    }
}

NativePlayer *EnsurePlayer() {
    if (g_player == nullptr) {
        g_player = std::make_unique<NativePlayer>();
        g_player->SetEventCallback(OnPlayerEvent);
    }
    return g_player.get();
}

napi_value Create(napi_env env, napi_callback_info info) {
    (void)info;
    EnsurePlayer();
    napi_value result;
    napi_create_int32(env, 0, &result);
    return result;
}

napi_value SetCallback(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 1) {
        return nullptr;
    }
    napi_valuetype type = napi_undefined;
    napi_typeof(env, args[0], &type);
    if (type != napi_function) {
        return nullptr;
    }
    std::lock_guard<std::mutex> lock(g_eventMutex);
    if (g_eventFunction != nullptr) {
        napi_release_threadsafe_function(g_eventFunction, napi_tsfn_release);
        g_eventFunction = nullptr;
    }
    napi_value name;
    napi_create_string_utf8(env, "NativePlayerEvent", NAPI_AUTO_LENGTH, &name);
    napi_create_threadsafe_function(env, args[0], nullptr, name, 0, 1, nullptr, nullptr, nullptr,
                                    CallJs, &g_eventFunction);
    EnsurePlayer()->SetEventCallback(OnPlayerEvent);
    return nullptr;
}

napi_value SetSource(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t fd = -1;
    double size = 0.0;
    if (argc >= 1) {
        napi_get_value_int32(env, args[0], &fd);
    }
    if (argc >= 2) {
        napi_get_value_double(env, args[1], &size);
    }
    const int result = EnsurePlayer()->SetSource(fd, 0, static_cast<int64_t>(size));
    napi_value output;
    napi_create_int32(env, result, &output);
    return output;
}

napi_value Prepare(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool autoPlay = true;
    if (argc >= 1) {
        napi_get_value_bool(env, args[0], &autoPlay);
    }
    napi_value output;
    napi_create_int32(env, EnsurePlayer()->Prepare(autoPlay), &output);
    return output;
}

napi_value Play(napi_env env, napi_callback_info info) {
    (void)info;
    napi_value output;
    napi_create_int32(env, EnsurePlayer()->Play(), &output);
    return output;
}

napi_value Pause(napi_env env, napi_callback_info info) {
    (void)info;
    napi_value output;
    napi_create_int32(env, EnsurePlayer()->Pause(), &output);
    return output;
}

napi_value Stop(napi_env env, napi_callback_info info) {
    (void)info;
    napi_value output;
    napi_create_int32(env, EnsurePlayer()->Stop(), &output);
    return output;
}

napi_value Release(napi_env env, napi_callback_info info) {
    (void)info;
    napi_value output;
    napi_create_int32(env, EnsurePlayer()->Release(), &output);
    return output;
}

napi_value Seek(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    double position = 0.0;
    if (argc >= 1) {
        napi_get_value_double(env, args[0], &position);
    }
    napi_value output;
    napi_create_int32(env, EnsurePlayer()->Seek(static_cast<int64_t>(position)), &output);
    return output;
}

napi_value SetVolume(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    double volume = 1.0;
    if (argc >= 1) {
        napi_get_value_double(env, args[0], &volume);
    }
    EnsurePlayer()->SetVolume(static_cast<float>(volume));
    return nullptr;
}

napi_value StartFade(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    double target = 1.0;
    int32_t duration = 0;
    if (argc >= 1) {
        napi_get_value_double(env, args[0], &target);
    }
    if (argc >= 2) {
        napi_get_value_int32(env, args[1], &duration);
    }
    EnsurePlayer()->StartFade(static_cast<float>(target), duration);
    return nullptr;
}

napi_value CancelFade(napi_env env, napi_callback_info info) {
    (void)env;
    (void)info;
    EnsurePlayer()->CancelFade();
    return nullptr;
}

napi_value SetEffect(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t mode = 0;
    if (argc >= 1) {
        napi_get_value_int32(env, args[0], &mode);
    }
    EnsurePlayer()->SetEffect(mode);
    return nullptr;
}

napi_value GetPosition(napi_env env, napi_callback_info info) {
    (void)info;
    napi_value output;
    napi_create_double(env, static_cast<double>(EnsurePlayer()->GetPosition()), &output);
    return output;
}

napi_value GetDuration(napi_env env, napi_callback_info info) {
    (void)info;
    napi_value output;
    napi_create_double(env, static_cast<double>(EnsurePlayer()->GetDuration()), &output);
    return output;
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor properties[] = {
        {"create", nullptr, Create, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setCallback", nullptr, SetCallback, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setSource", nullptr, SetSource, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"prepare", nullptr, Prepare, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"play", nullptr, Play, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"pause", nullptr, Pause, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stop", nullptr, Stop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"release", nullptr, Release, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"seek", nullptr, Seek, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setVolume", nullptr, SetVolume, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"startFade", nullptr, StartFade, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"cancelFade", nullptr, CancelFade, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setEffect", nullptr, SetEffect, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getPosition", nullptr, GetPosition, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getDuration", nullptr, GetDuration, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties);
    return exports;
}
}

static napi_module nativePlayerModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterNativePlayerModule() {
    napi_module_register(&nativePlayerModule);
}
