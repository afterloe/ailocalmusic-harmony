#include <napi/native_api.h>

#include <array>
#include <cstdint>
#include <memory>
#include <mutex>

#include "native_player.h"

namespace {
/** 支持�?备两路播放管线：主路播放中提前预加载下一首，切歌时交叉淡化实现无缝衔�?*/
constexpr int MAX_PLAYERS = 2;
std::array<std::unique_ptr<NativePlayer>, MAX_PLAYERS> g_players;
napi_threadsafe_function g_eventFunction = nullptr;
std::mutex g_eventMutex;

struct EventPayload {
    int handle;
    int event;
    int64_t value;
};

void CallJs(napi_env env, napi_value jsCallback, void *context, void *data) {
    (void)context;
    if (env == nullptr || jsCallback == nullptr || data == nullptr) {
        return;
    }
    auto *payload = static_cast<EventPayload *>(data);
    napi_value args[3];
    napi_create_int32(env, payload->handle, &args[0]);
    napi_create_int32(env, payload->event, &args[1]);
    napi_create_double(env, static_cast<double>(payload->value), &args[2]);
    napi_value undefined = nullptr;
    napi_get_undefined(env, &undefined);
    napi_call_function(env, undefined, jsCallback, 3, args, nullptr);
    delete payload;
}

void OnPlayerEvent(int handle, int event, int64_t value) {
    std::lock_guard<std::mutex> lock(g_eventMutex);
    if (g_eventFunction == nullptr) {
        return;
    }
    auto *payload = new EventPayload{handle, event, value};
    if (napi_call_threadsafe_function(g_eventFunction, payload, napi_tsfn_nonblocking) != napi_ok) {
        delete payload;
    }
}

NativePlayer *EnsurePlayer(int32_t handle) {
    if (handle < 0 || handle >= MAX_PLAYERS) {
        return nullptr;
    }
    if (g_players[handle] == nullptr) {
        auto player = std::make_unique<NativePlayer>();
        player->SetEventCallback([handle](int event, int64_t value) {
            OnPlayerEvent(handle, event, value);
        });
        g_players[handle] = std::move(player);
    }
    return g_players[handle].get();
}

int32_t ReadHandle(napi_env env, size_t argc, napi_value *args) {
    if (argc < 1) {
        return 0;
    }
    int32_t handle = 0;
    if (napi_get_value_int32(env, args[0], &handle) != napi_ok) {
        return 0;
    }
    return handle;
}

napi_value Create(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t handle = 0;
    if (argc >= 1) {
        napi_get_value_int32(env, args[0], &handle);
    }
    if (handle < 0 || handle >= MAX_PLAYERS) {
        handle = 0;
    }
    EnsurePlayer(handle);
    napi_value result;
    napi_create_int32(env, handle, &result);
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
    return nullptr;
}

napi_value SetSource(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    const int32_t handle = ReadHandle(env, argc, args);
    int32_t fd = -1;
    double size = 0.0;
    if (argc >= 2) {
        napi_get_value_int32(env, args[1], &fd);
    }
    if (argc >= 3) {
        napi_get_value_double(env, args[2], &size);
    }
    NativePlayer *player = EnsurePlayer(handle);
    const int result = player == nullptr ? -1 : player->SetSource(fd, 0, static_cast<int64_t>(size));
    napi_value output;
    napi_create_int32(env, result, &output);
    return output;
}

napi_value Prepare(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    const int32_t handle = ReadHandle(env, argc, args);
    bool autoPlay = true;
    if (argc >= 2) {
        napi_get_value_bool(env, args[1], &autoPlay);
    }
    NativePlayer *player = EnsurePlayer(handle);
    napi_value output;
    napi_create_int32(env, player == nullptr ? -1 : player->Prepare(autoPlay), &output);
    return output;
}

napi_value Play(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_int32(env, player == nullptr ? -1 : player->Play(), &output);
    return output;
}

napi_value Pause(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_int32(env, player == nullptr ? -1 : player->Pause(), &output);
    return output;
}

napi_value Stop(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_int32(env, player == nullptr ? -1 : player->Stop(), &output);
    return output;
}

napi_value Release(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_int32(env, player == nullptr ? -1 : player->Release(), &output);
    return output;
}

napi_value Seek(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    const int32_t handle = ReadHandle(env, argc, args);
    double position = 0.0;
    if (argc >= 2) {
        napi_get_value_double(env, args[1], &position);
    }
    NativePlayer *player = EnsurePlayer(handle);
    napi_value output;
    napi_create_int32(env, player == nullptr ? -1 : player->Seek(static_cast<int64_t>(position)),
                      &output);
    return output;
}

napi_value SetVolume(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    const int32_t handle = ReadHandle(env, argc, args);
    double volume = 1.0;
    if (argc >= 2) {
        napi_get_value_double(env, args[1], &volume);
    }
    NativePlayer *player = EnsurePlayer(handle);
    if (player != nullptr) {
        player->SetVolume(static_cast<float>(volume));
    }
    return nullptr;
}

napi_value StartFade(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    const int32_t handle = ReadHandle(env, argc, args);
    double target = 1.0;
    int32_t duration = 0;
    if (argc >= 2) {
        napi_get_value_double(env, args[1], &target);
    }
    if (argc >= 3) {
        napi_get_value_int32(env, args[2], &duration);
    }
    NativePlayer *player = EnsurePlayer(handle);
    if (player != nullptr) {
        player->StartFade(static_cast<float>(target), duration);
    }
    return nullptr;
}

napi_value CancelFade(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    if (player != nullptr) {
        player->CancelFade();
    }
    return nullptr;
}

napi_value SetEffect(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    const int32_t handle = ReadHandle(env, argc, args);
    int32_t mode = 0;
    if (argc >= 2) {
        napi_get_value_int32(env, args[1], &mode);
    }
    NativePlayer *player = EnsurePlayer(handle);
    if (player != nullptr) {
        player->SetEffect(mode);
    }
    return nullptr;
}

napi_value GetPosition(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_double(env, player == nullptr ? 0.0 : static_cast<double>(player->GetPosition()),
                       &output);
    return output;
}

napi_value GetDuration(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_double(env, player == nullptr ? 0.0 : static_cast<double>(player->GetDuration()),
                       &output);
    return output;
}

napi_value GetBufferLevel(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_double(env,
                       player == nullptr ? 0.0 : static_cast<double>(player->GetBufferLevel()),
                       &output);
    return output;
}

napi_value GetUnderrunCount(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    napi_create_double(env,
                       player == nullptr ? 0.0 : static_cast<double>(player->GetUnderrunCount()),
                       &output);
    return output;
}

napi_value CheckCompleted(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    NativePlayer *player = EnsurePlayer(ReadHandle(env, argc, args));
    napi_value output;
    // 读取并清除「已完成」挂起标志：仅由 JS 侧轮询消费，避免音频线程做跨线程事件分发
    napi_get_boolean(env, player != nullptr && player->ConsumeCompletedPending(), &output);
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
        {"getBufferLevel", nullptr, GetBufferLevel, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getUnderrunCount", nullptr, GetUnderrunCount, nullptr, nullptr, nullptr, napi_default,
         nullptr},
        {"checkCompleted", nullptr, CheckCompleted, nullptr, nullptr, nullptr, napi_default,
         nullptr},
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
