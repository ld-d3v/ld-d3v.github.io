#!/bin/sh
# Verify required build tools; offer to install missing ones.

DEPS="pandoc minhtml npx python3 curl"

has() {
  command -v "$1" >/dev/null 2>&1
}

# Package name of a dep for the detected package manager.
pkg_name() {
  case "$1:$PM" in
    pandoc:pacman) echo pandoc-cli ;;
    npx:*) echo npm ;;
    python3:pacman) echo python ;;
    *) echo "$1" ;;
  esac
}

detect_pm() {
  for pm in pacman apt-get brew dnf; do
    if has "$pm"; then
      echo "$pm"
      return
    fi
  done
}

install_cmd() {
  if [ "$1" = minhtml ]; then
    echo "cargo install minhtml --locked"
    return
  fi

  pkg=$(pkg_name "$1")
  case "$PM" in
    pacman) echo "sudo pacman -S --needed $pkg" ;;
    apt-get) echo "sudo apt-get install -y $pkg" ;;
    dnf) echo "sudo dnf install -y $pkg" ;;
    brew) echo "brew install $pkg" ;;
  esac
}

PM=$(detect_pm)
missing=""

for dep in $DEPS; do
  if has "$dep"; then
    echo "ok       $dep"
    continue
  fi

  echo "MISSING  $dep"
  missing="$missing $dep"
done

[ -z "$missing" ] && exit 0

if [ ! -t 0 ]; then
  echo "Missing:$missing"
  exit 1
fi

for dep in $missing; do
  cmd=$(install_cmd "$dep")
  if [ -z "$cmd" ]; then
    echo "No known install command for $dep"
    continue
  fi

  printf 'Install %s with "%s"? [y/N] ' "$dep" "$cmd"
  read -r answer
  case "$answer" in
    y|Y) sh -c "$cmd" ;;
  esac
done

for dep in $missing; do
  has "$dep" || exit 1
done
