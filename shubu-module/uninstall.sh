#!/system/bin/sh
# Stop only what this module starts. Keep the app, its conversations and
# the model/cache on the phone.
DATA=/data/adb/shubu
if [ -f "$DATA/server.pid" ]; then
  kill "$(cat "$DATA/server.pid")" 2>/dev/null
fi
pkill -f 'llama-server.*--port 8080' 2>/dev/null
rm -f "$DATA/server.pid"
