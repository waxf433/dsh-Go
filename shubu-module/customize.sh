#!/system/bin/sh
MODDIR=${0%/*}
if ! command -v ui_print >/dev/null 2>&1; then
  ui_print() { echo "$1"; }
fi

ui_print "=============================="
ui_print " 舒布（DSH Go 独立版）"
ui_print "=============================="
ui_print "- 设置文件权限"

chmod 755 "$MODDIR/bin/llama-server" 2>/dev/null
if [ -d "$MODDIR/bin" ]; then
  chmod 755 "$MODDIR/bin"
  chmod 644 "$MODDIR/bin/"*.so 2>/dev/null
fi
for f in service.sh customize.sh uninstall.sh; do
  chmod 755 "$MODDIR/$f" 2>/dev/null
done
if [ -d "$MODDIR/apk" ]; then
  chmod 755 "$MODDIR/apk"
  chmod 644 "$MODDIR/apk/"*.apk 2>/dev/null
fi

ui_print "- 安装或更新单独包名的舒布（不会覆盖旧桌宠/DSH Go）"
ui_print "- 自动授予麦克风、通知、悬浮窗、电池白名单"
ui_print "- 设为默认数字助理"
ui_print "- 启动本机 llama-server 和离线唤醒"
ui_print "- 不清理任何旧应用数据或对话"
ui_print "- 重启生效"
