#!/usr/bin/env bash
# One zip with this mod, MultiplayerAPI and the install steps, for friends to unpack into Mods.
# Takes the committed files only, and leaves out what the Thunderstore packages leave out.
#
#   bash scripts/build_friends_zip.sh        # writes dist/BalatroMultiplayer-friends-<version>.zip
#
# Env: API_DIR, a MultiplayerAPI checkout (default: next to this repo).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
API_DIR="${API_DIR:-$REPO/../BalatroMultiplayerAPI}"
EXCLUDE=(.github .gitignore .env.example stylua.toml CONTRIBUTING.md AGENTS.md tests scripts docs dev replays .claude)

die() {
  printf 'friends zip: %s\n' "$*" >&2
  exit 1
}

version_of() { sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$1" | head -1; }

for dir in "$REPO" "$API_DIR"; do
  [[ -e "$dir/.git" ]] || die "$dir is not a git checkout"
  [[ -z "$(git -C "$dir" status --porcelain)" ]] || die "commit or undo the changes in $dir first"
done

version="$(version_of "$REPO/MultiplayerPvP.json")"
api_version="$(version_of "$API_DIR/MultiplayerAPI.json")"
[[ -n "$version" && -n "$api_version" ]] || die "no version found"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
add_mod() {
  local dir="$1" name="$2" paths=(.) path
  for path in "${EXCLUDE[@]}"; do paths+=(":(exclude)$path"); done
  mkdir "$stage/$name"
  git -C "$dir" archive --format=tar HEAD -- "${paths[@]}" | tar -x -C "$stage/$name"
}
add_mod "$REPO" BalatroMultiplayerPvP
add_mod "$API_DIR" BalatroMultiplayerAPI

cat >"$stage/INSTALL.txt" <<EOF
Balatro Multiplayer, friends build $version (with MultiplayerAPI $api_version)

An unofficial, modified build of Balatro Multiplayer PvP. Everyone in the lobby needs this
same zip. Do not use it for Ranked or public matchmaking: play in private lobbies.

You need Balatro on Steam for Windows, opened through Steam.

1. Close Balatro.
2. Install Lovely 0.10.0. Download lovely-x86_64-pc-windows-msvc.zip and put version.dll next
   to Balatro.exe (Steam: right click Balatro > Manage > Browse local files).
   https://github.com/ethangreen-dev/lovely-injector/releases/tag/v0.10.0
3. Press Win+R, type %AppData%\\Balatro and press Enter. Open the Mods folder, or create it.
4. Install Steamodded 26.1002.0, the version this build was tested with. Download "Source code
   (zip)" and unpack its folder into Mods.
   https://github.com/Steamodded/smods/releases/tag/26.1002.0
5. Remove any other multiplayer mod from Mods (Multiplayer, BalatroMultiplayerPvP,
   BalatroMultiplayerAPI). Two copies conflict.
6. Unpack this zip into Mods. It must look like this, with no folder inside a folder of the
   same name:
     Mods/BalatroMultiplayerAPI/core.lua
     Mods/BalatroMultiplayerPvP/core.lua
7. Open Balatro from Steam. In the Mods menu, Multiplayer PvP must show $version.

To play: one person creates a private PvP lobby and shares the code. The others join with it.

If your game closes in the middle of a match, open it again within 2 minutes and choose to
reconnect on the main menu.

License: GPL-3.0 (LICENSE.md in each folder).
This build:  https://github.com/TheRankin/BalatroMultiplayerPvP
Original:    https://github.com/Balatro-Multiplayer/BalatroMultiplayerPvP
Library:     https://github.com/Balatro-Multiplayer/BalatroMultiplayerAPI
EOF

# Git makes the zip, as Git Bash has no zip command.
git -C "$stage" init -q
git -C "$stage" -c core.autocrlf=false add -A -f
tree="$(git -C "$stage" write-tree)"
mkdir -p "$REPO/dist"
out="$REPO/dist/BalatroMultiplayer-friends-$version.zip"
git -C "$stage" archive --format=zip -o "$out" "$tree"
printf 'made %s\n' "$out"
