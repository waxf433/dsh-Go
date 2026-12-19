#!/system/bin/sh
# 舒布 (DSH Go independent side build) KernelSU service.
MODDIR=${0%/*}
DATA=/data/adb/shubu
LOG=$DATA/service.log
mkdir -p "$DATA"
: > "$LOG"
exec >>"$LOG" 2>&1

echo "=== $(date) shubu service start"

# ColorOS can announce boot_completed before every binder service answers.
# The first module version called pm/role/settings in that window and every
# call failed with "Failed transaction".
i=0
ready=0
while [ $i -lt 300 ]; do
  if [ "$(getprop sys.boot_completed)" = "1" ] && pm path android >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 2
  i=$((i + 2))
done
if [ "$ready" != "1" ]; then
  echo "system services not ready"
  exit 1
fi

# Role, settings and non-exported service starts are unreliable until the
# unlocked user has credential storage. Wait for that once per boot.
u=0
unlocked=0
while [ $u -lt 1200 ]; do
  # /sdcard can already be stat-able (and ce_available set) while the phone is
  # still locked; package/activity transactions fail in that state. Require the
  # real unlocked state before touching roles and services.
  # Only user 0 counts. ColorOS keeps the cloned "MultiApp" user (997) in
  # RUNNING_UNLOCKED while user 0 is still on the lock screen; matching any
  # user let the script run role/activity calls too early and every call
  # failed with "Failed transaction".
  if dumpsys user 2>/dev/null | grep -A8 'UserInfo{0:' | grep -q 'State: RUNNING_UNLOCKED'; then
    unlocked=1
    break
  fi
  sleep 2
  u=$((u + 2))
done
if [ "$unlocked" != "1" ]; then
  echo "user not unlocked"
  exit 1
fi
sleep 3

# Local inference. The model stays on shared storage; the module only needs
# the runtime and its pid/log in /data/adb/shubu.
if [ -f "$DATA/server.pid" ]; then
  kill "$(cat "$DATA/server.pid")" 2>/dev/null
fi
pkill -f 'llama-server.*--port 8080' 2>/dev/null
pkill -f 'shubu-router' 2>/dev/null
pkill -f 'llama-server.*--port 18080' 2>/dev/null
rm -f "$DATA/server.pid"

MODEL4=""
MODEL8=""
s=0
while [ $s -lt 300 ]; do
  if [ -f /sdcard/Download/DSH-Go/models/qwen3-4b-instruct-2507-q4_k_m.gguf ] && \
      [ -f /sdcard/Download/DSH-Go/models/qwen3-8b-q4_k_m.gguf ]; then
    MODEL4=/sdcard/Download/DSH-Go/models/qwen3-4b-instruct-2507-q4_k_m.gguf
    MODEL8=/sdcard/Download/DSH-Go/models/qwen3-8b-q4_k_m.gguf
    break
  fi
  sleep 2
  s=$((s + 2))
done

MODEL=""
for candidate in \
  "$DATA/model.gguf" \
  /data/adb/pet/model.gguf \
  /sdcard/Download/DSH-Go/qwen3-1.7b-q4_k_m.gguf \
  /sdcard/Download/DSH-Go/pet-model.gguf; do
  if [ -f "$candidate" ]; then
    MODEL="$candidate"
    break
  fi
done

# /sdcard becomes available only after the user unlocks the phone.
if [ -z "$MODEL" ]; then
  s=0
  while [ $s -lt 300 ] && [ -z "$MODEL" ]; do
    sleep 2
    s=$((s + 2))
    for candidate in \
      /sdcard/Download/DSH-Go/qwen3-1.7b-q4_k_m.gguf \
      /sdcard/Download/DSH-Go/pet-model.gguf; do
      if [ -f "$candidate" ]; then MODEL="$candidate"; break; fi
    done
  done
fi

chmod 755 "$MODDIR/bin" "$MODDIR/bin/llama-server" "$MODDIR/bin/shubu-router" 2>/dev/null
chmod 644 "$MODDIR/bin/"*.so 2>/dev/null

if [ -n "$MODEL4" ] && [ -n "$MODEL8" ] && [ -x "$MODDIR/bin/shubu-router" ] && [ -x "$MODDIR/bin/llama-server" ]; then
  echo "starting model router: Qwen3-4B default, Qwen3-8B on demand"
  export LD_LIBRARY_PATH="$MODDIR/bin"
  cd "$MODDIR/bin" || true
  nohup ./shubu-router \
    --listen 127.0.0.1:8080 --backend 127.0.0.1:18080 \
    --llama "$MODDIR/bin/llama-server" \
    --models "qwen3-4b-instruct-2507=$MODEL4,qwen3-8b=$MODEL8" \
    --default qwen3-4b-instruct-2507 \
    --ctx-size 32768 --ctx-8b 24576 --threads 8 --reasoning off \
    >"$DATA/server.log" 2>&1 &
  echo $! > "$DATA/server.pid"
  sleep 1
  if [ -f "$DATA/server.pid" ]; then
    echo -1000 > "/proc/$(cat "$DATA/server.pid")/oom_score_adj" 2>/dev/null
  fi
elif [ -n "$MODEL" ] && [ -x "$MODDIR/bin/llama-server" ]; then
  echo "starting llama-server with $MODEL"
  export LD_LIBRARY_PATH="$MODDIR/bin"
  cd "$MODDIR/bin" || true
  nohup ./llama-server \
    --host 127.0.0.1 --port 8080 \
    -m "$MODEL" \
    --ctx-size 32768 --threads 8 --parallel 1 --reasoning off \
    >"$DATA/server.log" 2>&1 &
  echo $! > "$DATA/server.pid"
  sleep 1
  if [ -f "$DATA/server.pid" ]; then
    echo -1000 > "/proc/$(cat "$DATA/server.pid")/oom_score_adj" 2>/dev/null
  fi
else
  echo "no model or server binary found"
fi

# ColorOS can keep package/settings/activity binders in a failed-transaction
# state for a while after boot. The model above is already starting; wait for
# a cheap package/settings call before app grants, role and service commands.
w=0
while [ $w -lt 300 ]; do
  if pm list packages >/dev/null 2>&1 && settings get secure assistant >/dev/null 2>&1; then
    break
  fi
  sleep 2
  w=$((w + 2))
done

PACKAGE=io.github.ccch1mneyyy.dsh_app.test
ASSISTANT="$PACKAGE/io.github.ccch1mneyyy.dsh_app.companion.CompanionAssistantService"
VERSION=$(sed -n 's/^versionCode=//p' "$MODDIR/module.prop" 2>/dev/null | head -n1)
[ -n "$VERSION" ] || VERSION=200
STAMP="$DATA/app-installed-$VERSION"
DSH_DIR=/data/user/0/io.github.ccch1mneyyy.dsh_app.test/files/runtime/rootfs/root/.dsh
PROFILE_BACKUP=/sdcard/Download/DSH-Go/shubu-profile-backup.tgz

retry() {
  r=0
  while [ $r -lt 8 ]; do
    "$@" && return 0
    sleep 2
    r=$((r + 1))
  done
  return 1
}

restore_profile() {
  [ -f "$PROFILE_BACKUP" ] || return 0
  if [ ! -f "$DSH_DIR/profiles/web/package.json" ] || ! grep -q 'dsh-fish-soul' "$DSH_DIR/profiles/web/package.json" 2>/dev/null; then
    echo "restoring side profile (fish-soul) from backup"
    mkdir -p "$DSH_DIR"
    tar -xzf "$PROFILE_BACKUP" -C "$DSH_DIR" 2>/dev/null
  fi
  if [ ! -f "$DSH_DIR/profiles/web/cordis.patch.yml" ] || ! grep -q 'shubu-local' "$DSH_DIR/profiles/web/cordis.patch.yml" 2>/dev/null; then
    echo "restoring local model provider template"
    mkdir -p "$DSH_DIR/profiles/web"
    cp "$MODDIR/cordis.shubu.yml" "$DSH_DIR/profiles/web/cordis.patch.yml"
  fi
}

# Install or update the side-by-side app once for this module version. An
# in-place update keeps its own data; it never touches the official app or the
# old pet.
if ! pm path "$PACKAGE" >/dev/null 2>&1 || [ ! -f "$STAMP" ]; then
  echo "installing/updating $PACKAGE"
  cp "$MODDIR/apk/Shubu.apk" /data/local/tmp/Shubu.apk 2>/dev/null
  installed=0
  t=0
  while [ $t -lt 5 ]; do
    if pm install -r /data/local/tmp/Shubu.apk >>"$DATA/install.log" 2>&1; then
      installed=1
      break
    fi
    sleep 5
    t=$((t + 1))
  done
  if [ "$installed" = "1" ]; then touch "$STAMP"; fi
  sleep 3
fi

j=0
while [ $j -lt 30 ]; do
  if pm path "$PACKAGE" >/dev/null 2>&1; then break; fi
  sleep 2
  j=$((j + 2))
done

if pm path "$PACKAGE" >/dev/null 2>&1; then
  retry pm grant "$PACKAGE" android.permission.RECORD_AUDIO
  retry pm grant "$PACKAGE" android.permission.POST_NOTIFICATIONS
  retry appops set "$PACKAGE" SYSTEM_ALERT_WINDOW allow
  retry dumpsys deviceidle whitelist +"$PACKAGE"

  # Enable the side app's own accessibility service. The floating pet and the
  # accessibility phone control live in it; keep whatever other services the
  # person already enabled (only append when missing).
  A11Y="$PACKAGE/io.github.ccch1mneyyy.dsh_app.phone.a11y.PhoneA11yService"
  cur="$(settings get secure enabled_accessibility_services 2>/dev/null)"
  case ":$cur:" in
    *":$A11Y:"*) ;;
    *)
      if [ -z "$cur" ] || [ "$cur" = "null" ]; then
        settings put secure enabled_accessibility_services "$A11Y"
      else
        settings put secure enabled_accessibility_services "$cur:$A11Y"
      fi
      ;;
  esac
  settings put secure accessibility_enabled 1

  # 舒布 is the assistant. Removing the known previous holders does not touch
  # their data; it only changes the system role.
  cmd role remove-role-holder --user 0 android.app.role.ASSISTANT com.dsh.pet 2>/dev/null
  cmd role remove-role-holder --user 0 android.app.role.ASSISTANT io.github.ccch1mneyyy.dsh_app 2>/dev/null
  retry cmd role add-role-holder --user 0 android.app.role.ASSISTANT "$PACKAGE"
  retry settings put secure assistant "$ASSISTANT"
  retry settings put secure voice_interaction_service "$ASSISTANT"

  # 唤醒词只保留「舒布」和舒布里的自定义词；旧桌宠的唤醒服务不再监听。
  # Disabling the old wake component prevents its MainActivity from starting the
  # service again. Do not uninstall or clear its data.
  am stopservice --user 0 -n com.dsh.pet/com.dsh.pet.WakeWordService 2>/dev/null
  pm disable --user 0 com.dsh.pet/com.dsh.pet.WakeWordService >/dev/null 2>&1

  # Ask for the local engine and wake service; the final loop below makes sure
  # they really came up even if ColorOS was still answering with failures.
  restore_profile
  retry am start-foreground-service --user 0 -n "$PACKAGE/io.github.ccch1mneyyy.dsh_app.runtime.DshService"
  sleep 1
  retry am start-foreground-service --user 0 -n "$PACKAGE/io.github.ccch1mneyyy.dsh_app.wake.WakeWordService"
fi

# Early ColorOS binder transactions can fail for minutes after boot. Keep
# retrying the two foreground services until both are really present.
srv=0
while [ $srv -lt 300 ]; do
  if dumpsys activity services "$PACKAGE" 2>/dev/null | grep -q 'DshService' && \
      dumpsys activity services "$PACKAGE" 2>/dev/null | grep -q 'WakeWordService'; then
    break
  fi
  am start-foreground-service --user 0 -n "$PACKAGE/io.github.ccch1mneyyy.dsh_app.runtime.DshService" >/dev/null 2>&1
  sleep 1
  am start-foreground-service --user 0 -n "$PACKAGE/io.github.ccch1mneyyy.dsh_app.wake.WakeWordService" >/dev/null 2>&1
  sleep 2
  srv=$((srv + 2))
done

echo "=== done"
mkdir -p /sdcard/Download/DSH-Go 2>/dev/null
cp "$LOG" /sdcard/Download/DSH-Go/shubu-service.log 2>/dev/null
cp "$DATA/install.log" /sdcard/Download/DSH-Go/shubu-install.log 2>/dev/null
cp "$DATA/server.log" /sdcard/Download/DSH-Go/shubu-server.log 2>/dev/null
