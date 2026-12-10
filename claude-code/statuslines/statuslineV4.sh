#!/bin/bash
# Custom Claude Code statusline

input=$(cat)

# ---- options ----
short_dir=1  # 1 = show only last N dirs, 0 = show full path
dir_levels=3 # number of trailing path components to show when short_dir=1
wrap_lines=1 # 1 = move a segment that would be cut to a new line, 0 = never wrap
reserved_cols=4 # columns Claude Code keeps beside the statusline (2 indent + 2 right; measured on v2.1.341)

# ---- colors ----
use_color=1
[ -n "$NO_COLOR" ] && use_color=0

dir_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;117m'; fi; }     # sky blue
model_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;147m'; fi; }   # light purple
version_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;186m'; fi; } # soft yellow
sep_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;249m'; fi; }     # light gray
style_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;245m'; fi; }   # gray
ram_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;218m'; fi; }     # pastel pink
ctx_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;116m'; fi; }     # soft teal
dur_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;173m'; fi; }     # muted salmon
git_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;150m'; fi; }     # soft green
cost_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;222m'; fi; }    # light gold
session_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;194m'; fi; } # light green
sessid_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;103m'; fi; }  # muted periwinkle-gray
ostyle_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;139m'; fi; }  # muted mauve-gray
name_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;109m'; fi; }    # muted slate teal
socket_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;189m'; fi; }  # pale lavender
email_color() { if [ "$use_color" -eq 1 ]; then printf '\033[0;38;5;102m'; fi; }   # muted gray-blue

rst() { if [ "$use_color" -eq 1 ]; then printf '\033[0m'; fi; }

# ---- parse JSON input ----
if command -v jq >/dev/null 2>&1; then
  has_jq=1
  current_dir=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // "unknown"' 2>/dev/null | sed "s|^$HOME|~|g")
  model_name=$(echo "$input" | jq -r '.model.display_name // "Claude"' 2>/dev/null)
  cc_version=$(echo "$input" | jq -r '.version // ""' 2>/dev/null)
  session_id=$(echo "$input" | jq -r '.session_id // ""' 2>/dev/null)
  output_style=$(echo "$input" | jq -r '.output_style.name // ""' 2>/dev/null)
  # .effort.level is absent (not null) when the model doesn't support effort
  effort_level=$(echo "$input" | jq -r '.effort.level // ""' 2>/dev/null)
  ctx_pct=$(echo "$input" | jq -r '.context_window.used_percentage // 0' 2>/dev/null | cut -d. -f1)
  total_cost=$(printf '%.2f' "$(echo "$input" | jq -r '.cost.total_cost_usd // 0' 2>/dev/null)")
  total_dur_ms=$(echo "$input" | jq -r '.cost.total_duration_ms // 0' 2>/dev/null)
  # rate limits: 5-hour + 7-day usage %
  rl_5h_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // ""' 2>/dev/null | cut -d. -f1)
  rl_7d_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // ""' 2>/dev/null | cut -d. -f1)
else
  has_jq=0
  current_dir="unknown"
  model_name="Claude"
  cc_version=""
  session_id=""
  output_style=""
  effort_level=""
  ctx_pct=0
  total_cost="0.00"
  total_dur_ms=0
  rl_5h_pct=""
  rl_7d_pct=""
fi

# ---- share this account's usage limits with the brain dashboard ----
# One small file per account in <brain>/.brain/claude-usage/; written only when Claude Code sends rate_limits.
if [ "$has_jq" -eq 1 ] && [ -r "$HOME/.config/brain/home" ]; then
  read -r brain_home < "$HOME/.config/brain/home"
  if [ -d "$brain_home/.brain" ]; then
    acct=${CLAUDE_CONFIG_DIR:-$HOME/.claude}; acct=${acct%/}; acct=${acct##*/}
    [ "$acct" = ".claude" ] && acct=default
    snap=$(echo "$input" | jq -c --arg a "$acct" 'select(.rate_limits) | {account: $a, ts: (now | floor), version: (.version // ""),
      five_hour: .rate_limits.five_hour, seven_day: .rate_limits.seven_day}' 2>/dev/null)
    if [ -n "$snap" ]; then
      snap_dir="$brain_home/.brain/claude-usage"
      # umask 077: the file and its folder are readable by this user only (the brain flags anything wider).
      (umask 077 && mkdir -p "$snap_dir" && printf '%s\n' "$snap" > "$snap_dir/.$acct.$$") && mv -f "$snap_dir/.$acct.$$" "$snap_dir/$acct.json"
    fi
  fi
fi

# ---- session name ----
# The short name Claude Code derives for a session from its folder (e.g. "presspoint-8e"),
# read from <config dir>/sessions/<pid>.json while its nameSource is "derived". Claude Code
# replaces it when the session gets a title (auto or /rename), so each one seen is kept in
# <config dir>/statusline-names/<session id> and shown from there after that. A session
# whose short name was never seen shows none.
conf_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
sess_file=""
if [ "$has_jq" -eq 1 ] && [ -n "$session_id" ] && [ "$session_id" != "null" ]; then
  sess_file=$(grep -lF "\"$session_id\"" "$conf_dir"/sessions/*.json 2>/dev/null | head -1)
fi
session_short=""
if [ -n "$session_id" ] && [ "$session_id" != "null" ]; then
  name_dir="$conf_dir/statusline-names"
  [ -n "$sess_file" ] && session_short=$(jq -r 'select(.nameSource == "derived") | .name // ""' "$sess_file" 2>/dev/null)
  if [ -n "$session_short" ]; then
    saved=""
    [ -r "$name_dir/$session_id" ] && read -r saved < "$name_dir/$session_id"
    if [ "$saved" != "$session_short" ]; then
      mkdir -p "$name_dir" 2>/dev/null && printf '%s\n' "$session_short" > "$name_dir/$session_id" 2>/dev/null
      find "$name_dir" -type f -mtime +30 -delete 2>/dev/null # forget sessions not seen for 30 days
    fi
  elif [ -r "$name_dir/$session_id" ]; then
    read -r session_short < "$name_dir/$session_id"
  fi
fi

# ---- socket ID ----
# The address other sessions, on any Claude account, message this one at:
# SendMessage to "uds:/tmp/cc-socks/<socket ID>.sock". It is the session's process id, so it
# changes when the session restarts or is resumed. A socket outside /tmp/cc-socks shows in full.
socket_txt=""
if [ -n "$sess_file" ]; then
  sock_path=$(jq -r '.messagingSocketPath // ""' "$sess_file" 2>/dev/null)
  case "$sock_path" in
    /tmp/cc-socks/*.sock) sock_id=${sock_path#/tmp/cc-socks/}; socket_txt="socket ${sock_id%.sock}" ;;
    ?*) socket_txt="uds:$sock_path" ;;
  esac
fi

# ---- account email ----
# The Claude account this session runs on, from <config dir>/.claude.json
# (~/.claude.json for the default account, which has no CLAUDE_CONFIG_DIR).
account_email=""
if [ "$has_jq" -eq 1 ]; then
  if [ -n "$CLAUDE_CONFIG_DIR" ]; then acct_file="${CLAUDE_CONFIG_DIR%/}/.claude.json"; else acct_file="$HOME/.claude.json"; fi
  [ -r "$acct_file" ] && account_email=$(jq -r '.oauthAccount.emailAddress // ""' "$acct_file" 2>/dev/null)
fi

# ---- shorten model name ----
# drop a trailing " context" so "Opus 4.8 (1M context)" reads "Opus 4.8 (1M)"
model_name=${model_name/ context/}

# ---- shorten directory ----
# keep the last $dir_levels path components (grandparent/parent/current);
# shorter paths are shown as-is.
if [ "$short_dir" -eq 1 ] && [ "$current_dir" != "unknown" ]; then
  current_dir=$(echo "$current_dir" | awk -F/ -v levels="$dir_levels" '{
    n = NF
    start = (n > levels) ? n - levels + 1 : 1
    s = ""
    for (i = start; i <= n; i++) s = s (i > start ? "/" : "") $i
    print s
  }')
fi

# ---- format duration ----
total_dur_sec=$(( total_dur_ms / 1000 ))
dur_days=$(( total_dur_sec / 86400 ))
dur_hours=$(( (total_dur_sec % 86400) / 3600 ))
dur_mins=$(( (total_dur_sec % 3600) / 60 ))
dur_txt=""
if (( total_dur_sec < 60 )); then
  dur_txt="${total_dur_sec}s"
elif (( dur_days > 0 )); then
  dur_txt="${dur_days}d ${dur_hours}h"
elif (( dur_hours > 0 )); then
  dur_txt="${dur_hours}h ${dur_mins}m"
else
  dur_txt="${dur_mins}m"
fi

# ---- git ----
git_branch="no git"
if git rev-parse --git-dir >/dev/null 2>&1; then
  git_branch=$(git branch --show-current 2>/dev/null || git rev-parse --short HEAD 2>/dev/null)
fi

# ---- session / rate limits ----
# format: "5h 13% | 7d 7%"
session_txt=""
if [ -n "$rl_5h_pct" ] || [ -n "$rl_7d_pct" ]; then
  [ -n "$rl_5h_pct" ] && session_txt="${session_txt:+$session_txt | }5h ${rl_5h_pct}%"
  [ -n "$rl_7d_pct" ] && session_txt="${session_txt:+$session_txt | }7d ${rl_7d_pct}%"
fi

# ---- ram usage ----
proc_name="claude"
pids_name=$(pgrep -x "$proc_name" 2>/dev/null || true)
pids_path=$(pgrep -fx ".*/${proc_name}([[:space:]].*)?$" 2>/dev/null || true)

ppid=$(ps -o ppid= -p "$$" 2>/dev/null | tr -d ' ' || true)
ppid_match=""
if [ -n "$ppid" ]; then
  parent_cmd=$(ps -o command= -p "$ppid" 2>/dev/null || ps -o comm= -p "$ppid" 2>/dev/null || true)
  if printf '%s' "$parent_cmd" | grep -Eq "(^|/|[[:space:]])${proc_name}([[:space:]]|$)"; then
    ppid_match="$ppid"
  fi
fi

pids=$(printf '%s\n%s\n%s\n' "$pids_name" "$pids_path" "$ppid_match" | awk 'NF{seen[$1]++} END{for (p in seen) print p}')

if [ -z "$pids" ]; then
  ram_usage="RAM: 0.00GB | 0.0%"
else
  pidlist=$(echo "$pids" | paste -sd, -)
  ram_usage=$(LC_ALL=C ps -o %mem=,rss= -p "$pidlist" 2>/dev/null | \
    awk 'NF{mem+=$1; rss+=$2} END{printf "RAM: %.2fGB | %.1f%%", rss/1048576, mem}')
fi

# ---- render statusline ----
# Each row is a list of segments joined by " ✦ ". Claude Code cuts any line wider than the
# terminal with "…", so a segment that would not fit starts a new line instead; a segment is
# never split, and is cut only if it is wider than the space by itself. COLUMNS is the
# terminal width Claude Code passes in (updated on resize); without it nothing wraps.
# Lines after the first start with one space, which Claude Code strips, so it is not counted.
export LC_CTYPE=en_US.UTF-8 # so ${#text} counts characters, not bytes ("✦" is one column)
max_cols=0
case "${COLUMNS:-}" in '' | *[!0-9]*) ;; *) [ "$wrap_lines" -eq 1 ] && max_cols=$(( COLUMNS - reserved_cols )) ;; esac
out=""
line_cols=0  # visible width of the current line
line_segs=0  # segments on the current line

# new_line: end the current line and start the next one.
new_line() {
  out="$out"$'\n '
  line_cols=0
  line_segs=0
}
# seg COLOR_FN TEXT: add one segment, starting a new line first if it would not fit.
seg() {
  local text=$2
  if [ "$line_segs" -gt 0 ] && [ "$max_cols" -gt 0 ] && [ $(( line_cols + 3 + ${#text} )) -gt "$max_cols" ]; then
    new_line
  fi
  if [ "$line_segs" -gt 0 ]; then
    out="$out $(sep_color)✦$(rst) "
    line_cols=$(( line_cols + 3 ))
  fi
  out="$out$($1)$text$(rst)"
  line_cols=$(( line_cols + ${#text} ))
  line_segs=$(( line_segs + 1 ))
}

# row 1: directory, git, model, effort
seg dir_color "$current_dir"
seg git_color "$git_branch"
seg model_color "$model_name"
if [ -n "$effort_level" ] && [ "$effort_level" != "null" ]; then
  seg version_color "$effort_level"
fi

# row 2: context, usage, socket ID, duration, cost, ram
new_line
seg ctx_color "${ctx_pct}% ctx"
if [ -n "$session_txt" ]; then
  seg session_color "$session_txt"
else
  seg session_color "No ongoing session"
fi
[ -n "$socket_txt" ] && seg socket_color "$socket_txt"
seg dur_color "$dur_txt"
seg cost_color "\$$total_cost"
seg ram_color "$ram_usage"

# row 3: cc version, session id, session name, output style, account email
new_line
if [ -n "$cc_version" ] && [ "$cc_version" != "null" ]; then
  seg style_color "v$cc_version"
fi
if [ -n "$session_id" ] && [ "$session_id" != "null" ]; then
  seg sessid_color "$session_id"
fi
if [ -n "$session_short" ]; then
  seg name_color "$session_short"
fi
if [ -n "$output_style" ] && [ "$output_style" != "null" ]; then
  seg ostyle_color "$output_style"
fi
[ -n "$account_email" ] && seg email_color "$account_email"

printf '%s\n' "$out"
