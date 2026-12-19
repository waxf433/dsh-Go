# 舒布 KernelSU 模块源码

这是桌宠模块的脚本、配置、路由/llama-server 二进制和构建脚本。侧载 APK 不放进 git（体积大）；
构建前把最新 release 的 `shubu-side-arm64.apk` 放到 `apk/Shubu.apk`，然后执行：

```
python3 build_module.py
```

生成的模块 zip 在仓库上一级目录，文件名带 `module.prop` 里的版本号。
`service.sh` 会在开机时按 `module.prop` 的 versionCode 覆盖安装内置 APK，并恢复 fish-soul profile 与
本机 Qwen provider 模板（含 Authorization 占位头）。
