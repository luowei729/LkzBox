//go:build cgo

package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"sync"
	"unsafe"

	"github.com/luowei729/lkzbox-core/libbox"
)

// capi 为 HarmonyOS 7 (OpenHarmony NAPI) 提供 C-ABI 共享库接口（go build -buildmode=c-shared）。
// ArkTS 侧 VpnExtensionAbility 通过 C++ NAPI 动态加载 liblkzbox.so 并调用下方导出函数。

var (
	globalMu  sync.Mutex
	globalSvc = libbox.NewService()
)

//export LkzBoxVersion
func LkzBoxVersion() *C.char {
	return C.CString(libbox.CoreVersion())
}

//export LkzBoxCheckConfig
func LkzBoxCheckConfig(configJSON *C.char) *C.char {
	if configJSON == nil {
		return C.CString("配置为空")
	}
	if err := libbox.CheckConfig(C.GoString(configJSON)); err != nil {
		return C.CString(err.Error())
	}
	return nil
}

//export LkzBoxStart
func LkzBoxStart(configJSON *C.char) *C.char {
	if configJSON == nil {
		return C.CString("配置为空")
	}
	globalMu.Lock()
	defer globalMu.Unlock()
	if err := globalSvc.Start(C.GoString(configJSON)); err != nil {
		return C.CString(err.Error())
	}
	return nil
}

//export LkzBoxStop
func LkzBoxStop() *C.char {
	globalMu.Lock()
	defer globalMu.Unlock()
	if err := globalSvc.Stop(); err != nil {
		return C.CString(err.Error())
	}
	return nil
}

//export LkzBoxIsRunning
func LkzBoxIsRunning() C.int {
	if globalSvc.IsRunning() {
		return 1
	}
	return 0
}

//export LkzBoxFreeString
func LkzBoxFreeString(ptr *C.char) {
	if ptr != nil {
		C.free(unsafe.Pointer(ptr))
	}
}

func main() {}
