#!/usr/bin/env bash
# Builds a fake Microsoft Edge User Data folder with a few profiles and points
# ProfileSmith at it, so the landing page screenshots can be taken (and the
# app tried) without touching your real Edge profiles.
#
#   ./scripts/screenshot-demo.sh setup     # build the demo folder and point the app at it
#   ./scripts/screenshot-demo.sh restore   # point the app back at your real Edge folder
#   ./scripts/screenshot-demo.sh clean     # restore, then delete the demo folder
#
# APP=build/ProfileSmith.app ./scripts/screenshot-demo.sh setup  runs a local build instead.
set -euo pipefail

DEMO_DIR="${DEMO_DIR:-$HOME/ProfileSmithDemo}"
USER_DATA="$DEMO_DIR/Microsoft Edge"
DOMAIN="io.github.dommangetnicolas.ProfileSmith"
APP="${APP:-/Applications/ProfileSmith.app}"

say() { printf '\033[1;34m›\033[0m %s\n' "$*"; }

quit_app() {
  osascript -e "tell application id \"$DOMAIN\" to quit" >/dev/null 2>&1 || true
  pkill -x ProfileSmith 2>/dev/null || true
  sleep 1
}

launch_app() { open "$APP"; }

# Writes `size` KB of filler to a file.
filler() { # path kb
  mkdir -p "$(dirname "$1")"
  head -c "$(($2 * 1024))" /dev/zero > "$1"
}

profile() { # dir
  local p="$USER_DATA/$1"
  mkdir -p "$p"
  printf '{"roots":{"bookmark_bar":{"children":[]}}}\n' > "$p/Bookmarks"
  printf '{"profile":{"name":"%s"}}\n' "$1" > "$p/Preferences"
  filler "$p/History" 2048
  filler "$p/Cache/Cache_Data/data_1" 48000
  filler "$p/Code Cache/js/index-dir/the-real-index" 12000
  filler "$p/GPUCache/data_0" 3000
  filler "$p/Service Worker/CacheStorage/1/index" 9000
  filler "$p/Service Worker/Database/000003.log" 300
  filler "$p/Extensions/odfafepnkmbhccpbejgmiehpchacaeak/1.62.0/manifest.json" 900
  filler "$p/Local Storage/leveldb/000005.ldb" 1500
  filler "$p/Sessions/Session_13377000000000000" 400
  filler "$p/Login Data" 96
  filler "$p/Cookies" 512
}

build_demo() {
  mkdir -p "$USER_DATA"
  profile "Default"
  profile "Profile 1"
  profile "Profile 2"
  mkdir -p "$USER_DATA/Profile 3" # a freshly created, empty profile
  cat > "$USER_DATA/Local State" <<'JSON'
{"profile":{"last_used":"Default","profiles_order":["Default","Profile 1","Profile 2","Profile 3"],"info_cache":{
"Default":{"name":"Personal","user_name":"alex@outlook.com","gaia_name":"Alex Martin","avatar_icon":"chrome://theme/IDR_PROFILE_AVATAR_26","is_using_default_name":false,"active_time":1765180000},
"Profile 1":{"name":"Work","user_name":"alex.martin@contoso.com","gaia_name":"Alex Martin","avatar_icon":"chrome://theme/IDR_PROFILE_AVATAR_20","is_using_default_name":false,"active_time":1765170000},
"Profile 2":{"name":"Client: Fabrikam","user_name":"","avatar_icon":"chrome://theme/IDR_PROFILE_AVATAR_12","is_using_default_name":false,"active_time":1765000000},
"Profile 3":{"name":"Profile 3","user_name":"","avatar_icon":"chrome://theme/IDR_PROFILE_AVATAR_0","is_using_default_name":true,"active_time":1765100000}
}}}
JSON
}

case "${1:-}" in
  setup)
    if [[ -e "$DEMO_DIR" && ! -f "$USER_DATA/Local State" ]]; then
      echo "$DEMO_DIR exists but isn't a demo folder. Set DEMO_DIR to another path." >&2; exit 1
    fi
    quit_app
    if [[ ! -f "$USER_DATA/Local State" ]]; then
      build_demo
      say "Created a demo Edge folder in $USER_DATA"
    fi
    defaults write "$DOMAIN" userDataPath "$USER_DATA"
    launch_app
    say "ProfileSmith now shows the demo profiles. Run '$0 restore' when you're done."
    ;;
  restore)
    quit_app
    defaults delete "$DOMAIN" userDataPath 2>/dev/null || true
    say "ProfileSmith points at your real Edge folder again."
    launch_app
    ;;
  clean)
    quit_app
    defaults delete "$DOMAIN" userDataPath 2>/dev/null || true
    rm -rf "$DEMO_DIR"
    say "Deleted $DEMO_DIR"
    ;;
  *)
    sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
