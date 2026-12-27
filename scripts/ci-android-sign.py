#!/usr/bin/env python3
"""
CI 辅助脚本：为 flutter create 生成的 android/app/build.gradle.kts 注入持久化 Release Keystore 签名配置，
以及可选的 libs/libbox.aar 依赖，避免在 YAML 中写内嵌 heredoc 引发缩进语法错误。
"""
import os
import sys

gradle_kts = "android/app/build.gradle.kts"
if not os.path.exists(gradle_kts):
    print("WARN: android/app/build.gradle.kts not found, skipping")
    sys.exit(0)

txt = open(gradle_kts, "r", encoding="utf-8").read()

# 1. 注入 libbox.aar 依赖
if os.path.exists("android/app/libs/libbox.aar") and "libbox.aar" not in txt:
    txt += '\ndependencies {\n    implementation(files("libs/libbox.aar"))\n}\n'

# 2. 注入持久化 Release Keystore 签名（用于覆盖安装老版本）
if os.path.exists("android/app/lkzbox-release.jks") and 'create("release")' not in txt:
    signing_block = '''
    signingConfigs {
        create("release") {
            storeFile = file("lkzbox-release.jks")
            storePassword = System.getenv("ANDROID_KEYSTORE_PASS")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
            keyPassword = System.getenv("ANDROID_KEY_PASS")
        }
    }
'''
    txt = txt.replace("buildTypes {", signing_block + "\n    buildTypes {", 1)
    txt = txt.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = signingConfigs.getByName("release")',
    )

open(gradle_kts, "w", encoding="utf-8").write(txt)
print("Successfully patched", gradle_kts)
