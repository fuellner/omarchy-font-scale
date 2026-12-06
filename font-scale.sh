#!/bin/bash
# Manage Omarchy system monospace font and shell, terminal, and GTK text sizes independently.
set -euo pipefail

SHELL_MIN=9
SHELL_MAX=20
SHELL_DEFAULT_PX=12

TERM_MIN=8
TERM_MAX=24
TERM_DEFAULT_PT=9

GTK_MIN=70
GTK_MAX=200
GTK_DEFAULT_PCT=100

GKEY_SCHEMA="org.gnome.desktop.interface"
GKEY_NAME="text-scaling-factor"

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
shell_config="$config_dir/omarchy/shell.toml"
foot_config="$config_dir/foot/foot.ini"
ghostty_config="$config_dir/ghostty/config"
alacritty_config="$config_dir/alacritty/alacritty.toml"
kitty_config="$config_dir/kitty/kitty.conf"

valid_int_range() {
  local v="${1:-}" min="$2" max="$3"
  [[ $v =~ ^[0-9]+$ ]] && ((v >= min && v <= max))
}

_tmp_files=()
cleanup_tmp_files() {
  if ((${#_tmp_files[@]} > 0)); then
    rm -f -- "${_tmp_files[@]}"
  fi
}
trap cleanup_tmp_files EXIT

make_temp_file() {
  local -n _out="$1"
  local dir="$2" prefix="$3"
  _out="$(mktemp "$dir/.${prefix}.XXXXXX")"
  _tmp_files+=("$_out")
}

# Write a temp file to a target path, replacing atomically for regular files
# while preserving symlinks when the target is linked.
write_target_file() {
  local src="$1" dst="$2"
  if [[ -L $dst ]]; then
    cat "$src" >"$dst"
    rm -f "$src"
  else
    mv -f "$src" "$dst"
  fi
}

current_font() {
  local font=""
  if command -v omarchy-font-current >/dev/null 2>&1; then
    font="$(omarchy-font-current 2>/dev/null || true)"
  elif command -v fc-match >/dev/null 2>&1; then
    font="$(fc-match monospace -f '%{family}\n' 2>/dev/null | head -n1 | cut -d, -f1 || true)"
  fi
  printf '%s' "$font" | tr -d '\r\n'
}

list_fonts() {
  if command -v omarchy-font-list >/dev/null 2>&1; then
    omarchy-font-list 2>/dev/null || true
  elif command -v fc-list >/dev/null 2>&1; then
    {
      fc-list :spacing=100 -f '%{family[0]}\n' 2>/dev/null || true
      fc-list :spacing=90 -f '%{family[0]}\n' 2>/dev/null || true
    } | grep -v -i -E 'emoji|signwriting|omarchy' | sort -u || true
  fi
}

set_font() {
  local font="$1"
  if [[ -z $font || $font == *$'\n'* || $font == *$'\r'* ]]; then
    echo "Invalid font name" >&2
    exit 1
  fi
  if ! command -v omarchy-font-set >/dev/null 2>&1; then
    echo "omarchy-font-set not found" >&2
    exit 1
  fi
  if ! list_fonts | grep -Fxq -- "$font"; then
    echo "Font not found in available monospace fonts: $font" >&2
    exit 1
  fi
  omarchy-font-set "$font"
}

current_base_size() {
  [[ -f $shell_config ]] || { echo "$SHELL_DEFAULT_PX"; return; }
  local val
  val="$(awk '
    /^[[:space:]]*\[/ { in_font = ($0 ~ /^[[:space:]]*\[font\]([[:space:]]|$)/); next }
    in_font && /^[[:space:]]*base-size[[:space:]]*=/ {
      v = $0
      sub(/^[^=]*=[[:space:]]*/, "", v)
      sub(/[[:space:]]*(#.*)?$/, "", v)
      print v
      exit
    }
  ' "$shell_config")"
  if valid_int_range "$val" "$SHELL_MIN" "$SHELL_MAX"; then
    echo "$val"
  else
    echo "$SHELL_DEFAULT_PX"
  fi
}

set_base_size() {
  local val="$1"
  mkdir -p "$(dirname "$shell_config")"

  local tmp
  make_temp_file tmp "$(dirname "$shell_config")" "shell.toml"

  if [[ ! -f $shell_config ]]; then
    printf '[font]\nbase-size = %s\n' "$val" >"$tmp"
    write_target_file "$tmp" "$shell_config"
    return
  fi

  awk -v val="$val" '
    function emit_base() { print "base-size = " val; done = 1 }
    /^[[:space:]]*\[/ {
      if (in_font && !done) emit_base()
      in_font = ($0 ~ /^[[:space:]]*\[font\]([[:space:]]|$)/)
      print
      next
    }
    in_font && /^[[:space:]]*base-size[[:space:]]*=/ {
      if (!done) emit_base()
      next
    }
    { print }
    END {
      if (in_font && !done) emit_base()
      if (!done) {
        if (NR > 0) print ""
        print "[font]"
        emit_base()
      }
    }
  ' "$shell_config" >"$tmp"

  write_target_file "$tmp" "$shell_config"
}

reset_base_size() {
  [[ -f $shell_config ]] || return 0
  local tmp
  make_temp_file tmp "$(dirname "$shell_config")" "shell.toml"

  awk '
    function flush_font(    i) {
      if (font_has_content) {
        for (i = 1; i <= font_count; i++) print font_buf[i]
      }
      font_count = 0
      font_has_content = 0
    }
    /^[[:space:]]*\[/ {
      if (in_font) flush_font()
      in_font = ($0 ~ /^[[:space:]]*\[font\]([[:space:]]|$)/)
      if (in_font) {
        font_buf[++font_count] = $0
      } else {
        print
      }
      next
    }
    in_font {
      if ($0 ~ /^[[:space:]]*base-size[[:space:]]*=/) next
      font_buf[++font_count] = $0
      if ($0 !~ /^[[:space:]]*$/) font_has_content = 1
      next
    }
    { print }
    END {
      if (in_font) flush_font()
    }
  ' "$shell_config" >"$tmp"

  # Trim trailing blank lines left behind if an empty [font] section was dropped.
  local trimmed
  make_temp_file trimmed "$(dirname "$shell_config")" "shell.toml.trim"
  awk '
    { lines[NR] = $0 }
    END {
      last = NR
      while (last > 0 && lines[last] ~ /^[[:space:]]*$/) last--
      for (i = 1; i <= last; i++) print lines[i]
    }
  ' "$tmp" >"$trimmed"

  if [[ ! -s $trimmed ]]; then
    rm -f "$shell_config"
  else
    write_target_file "$trimmed" "$shell_config"
  fi
}

current_terminal_pt() {
  local pt=""
  if [[ -f $foot_config ]]; then
    pt="$(grep -oP '^[[:space:]]*font[[:space:]]*=[^,]*:size=\K[0-9]+' "$foot_config" | head -1 || true)"
  fi
  if [[ -z $pt && -f $ghostty_config ]]; then
    pt="$(grep -oP '^[[:space:]]*font-size[[:space:]]*=[[:space:]]*\K[0-9]+' "$ghostty_config" | head -1 || true)"
  fi
  if [[ -z $pt && -f $alacritty_config ]]; then
    pt="$(awk '
      /^[[:space:]]*\[/ { in_font = ($0 ~ /^[[:space:]]*\[font\]([[:space:]]|$)/); next }
      in_font && /^[[:space:]]*size[[:space:]]*=/ {
        v = $0
        sub(/^[^=]*=[[:space:]]*/, "", v)
        sub(/[^0-9].*$/, "", v)
        print v
        exit
      }
    ' "$alacritty_config")"
  fi
  if [[ -z $pt && -f $kitty_config ]]; then
    pt="$(grep -oP '^[[:space:]]*font_size[[:space:]]+\K[0-9]+' "$kitty_config" | tail -1 || true)"
  fi
  if valid_int_range "$pt" "$TERM_MIN" "$TERM_MAX"; then
    echo "$pt"
  else
    echo "$TERM_DEFAULT_PT"
  fi
}

set_alacritty_size() {
  local pt="$1"
  [[ -f $alacritty_config ]] || return 0
  local tmp
  make_temp_file tmp "$(dirname "$alacritty_config")" "alacritty.toml"

  awk -v pt="$pt" '
    /^[[:space:]]*\[/ { in_font = ($0 ~ /^[[:space:]]*\[font\]([[:space:]]|$)/) }
    in_font && /^[[:space:]]*size[[:space:]]*=/ {
      print "size = " pt
      next
    }
    { print }
  ' "$alacritty_config" >"$tmp"

  write_target_file "$tmp" "$alacritty_config"
}

set_terminal_size() {
  local pt="$1"

  set_alacritty_size "$pt"

  if [[ -f $kitty_config ]] || command -v kitty >/dev/null 2>&1; then
    mkdir -p "$(dirname "$kitty_config")"
    if grep -qE '^[[:space:]]*font_size[[:space:]]+' "$kitty_config" 2>/dev/null; then
      sed --follow-symlinks -i -E "s/^[[:space:]]*font_size[[:space:]]+.*/font_size $pt.0/" "$kitty_config"
    else
      printf '\nfont_size %s.0\n' "$pt" >>"$kitty_config"
    fi
    pkill -USR1 kitty 2>/dev/null || true
  fi

  if [[ -f $ghostty_config ]]; then
    sed --follow-symlinks -i -E "s/^[[:space:]]*font-size[[:space:]]*=.*/font-size = $pt/" "$ghostty_config"
    pkill -SIGUSR2 ghostty 2>/dev/null || true
  fi

  if [[ -f $foot_config ]]; then
    sed --follow-symlinks -i -E "/^[[:space:]]*font[[:space:]]*=/ s/(:size=)[0-9.]+/\1$pt/" "$foot_config"
    if pgrep -x foot >/dev/null 2>&1 && command -v omarchy-notification-send >/dev/null 2>&1; then
      local id_file="${XDG_RUNTIME_DIR:-/tmp}/fred-font-scale.foot-notif-id"
      local prev_id=""
      [[ -f $id_file ]] && read -r prev_id <"$id_file" 2>/dev/null || true
      local replace=()
      [[ $prev_id =~ ^[0-9]+$ ]] && replace=(-r "$prev_id")
      local msg="Restart foot to apply the new terminal font size"
      if command -v omarchy-i18n >/dev/null 2>&1; then
        local i18n_msg
        i18n_msg="$(omarchy-i18n display.restartFootForFontSize 2>/dev/null || true)"
        [[ -n $i18n_msg ]] && msg="$i18n_msg"
      fi
      local new_id
      new_id="$(omarchy-notification-send "$msg" "${replace[@]}" -p 2>/dev/null)" || true
      [[ $new_id =~ ^[0-9]+$ ]] && printf '%s\n' "$new_id" >"$id_file"
    fi
  fi
}

gtk_font_pt() {
  local name pt
  name="$(gsettings get "$GKEY_SCHEMA" font-name 2>/dev/null || true)"
  pt="${name%\'}"
  pt="${pt##* }"
  if [[ $pt =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    echo "$pt"
  else
    echo 11
  fi
}

# Quantize to whole GTK interface point sizes so GTK4 menus don't clip
# ascenders on scale-1 monitors (mirrors Omarchy's own scaling logic).
gtk_factor_for_percent() {
  local pct="$1"
  awk -v p="$pct" -v f="$(gtk_font_pt)" \
    'BEGIN { printf "%.4f", int(f * p / 100 + 0.5) / f }'
}

set_gtk_percent() {
  local pct="$1"
  if ((pct == 100)); then
    gsettings reset "$GKEY_SCHEMA" "$GKEY_NAME" 2>/dev/null || true
  else
    gsettings set "$GKEY_SCHEMA" "$GKEY_NAME" "$(gtk_factor_for_percent "$pct")" 2>/dev/null || true
  fi
}

current_gtk_percent() {
  local raw
  raw="$(gsettings get "$GKEY_SCHEMA" "$GKEY_NAME" 2>/dev/null || echo "1.0")"
  awk -v r="$raw" 'BEGIN {
    v = (r + 0 > 0 ? r + 0 : 1.0)
    printf "%d", int(v * 100 + 0.5)
  }'
}

print_status_json() {
  local with_fonts="${1:-0}"
  local font_val
  font_val="$(current_font)"

  if ((with_fonts)); then
    local fonts_json
    fonts_json="$(list_fonts | jq -Rsc 'split("\n") | map(select(length > 0))')"
    jq -cn \
      --argjson shellPx "$(current_base_size)" \
      --argjson termPt "$(current_terminal_pt)" \
      --argjson gtkPercent "$(current_gtk_percent)" \
      --arg font "$font_val" \
      --argjson fonts "$fonts_json" \
      '{shellPx: $shellPx, termPt: $termPt, gtkPercent: $gtkPercent, font: $font, fonts: $fonts}'
  else
    jq -cn \
      --argjson shellPx "$(current_base_size)" \
      --argjson termPt "$(current_terminal_pt)" \
      --argjson gtkPercent "$(current_gtk_percent)" \
      --arg font "$font_val" \
      '{shellPx: $shellPx, termPt: $termPt, gtkPercent: $gtkPercent, font: $font}'
  fi
}

cmd="${1:-status}"
case "$cmd" in
  status)
    if [[ ${2:-} == "--with-fonts" ]]; then
      print_status_json 1
    else
      print_status_json 0
    fi
    ;;
  fonts)
    print_status_json 1
    ;;
  font)
    font_name="${2:-}"
    set_font "$font_name"
    ;;
  shell)
    px="${2:-}"
    valid_int_range "$px" "$SHELL_MIN" "$SHELL_MAX" \
      || { echo "Invalid shell size: $px (expected $SHELL_MIN-$SHELL_MAX)" >&2; exit 1; }
    set_base_size "$px"
    print_status_json 0
    ;;
  terminal)
    pt="${2:-}"
    valid_int_range "$pt" "$TERM_MIN" "$TERM_MAX" \
      || { echo "Invalid terminal size: $pt (expected $TERM_MIN-$TERM_MAX)" >&2; exit 1; }
    set_terminal_size "$pt"
    print_status_json 0
    ;;
  gtk)
    pct="${2:-}"
    valid_int_range "$pct" "$GTK_MIN" "$GTK_MAX" \
      || { echo "Invalid GTK scale percent: $pct (expected $GTK_MIN-$GTK_MAX)" >&2; exit 1; }
    set_gtk_percent "$pct"
    print_status_json 0
    ;;
  reset-shell)
    reset_base_size
    print_status_json 0
    ;;
  reset)
    reset_base_size
    set_terminal_size "$TERM_DEFAULT_PT"
    set_gtk_percent "$GTK_DEFAULT_PCT"
    print_status_json 0
    ;;
  *)
    echo "Usage: $0 <status [--with-fonts]|fonts|font <name>|shell <px>|reset-shell|terminal <pt>|gtk <percent>|reset>" >&2
    exit 1
    ;;
esac
