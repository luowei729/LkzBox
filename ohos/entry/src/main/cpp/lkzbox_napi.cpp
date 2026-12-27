#include <napi/native_api.h>
#include <dlfcn.h>
#include <string>

// HarmonyOS 7 (OpenHarmony NAPI) 桥接层：
// 动态加载由 core-go/capi 编译生成的 liblkzbox.so，向 ArkTS 暴露 startCore / stopCore / version。

typedef char* (*FnVersion)();
typedef char* (*FnStart)(const char*);
typedef char* (*FnStop)();
typedef void (*FnFreeString)(char*);

static void* g_handle = nullptr;

static void* EnsureCoreLoaded() {
  if (g_handle == nullptr) {
    g_handle = dlopen("liblkzbox.so", RTLD_NOW);
  }
  return g_handle;
}

static napi_value StartCore(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1];
  napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

  size_t len = 0;
  napi_get_value_string_utf8(env, args[0], nullptr, 0, &len);
  std::string cfg(len, '\0');
  napi_get_value_string_utf8(env, args[0], cfg.data(), len + 1, &len);

  void* handle = EnsureCoreLoaded();
  std::string errOut;
  if (handle == nullptr) {
    errOut = "无法加载 liblkzbox.so";
  } else {
    auto fnStart = reinterpret_cast<FnStart>(dlsym(handle, "LkzBoxStart"));
    auto fnFree = reinterpret_cast<FnFreeString>(dlsym(handle, "LkzBoxFreeString"));
    if (fnStart != nullptr) {
      char* err = fnStart(cfg.c_str());
      if (err != nullptr) {
        errOut = err;
        if (fnFree != nullptr) fnFree(err);
      }
    }
  }

  napi_value result;
  napi_create_string_utf8(env, errOut.c_str(), errOut.size(), &result);
  return result;
}

static napi_value StopCore(napi_env env, napi_callback_info info) {
  void* handle = EnsureCoreLoaded();
  if (handle != nullptr) {
    auto fnStop = reinterpret_cast<FnStop>(dlsym(handle, "LkzBoxStop"));
    auto fnFree = reinterpret_cast<FnFreeString>(dlsym(handle, "LkzBoxFreeString"));
    if (fnStop != nullptr) {
      char* err = fnStop();
      if (err != nullptr && fnFree != nullptr) fnFree(err);
    }
  }
  napi_value undef;
  napi_get_undefined(env, &undef);
  return undef;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      {"startCore", nullptr, StartCore, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"stopCore", nullptr, StopCore, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}
EXTERN_C_END

static napi_module lkzboxModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "lkzbox_napi",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterLkzBoxModule(void) {
  napi_module_register(&lkzboxModule);
}
