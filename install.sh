#!/usr/bin/env bash
# Install production skills (and optionally slash commands) for SKILL.md-compatible agents.
#
# Usage:
#   ./install.sh                       # Claude Code, user-level (~/.claude)
#   ./install.sh --target codex        # Codex CLI (~/.codex)
#   ./install.sh --target project      # current project (./.claude)
#   ./install.sh --dir /custom/path    # any directory containing skills/
#   ./install.sh --only nextjs-typescript,python-backend
#   ./install.sh --force               # overwrite existing skills with the same name
#   ./install.sh --no-commands         # skills only
#
# Remote one-liner:
#   curl -fsSL https://raw.githubusercontent.com/CloudNinjaDev/claude-code-production-skills/main/install.sh | bash
set -euo pipefail

REPO_URL="https://github.com/CloudNinjaDev/claude-code-production-skills.git"
TARGET="claude"
DEST=""
FORCE=0
WITH_COMMANDS=1
ONLY=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) TARGET="${2:?--target needs a value}"; shift 2 ;;
    --dir) DEST="${2:?--dir needs a value}"; shift 2 ;;
    --only) ONLY="${2:?--only needs a value}"; shift 2 ;;
    --force) FORCE=1; shift ;;
    --no-commands) WITH_COMMANDS=0; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$DEST" ]]; then
  case "$TARGET" in
    claude)  DEST="$HOME/.claude" ;;
    codex)   DEST="$HOME/.codex"; WITH_COMMANDS=0 ;;
    project) DEST="$PWD/.claude" ;;
    *) echo "Unknown target: $TARGET (use claude|codex|project)" >&2; exit 2 ;;
  esac
fi

# Locate source: use the local checkout if run from it, else clone to a temp dir.
SRC=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "$(dirname "${BASH_SOURCE[0]}")/skills/nextjs-typescript/SKILL.md" ]]; then
  SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
  command -v git >/dev/null || { echo "git is required" >&2; exit 1; }
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  git clone --depth 1 --quiet "$REPO_URL" "$TMP/repo"
  SRC="$TMP/repo"
fi

mkdir -p "$DEST/skills"
installed=0; skipped=0

for skill_dir in "$SRC"/skills/*/; do
  name="$(basename "$skill_dir")"
  if [[ -n "$ONLY" && ",$ONLY," != *",$name,"* ]]; then continue; fi
  if [[ -e "$DEST/skills/$name" && $FORCE -eq 0 ]]; then
    echo "skip   skills/$name (exists; use --force to overwrite)"
    skipped=$((skipped + 1)); continue
  fi
  rm -rf "$DEST/skills/$name"
  cp -R "$skill_dir" "$DEST/skills/$name"
  echo "add    skills/$name"
  installed=$((installed + 1))
done

if [[ $WITH_COMMANDS -eq 1 && -z "$ONLY" ]]; then
  mkdir -p "$DEST/commands"
  for cmd in "$SRC"/commands/*.md; do
    name="$(basename "$cmd")"
    if [[ -e "$DEST/commands/$name" && $FORCE -eq 0 ]]; then
      echo "skip   commands/$name (exists; use --force to overwrite)"
      skipped=$((skipped + 1)); continue
    fi
    cp "$cmd" "$DEST/commands/$name"
    echo "add    commands/$name"
    installed=$((installed + 1))
  done
fi

echo
echo "Done: $installed installed, $skipped skipped -> $DEST"
echo "Restart your agent session to load new skills."
