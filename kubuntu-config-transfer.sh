#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MODULES_DIR="$SCRIPT_DIR/modules"
ACTION="${1:-}"
ARCHIVE="${2:-}"
CLEANUP_DIR=""
CLEANUP_ARCHIVE=""

die() {
  printf 'FEHLER: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  [[ -z "$CLEANUP_DIR" ]] || rm -rf -- "$CLEANUP_DIR"
  [[ -z "$CLEANUP_ARCHIVE" ]] || rm -f -- "$CLEANUP_ARCHIVE"
}

need() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' ist nicht installiert."
}

module_files() {
  local files=("$MODULES_DIR"/*.list)
  ((${#files[@]})) || die "Keine Module in $MODULES_DIR gefunden."
  printf '%s\n' "${files[@]}"
}

validate_module_path() {
  local item="$1"
  [[ -n "$item" ]] || return 1
  [[ "$item" != /* ]] || die "Modulpfade müssen relativ zum Home-Verzeichnis sein: $item"
  [[ "$item" != "." && "$item" != ".." && "$item" != ../* && "$item" != */../* && "$item" != */.. ]] ||
    die "Ungültiger Modulpfad: $item"
}

read_module_items() {
  local module="$1" line
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    validate_module_path "$line"
    printf '%s\n' "$line"
  done < "$module"
}

find_firefox_profile() {
  python3 - "$HOME" <<'PY'
import configparser
import os
import sys

home = sys.argv[1]
profile_dirs = (
    os.path.join(home, ".mozilla", "firefox"),
    os.path.join(home, "snap", "firefox", "common", ".mozilla", "firefox"),
    os.path.join(home, ".var", "app", "org.mozilla.firefox", ".mozilla", "firefox"),
)
profiles = []
for profile_dir in profile_dirs:
    ini = os.path.join(profile_dir, "profiles.ini")
    if not os.path.isfile(ini):
        continue
    config = configparser.RawConfigParser()
    config.read(ini)
    for section in config.sections():
        if not section.startswith("Profile"):
            continue
        path = config.get(section, "Path", fallback="")
        if not path:
            continue
        if not os.path.isabs(path):
            path = os.path.join(os.path.dirname(ini), path)
        if os.path.isdir(path):
            is_default = config.getint(section, "Default", fallback=0)
            profiles.append((is_default, path))

if profiles:
    profiles.sort(key=lambda profile: profile[0], reverse=True)
    print(profiles[0][1])
PY
}

check_apps_closed() {
  local running=()
  local proc
  for proc in firefox firefox-bin dolphin haruna; do
    if pgrep -u "$(id -u)" -x "$proc" >/dev/null 2>&1; then
      running+=("$proc")
    fi
  done
  if ((${#running[@]})); then
    printf 'Bitte diese Programme vor dem Fortfahren vollständig schließen:\n'
    printf '  - %s\n' "${running[@]}"
    exit 1
  fi
}

copy_existing() {
  local src="$1" dst="$2"
  [[ -e "$src" || -L "$src" ]] || return 0
  mkdir -p -- "$(dirname "$dst")"
  cp -a -- "$src" "$dst"
}

export_config() {
  need tar
  need python3

  if [[ -z "$ARCHIVE" ]]; then
    ARCHIVE="$HOME/kubuntu-config-$(date +%Y%m%d-%H%M%S).tar.gz"
  elif [[ "$ARCHIVE" != /* ]]; then
    ARCHIVE="$PWD/$ARCHIVE"
  fi
  [[ ! -e "$ARCHIVE" && ! -L "$ARCHIVE" ]] || die "Zieldatei existiert bereits: $ARCHIVE"

  local archive_dir module item profile
  archive_dir="$(dirname "$ARCHIVE")"
  mkdir -p -- "$archive_dir"
  CLEANUP_DIR="$(mktemp -d)"
  CLEANUP_ARCHIVE="$(mktemp "$ARCHIVE.tmp.XXXXXX")"
  trap cleanup EXIT

  mkdir -p "$CLEANUP_DIR/payload/home"
  while IFS= read -r module; do
    while IFS= read -r item; do
      if [[ -e "$HOME/$item" || -L "$HOME/$item" ]]; then
        mkdir -p "$CLEANUP_DIR/payload/home/$(dirname "$item")"
        cp -a -- "$HOME/$item" "$CLEANUP_DIR/payload/home/$item"
        printf 'Exportiert (%s): %s\n' "$(basename "$module" .list)" "$item"
      fi
    done < <(read_module_items "$module")
  done < <(module_files)

  profile="$(find_firefox_profile)"
  if [[ -n "$profile" && -f "$MODULES_DIR/firefox.list" ]]; then
    mkdir -p "$CLEANUP_DIR/payload/firefox-profile"
    while IFS= read -r item; do
      if [[ -e "$profile/$item" || -L "$profile/$item" ]]; then
        mkdir -p "$CLEANUP_DIR/payload/firefox-profile/$(dirname "$item")"
        cp -a -- "$profile/$item" "$CLEANUP_DIR/payload/firefox-profile/$item"
        printf 'Exportiert (Firefox): %s\n' "$item"
      fi
    done < <(read_module_items "$MODULES_DIR/firefox.list")
  elif [[ -f "$MODULES_DIR/firefox.list" ]]; then
    printf 'Hinweis: Kein Firefox-Profil gefunden; Firefox wird übersprungen.\n'
  fi

  cat > "$CLEANUP_DIR/payload/README.txt" <<EOF
Kubuntu-Konfigurationsexport
Erstellt: $(date)
Quelle: $USER
Firefox: Einstellungen, Erweiterungen und Themes gemäß Modul firefox.list.
Firefox-Passwörter, Cookies, Verlauf, Lesezeichen und Sitzungen sind nicht enthalten.
EOF

  tar -czf "$CLEANUP_ARCHIVE" -C "$CLEANUP_DIR/payload" .
  mkdir "$CLEANUP_DIR/validation"
  extract_checked_archive "$CLEANUP_ARCHIVE" "$CLEANUP_DIR/validation"
  chmod 600 "$CLEANUP_ARCHIVE"
  ln -- "$CLEANUP_ARCHIVE" "$ARCHIVE" || die "Archiv konnte nicht angelegt werden: $ARCHIVE"
  rm -f -- "$CLEANUP_ARCHIVE"
  CLEANUP_ARCHIVE=""
  printf '\nExport abgeschlossen: %s\n' "$ARCHIVE"
}

extract_checked_archive() {
  local archive="$1" destination="$2"
  python3 - "$archive" "$destination" "$MODULES_DIR" <<'PY'
import os
import shutil
import sys
import tarfile

archive, destination, modules_dir = sys.argv[1:]
allowed_roots = []
for filename in sorted(os.listdir(modules_dir)):
    if not filename.endswith(".list"):
        continue
    module = os.path.join(modules_dir, filename)
    with open(module, encoding="utf-8") as stream:
        for line in stream:
            item = line.strip()
            if not item or item.startswith("#"):
                continue
            if item.startswith("/") or ".." in item.split("/") or item == ".":
                raise SystemExit(f"Ungültiger Modulpfad in {filename}: {item}")
            root = "firefox-profile" if filename == "firefox.list" else "home"
            allowed_roots.append(f"{root}/{item}")

seen = set()
try:
    with tarfile.open(archive, "r:gz") as bundle:
        members = bundle.getmembers()
        for member in members:
            name = member.name
            while name.startswith("./"):
                name = name[2:]
            name = name.rstrip("/")
            if name in ("", "."):
                if not member.isdir():
                    raise ValueError(f"Ungültiger Archiv-Eintrag: {member.name}")
                continue
            parts = name.split("/")
            if name.startswith("/") or any(part in ("", ".", "..") for part in parts):
                raise ValueError(f"Ungültiger Archivpfad: {member.name}")
            if name in seen:
                raise ValueError(f"Doppelter Archivpfad: {name}")
            seen.add(name)
            matches_module = any(
                name == root
                or name.startswith(root + "/")
                or (member.isdir() and root.startswith(name + "/"))
                for root in allowed_roots
            )
            if name != "README.txt" and name not in ("home", "firefox-profile") and not matches_module:
                raise ValueError(f"Nicht konfigurierter Inhalt im Archiv: {name}")
            if not (member.isfile() or member.isdir()):
                raise ValueError(f"Nicht unterstützter Archivtyp: {name}")

        for member in members:
            name = member.name
            while name.startswith("./"):
                name = name[2:]
            name = name.rstrip("/")
            if name in ("", "."):
                continue
            target = os.path.join(destination, *name.split("/"))
            if member.isdir():
                os.makedirs(target, exist_ok=True)
                os.chmod(target, member.mode & 0o777)
                continue
            os.makedirs(os.path.dirname(target), exist_ok=True)
            source = bundle.extractfile(member)
            if source is None:
                raise ValueError(f"Archivdatei kann nicht gelesen werden: {name}")
            with source, open(target, "xb") as output:
                shutil.copyfileobj(source, output)
            os.chmod(target, member.mode & 0o777)
except (OSError, tarfile.TarError, ValueError) as error:
    raise SystemExit(f"Archiv konnte nicht sicher gelesen werden: {error}")
PY
}

import_config() {
  need python3
  need pgrep
  [[ -n "$ARCHIVE" ]] || die "Bitte ein Archiv angeben: $0 import DATEI.tar.gz"
  [[ -f "$ARCHIVE" ]] || die "Archiv nicht gefunden: $ARCHIVE"

  local backup stamp module item profile
  CLEANUP_DIR="$(mktemp -d)"
  trap cleanup EXIT
  extract_checked_archive "$ARCHIVE" "$CLEANUP_DIR"

  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="$(mktemp -d "$HOME/kubuntu-config-vor-import-$stamp.XXXXXX")"
  printf 'Vorhandene Einstellungen werden gesichert unter:\n  %s\n' "$backup"

  while IFS= read -r module; do
    while IFS= read -r item; do
      if [[ -e "$CLEANUP_DIR/home/$item" || -L "$CLEANUP_DIR/home/$item" ]]; then
        copy_existing "$HOME/$item" "$backup/home/$item"
        mkdir -p -- "$(dirname "$HOME/$item")"
        cp -a --no-preserve=ownership -- "$CLEANUP_DIR/home/$item" "$HOME/$(dirname "$item")/"
        printf 'Importiert (%s): %s\n' "$(basename "$module" .list)" "$item"
      fi
    done < <(read_module_items "$module")
  done < <(module_files)

  if [[ -d "$CLEANUP_DIR/firefox-profile" && -f "$MODULES_DIR/firefox.list" ]]; then
    profile="$(find_firefox_profile)"
    if [[ -z "$profile" ]]; then
      printf 'WARNUNG: Kein Firefox-Profil im Zielkonto gefunden; Firefox wurde ausgelassen.\n'
    else
      while IFS= read -r item; do
        if [[ -e "$CLEANUP_DIR/firefox-profile/$item" || -L "$CLEANUP_DIR/firefox-profile/$item" ]]; then
          copy_existing "$profile/$item" "$backup/firefox-profile/$item"
          cp -a --no-preserve=ownership -- "$CLEANUP_DIR/firefox-profile/$item" "$profile/"
          printf 'Importiert (Firefox): %s\n' "$item"
        fi
      done < <(read_module_items "$MODULES_DIR/firefox.list")
    fi
  fi

  printf '\nImport abgeschlossen.\n'
  printf 'Backup der vorherigen Einstellungen: %s\n' "$backup"
  printf 'Melde dich am besten einmal ab und wieder an, damit Plasma alle Änderungen übernimmt.\n'
}

usage() {
  cat <<EOF
Verwendung:
  $0 export [Archiv.tar.gz]
  $0 import ARCHIV.tar.gz

Beispiele:
  $0 export
  $0 export /pfad/zum/backup.tar.gz
  $0 import /pfad/zum/backup.tar.gz
EOF
}

if ((EUID == 0)); then
  die "Bitte ohne sudo als Zielbenutzer ausführen."
fi

case "$ACTION" in
  export)
    need pgrep
    check_apps_closed
    export_config
    ;;
  import)
    check_apps_closed
    import_config
    ;;
  *)
    usage
    exit 2
    ;;
esac
