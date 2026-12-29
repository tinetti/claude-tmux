root := justfile_directory()

# List available recipes
default:
    @just --list

# Run every test and lint (plugin validation is separate: claude plugin validate .)
test: test-dry-run test-integration lint

# Exact argv and exit-code checks for bin/pane and bin/window, via --dry-run.
# Each case runs twice: through the script's shebang and under /bin/bash (3.2).
test-dry-run:
    #!/usr/bin/env bash
    set -uo pipefail
    tp="{{ root }}/bin/pane"
    tw="{{ root }}/bin/window"
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    mkdir -p "$tmp/w" "$tmp/other"
    cd "$tmp/w"
    fails=0 passes=0
    envargs=(TMUX_PANE=%9)
    # claude panes mark themselves remain-on-exit before claude starts.
    keep='tmux set-option -p -t "$TMUX_PANE" remain-on-exit on; exec "$@"'
    claude=(sh -c "$keep" pane env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION claude)
    q() { local s; s="$(printf '%q ' "$@")"; printf '%s' "${s% }"; }
    # check <id> <exit> <expected stdout, or a substring of it when exit != 0> -- <cmd...>
    check() {
        local id=$1 want_rc=$2 want=$3 interp got rc ok=1
        shift 4
        for interp in "" /bin/bash; do
            got="$(env "${envargs[@]}" $interp "$@")"
            rc=$?
            if [ "$rc" != "$want_rc" ]; then
                ok=0
            elif [ "$want_rc" = 0 ]; then
                [ "$got" = "$want" ] || ok=0
            else
                case "$got" in *"$want"*) ;; *) ok=0 ;; esac
            fi
            if [ "$ok" = 0 ]; then
                echo "FAIL: $id (${interp:-shebang})"
                echo "  want (exit $want_rc): $want"
                echo "  got  (exit $rc): $got"
                fails=$((fails + 1))
                return
            fi
        done
        echo "PASS: $id"
        passes=$((passes + 1))
    }
    split=(tmux split-window -t %9 -h -d -c "$tmp/w" --)
    # new-window cannot take a pane as -t, so pane resolves the pane's window first;
    # dry-run shows that lookup as a literal, copy-pasteable command substitution.
    winref="\$(tmux display-message -p -t %9 '#{window_id}')"
    qw() { printf 'tmux new-window -a -t %s %s' "$winref" "$(q "$@")"; }
    join() { printf '%s %s' "$1" "$2"; }

    # pane: claude mode
    check claude-prompt 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" "/mr:review 123 xhigh")")" -- "$tp" --dry-run /mr:review 123 xhigh
    check claude-prompt-literal 0 "tmux split-window -t %9 -h -d -c $(q "$tmp/w") -- sh -c $(q "$keep") pane env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION claude /mr:review\\ 123\\ xhigh" -- "$tp" --dry-run /mr:review 123 xhigh
    check claude-effort 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --effort low)")" -- "$tp" --dry-run --low
    check bare 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}")")" -- "$tp" --dry-run
    check model 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --model opus)")" -- "$tp" --dry-run --opus
    check model-effort 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --effort low --model opus)")" -- "$tp" --dry-run --opus --low
    check claude-all-flags 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --effort max --model fable /x)")" -- "$tp" --max --fable --dry-run /x

    # pane: a leading `claude` is claude mode too, so its prompt needs no quotes
    check claude-word 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}")")" -- "$tp" --dry-run claude
    check claude-word-slash 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" "/mar 123")")" -- "$tp" --dry-run claude /mar 123
    check claude-word-quoted 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" "/mar 123")")" -- "$tp" --dry-run claude "/mar 123"
    check claude-word-prose 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" "fix the bug")")" -- "$tp" --dry-run claude fix the bug
    check claude-word-flags 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --effort low "/mar 123")")" -- "$tp" --dry-run --low claude /mar 123
    check claude-word-own-options 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --resume abc "a b")")" -- "$tp" --dry-run claude --resume abc "a b"
    check claude-word-dashdash 0 "$(q "${split[@]}" claude mcp list)" -- "$tp" --dry-run -- claude mcp list

    # pane: shell mode
    check shell-vi 0 "$(q "${split[@]}" vi "$HOME/Desktop/f.txt")" -- "$tp" --dry-run vi "$HOME/Desktop/f.txt"
    check dashdash-shell 0 "$(q "${split[@]}" env /usr/bin/top)" -- "$tp" --dry-run -- /usr/bin/top
    check shell-trailing-flag 0 "$(q "${split[@]}" htop --below)" -- "$tp" --dry-run htop --below
    check shell-metachars 0 "$(q "${split[@]}" echo 'a b' '$(x)' '\;')" -- "$tp" --dry-run echo 'a b' '$(x)' ';'

    # pane: --sh runs one shell string, then leaves a shell open in the pane
    wrap='unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION; trap : INT; sh -c "$1"; exec "${SHELL:-sh}"'
    check sh-string 0 "$(q "${split[@]}" sh -c "$wrap" pane 'a | b && c')" -- "$tp" --dry-run --sh 'a | b && c'
    check err-sh-empty 2 "pane: error: --sh needs one quoted command" -- "$tp" --dry-run --sh
    check err-sh-unquoted 2 "pane: error: --sh needs one quoted command" -- "$tp" --dry-run --sh a b
    check err-sh-effort 2 "pane: error: --low applies only to claude" -- "$tp" --dry-run --low --sh a

    # pane: a lone ^ opens nothing and tells the model how to launch the last suggestion
    caret() { env "${envargs[@]}" "$tp" "$@" | grep -cF "\"$tp\" $want_flags--sh '<command>'"; }
    want_flags=''
    check_eq() { if [ "$2" = "$3" ]; then echo "PASS: $1"; passes=$((passes + 1)); else echo "FAIL: $1 (want '$3', got '$2')"; fails=$((fails + 1)); fi; }
    check_eq caret "$(caret ^)" 1
    want_flags='--below --focus '
    check_eq caret-keeps-flags "$(caret --below --focus ^)" 1
    want_flags='--window --name a\ b '
    check_eq caret-quotes-flags "$(caret --window --name 'a b' ^)" 1
    check caret-not-alone 0 "$(q "${split[@]}" ^ x)" -- "$tp" --dry-run ^ x
    check caret-dashdash 0 "$(q "${split[@]}" env ^)" -- "$tp" --dry-run -- ^

    # pane: layout and focus
    check below 0 "$(q tmux split-window -t %9 -v -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run --below htop
    for flag in --below --south; do
        check "place$flag" 0 "$(q tmux split-window -t %9 -v -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run "$flag" htop
    done
    for flag in --above --north; do
        check "place$flag" 0 "$(q tmux split-window -t %9 -v -b -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run "$flag" htop
    done
    for flag in --right --east; do
        check "place$flag" 0 "$(q "${split[@]}" env htop)" -- "$tp" --dry-run "$flag" htop
    done
    for flag in --left --west; do
        check "place$flag" 0 "$(q tmux split-window -t %9 -h -b -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run "$flag" htop
    done
    check place-alias-repeat 0 "$(q tmux split-window -t %9 -v -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run --south --below htop
    check window 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}" /x)")" -- "$tp" --dry-run --window /x
    check window-name 0 "$(join "$(qw -d -c "$tmp/w" -n r --)" "$(q "${claude[@]}" /x)")" -- "$tp" --dry-run --window --name r /x
    check window-name-shell 0 "$(qw -d -c "$tmp/w" -n ed -- vi f.txt)" -- "$tp" --dry-run --window --name ed vi f.txt
    check focus 0 "$(join "$(q tmux split-window -t %9 -h -c "$tmp/w" --)" "$(q "${claude[@]}")")" -- "$tp" --dry-run --focus
    check focus-window 0 "$(join "$(qw -c "$tmp/w" --)" "$(q "${claude[@]}")")" -- "$tp" --dry-run --window --focus

    # pane: starting directory (git prints the physical root, hence pwd -P)
    git init -q "$tmp/repo"
    git -C "$tmp/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m x
    git -C "$tmp/repo" worktree add -q "$tmp/repo/.worktrees/wt"
    mkdir -p "$tmp/repo/a/b" "$tmp/repo/.worktrees/wt/c"
    repo="$(cd "$tmp/repo" && pwd -P)"
    cd "$tmp/repo/a/b"
    check dir-subdir-opens-root 0 "$(q tmux split-window -t %9 -h -d -c "$repo" -- env htop)" -- "$tp" --dry-run htop
    check dir-window-opens-root 0 "$(qw -d -c "$repo" -- vi f)" -- "$tw" --dry-run --new -- vi f
    check dir-here 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/repo/a/b" -- env htop)" -- "$tp" --dry-run --here htop
    check dir-window-here 0 "$(qw -d -c "$tmp/repo/a/b" -- vi f)" -- "$tw" --dry-run --new --here -- vi f
    has_here() { env "${envargs[@]}" "$tp" "$@" | grep -c -- 'add --here right before' || true; }
    check_eq dir-caret-subdir "$(has_here ^)" 1
    check_eq dir-caret-here "$(has_here --here ^)" 0
    cd "$tmp/repo"
    check_eq dir-caret-root "$(has_here ^)" 0
    check dir-at-root 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/repo" -- env htop)" -- "$tp" --dry-run htop
    cd "$tmp/repo/.worktrees/wt/c"
    check dir-worktree-root 0 "$(q tmux split-window -t %9 -h -d -c "$repo/.worktrees/wt" -- env htop)" -- "$tp" --dry-run htop
    cd "$tmp/other"
    check dir-outside-git 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/other" -- env htop)" -- "$tp" --dry-run htop
    cd "$tmp/w"

    # pane: tmux must not reinterpret a trailing `;` or any `#` format
    check claude-semicolon 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" '/x foo\;')")" -- "$tp" --dry-run /x 'foo;'
    check name-hash 0 "$(qw -d -c "$tmp/w" -n 'n#{l:##}S' -- vi f)" -- "$tp" --dry-run --window --name 'n#S' vi f

    # pane: errors
    check err-single-dash 2 "pane: error: unknown flag -h" -- "$tp" --dry-run -h
    check err-effort-shell 2 "pane: error: --low applies only to claude (payload 'vi' is a shell command)" -- "$tp" --dry-run --low vi x
    check err-model-shell 2 "pane: error: --opus applies only to claude" -- "$tp" --dry-run --opus -- /usr/bin/top
    check err-unknown-flag 2 "pane: error: unknown flag --x" -- "$tp" --dry-run --x
    check err-unknown-flag-usage 2 "usage: pane" -- "$tp" --bogus
    check err-name-without-window 2 "pane: error: --name requires --window" -- "$tp" --dry-run --name r /x
    check err-name-no-value 2 "pane: error: --name needs a value" -- "$tp" --dry-run --window --name
    check err-name-flag-value 2 "pane: error: --name needs a value" -- "$tp" --dry-run --window --name --focus
    check err-dashdash-empty 2 "pane: error: -- needs a shell command after it" -- "$tp" --dry-run --
    check err-below-window 2 "pane: error: --below and --window cannot be combined" -- "$tp" --dry-run --below --window
    check err-north-south 2 "pane: error: --north and --south cannot be combined" -- "$tp" --dry-run --north --south
    check err-right-window 2 "pane: error: --right and --window cannot be combined" -- "$tp" --dry-run --right --window
    envargs=(-u TMUX_PANE)
    check err-caret-outside-tmux 2 "pane: error: not inside tmux" -- "$tp" ^
    check err-outside-tmux 2 "pane: error: not inside tmux" -- "$tp" --dry-run --low
    envargs=(TMUX_PANE=)
    check err-empty-pane 2 "pane: error: not inside tmux" -- "$tp" --dry-run
    envargs=(TMUX_PANE=%9)

    # window
    check win-rename 0 "$(q tmux rename-window -t %9 -- reviews)" -- "$tw" --dry-run --rename reviews
    check win-new-bare 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}")")" -- "$tw" --dry-run --new
    check win-new-name 0 "$(join "$(qw -d -c "$tmp/w" -n rev --)" "$(q "${claude[@]}")")" -- "$tw" --dry-run --new rev
    check win-new-claude 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}" "/mr:review 9")")" -- "$tw" --dry-run --new /mr:review 9
    check win-new-name-claude 0 "$(join "$(qw -d -c "$tmp/w" -n rev --)" "$(q "${claude[@]}" --effort low "/mr:review 9")")" -- "$tw" --dry-run --new rev --low /mr:review 9
    check win-new-name-shell 0 "$(qw -d -c "$tmp/w" -n edit -- vi f.txt)" -- "$tw" --dry-run --new edit vi f.txt
    check win-new-dashdash 0 "$(qw -d -c "$tmp/w" -- vi f.txt)" -- "$tw" --dry-run --new -- vi f.txt
    check win-new-claude-word 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}" "/mar 123")")" -- "$tw" --dry-run --new claude /mar 123
    check win-new-name-claude-word 0 "$(join "$(qw -d -c "$tmp/w" -n rev --)" "$(q "${claude[@]}" "/mar 123")")" -- "$tw" --dry-run --new rev claude /mar 123
    check win-err-noargs 2 "window: error: no action given" -- "$tw"
    check win-err-unknown 2 "window: error: unknown flag --bogus" -- "$tw" --bogus
    check win-err-rename-noname 2 "window: error: --rename needs a name" -- "$tw" --dry-run --rename
    envargs=(-u TMUX_PANE)
    check win-err-outside-tmux 2 "window: error: not inside tmux" -- "$tw" --dry-run --rename x
    envargs=(TMUX_PANE=%9)

    echo "test-dry-run: $passes passed, $fails failed"
    [ "$fails" = 0 ]

# Real targeting and cwd on a throwaway tmux server (own -L socket; never the user's server).
test-integration:
    #!/usr/bin/env bash
    set -uo pipefail
    if ! command -v tmux >/dev/null 2>&1; then
        echo "FAIL: tmux-missing"
        exit 1
    fi
    tp="{{ root }}/bin/pane"
    tw="{{ root }}/bin/window"
    sock="claude-tmux-test-$$"
    tmp="$(mktemp -d)"
    mkdir -p "$tmp/sub"
    trap 'tmux -L "$sock" kill-server 2>/dev/null; rm -rf "$tmp"' EXIT
    t() { tmux -L "$sock" "$@"; }
    # Fake claude that exits at once, so the remain-on-exit pane is observable.
    mkdir -p "$tmp/bin"
    printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/claude"
    chmod +x "$tmp/bin/claude"
    # New panes take PATH from the invoking client, so export it for every pane call.
    export PATH="$tmp/bin:$PATH"
    t -f /dev/null new-session -d -x 200 -y 50 -c "$tmp"
    TMUX="$(t display -p '#{socket_path}'),0,0"
    export TMUX
    unset TMUX_PANE
    p0="$(t list-panes -a -F '#{pane_id}' | head -1)"
    w0="$(t display -p -t "$p0" '#{window_id}')"
    t new-window -c "$tmp"
    w1="$(t display -p '#{window_id}')"
    fails=0 passes=0
    assert() {
        if [ "$2" = "$3" ]; then
            echo "PASS: $1"
            passes=$((passes + 1))
        else
            echo "FAIL: $1 (want '$3', got '$2')"
            fails=$((fails + 1))
        fi
    }
    real_sub="$(cd -P "$tmp/sub" && pwd -P)"
    git init -q "$tmp/repo#S"
    mkdir -p "$tmp/repo#S/deep"

    (cd "$tmp/sub" && TMUX_PANE=$p0 "$tp" sleep 300) || echo "FAIL: pane exited $?"
    sleep 0.5
    assert split-count "$(t list-panes -t "$w0" | wc -l | tr -d ' ')" 2
    assert other-window-untouched "$(t list-panes -t "$w1" | wc -l | tr -d ' ')" 1
    new="$(t list-panes -t "$w0" -F '#{pane_id}' | grep -vx "$p0" | head -1)"
    assert split-cwd "$(cd -P "$(t display -p -t "$new" '#{pane_current_path}')" && pwd -P)" "$real_sub"
    assert split-command "$(t display -p -t "$new" '#{pane_current_command}')" sleep
    assert focus-unchanged "$(t display -p '#{window_id}')/$(t display -p -t "$w0" '#{pane_id}')" "$w1/$p0"

    (cd "$tmp/sub" && TMUX_PANE=$p0 "$tp" --below sleep 300) >/dev/null || echo "FAIL: pane --below exited $?"
    sleep 0.5
    below="$(t list-panes -t "$w0" -F '#{pane_id}' | grep -vx "$p0" | grep -vx "$new" | head -1)"
    top0="$(t display -p -t "$p0" '#{pane_top}')"
    topb="$(t display -p -t "$below" '#{pane_top}')"
    assert below "$([ -n "$below" ] && [ "$topb" -gt "$top0" ] && echo yes || echo no)" yes

    # --above and --left put the new pane before the current one, without moving focus.
    for side in above:pane_top left:pane_left; do
        old="$(t list-panes -t "$w0" -F '#{pane_id}')"
        TMUX_PANE=$p0 "$tp" "--${side%:*}" sleep 300 >/dev/null || echo "FAIL: pane --${side%:*} exited $?"
        added="$(t list-panes -t "$w0" -F '#{pane_id}' | grep -vxF "$old")"
        at0="$(t display -p -t "$p0" "#{${side#*:}}")"
        at="$(t display -p -t "$added" "#{${side#*:}}")"
        assert "${side%:*}" "$([ -n "$added" ] && [ "$at" -lt "$at0" ] && echo yes || echo no)" yes
        assert "${side%:*}-focus-unchanged" "$(t display -p -t "$w0" '#{pane_id}')" "$p0"
        t kill-pane -t "$added"
    done

    TMUX_PANE=$p0 "$tw" --rename renamed >/dev/null || echo "FAIL: window --rename exited $?"
    assert rename "$(t display -p -t "$w0" '#{window_name}')" renamed

    (cd "$tmp/sub" && TMUX_PANE=$p0 "$tw" --new w3 -- sleep 300) >/dev/null || echo "FAIL: window --new exited $?"
    assert new-window "$(t list-windows -F '#{window_name}' | grep -cx w3)" 1
    assert new-window-after-current "$(t display -p -t w3 '#{window_index}')" "$(( $(t display -p -t "$w0" '#{window_index}') + 1 ))"

    assert shell-pane-not-kept "$(t display -p -t "$new" '#{remain-on-exit}')" off

    out="$(TMUX_PANE=$p0 "$tp" /x)" || echo "FAIL: pane claude exited $?"
    assert claude-output "$out" "pane: opened claude in new split: claude /x"
    out="$(TMUX_PANE=$p0 "$tp" --window --name flags --low --opus /x y)"
    assert claude-output-flags "$out" "pane: opened claude in new window: claude --effort low --model opus /x y"
    sleep 0.5
    dead="$(t list-panes -t "$w0" -F '#{pane_id} #{pane_dead} #{remain-on-exit}' | grep ' 1 on$' | wc -l | tr -d ' ')"
    assert claude-pane-kept-after-exit "$dead" 1

    out="$(TMUX_PANE=$p0 "$tw" --new cw)" || echo "FAIL: window --new claude exited $?"
    sleep 0.5
    assert claude-window-kept-after-exit "$(t display -p -t cw '#{pane_dead} #{remain-on-exit}')" "1 on"

    # A claude that exits at once must never lose its pane; repeat, since this was a race.
    kept=0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        TMUX_PANE=$p0 "$tp" --window --name race /x >/dev/null 2>&1 || true
        sleep 0.2
        [ "$(t display -p -t race '#{window_name} #{pane_dead}' 2>/dev/null)" = "race 1" ] && kept=$((kept + 1))
        t kill-window -t race 2>/dev/null
    done
    assert claude-fast-exit-kept "$kept" 10

    TMUX_PANE=$p0 "$tp" --window --name semi -- sleep 300 ';' set -g @hit yes >/dev/null 2>&1 || true
    assert semicolon-not-a-tmux-command "$(t show -gqv @hit)" ""

    # --sh: pipes and quotes work, the echo is verbatim, and exit or ctrl-c leaves a shell open.
    cmd="echo \"it's\" | tr a-z A-Z >'$tmp/sh-out'; exit 3"
    out="$(TMUX_PANE=$p0 "$tp" --window --name shk --sh "$cmd")"
    assert sh-output-verbatim "$out" "pane: opened shell in new window: $cmd"
    TMUX_PANE=$p0 "$tp" --window --name shc --sh 'sleep 300' >/dev/null
    sleep 1
    assert sh-ran "$(cat "$tmp/sh-out" 2>/dev/null)" "IT'S"
    assert sh-pane-open-after-exit "$(t display -p -t shk '#{pane_dead}' 2>/dev/null)" 0
    t send-keys -t shc C-c
    sleep 1
    assert sh-pane-open-after-interrupt "$(t list-panes -t shc -F '#{pane_dead} #{pane_current_command}' 2>/dev/null | grep -vc sleep)" 1

    mkdir -p "$tmp/My App" "$tmp/a#Sb"
    printf '#!/bin/sh\ntouch "%s/ran"\n' "$tmp" >"$tmp/My App/x"
    chmod +x "$tmp/My App/x"
    TMUX_PANE=$p0 "$tp" --window -- "$tmp/My App/x" >/dev/null
    sleep 0.5
    assert one-word-payload-not-split "$([ -e "$tmp/ran" ] && echo yes || echo no)" yes

    (cd "$tmp/a#Sb" && TMUX_PANE=$p0 "$tp" --window --name 'h#S' sleep 300) >/dev/null
    sleep 0.5
    assert hash-cwd-and-name "$(t list-windows -F '#{window_name} #{b:pane_current_path}' | grep -cxF 'h#S a#Sb')" 1

    (cd "$tmp/repo#S/deep" && TMUX_PANE=$p0 "$tp" --window --name rooted sleep 300) >/dev/null
    (cd "$tmp/repo#S/deep" && TMUX_PANE=$p0 "$tp" --window --name here --here sleep 300) >/dev/null
    sleep 0.5
    assert subdir-opens-at-root "$(t display -p -t rooted '#{b:pane_current_path}')" 'repo#S'
    assert here-opens-in-subdir "$(t display -p -t here '#{b:pane_current_path}')" deep

    for n in 'fix #S bug' '-foo' 'semi;'; do
        TMUX_PANE=$p0 "$tw" --rename "$n" >/dev/null 2>&1 || true
        assert "rename-literal $n" "$(t display -p -t "$w0" '#{window_name}')" "$n"
    done

    before="$(t list-windows | wc -l)"
    rc=0
    out="$(TMUX_PANE=%999 "$tp" --window sleep 300)" || rc=$?
    assert dead-pane-window-exit "$rc" 2
    assert dead-pane-window-none-opened "$(t list-windows | wc -l)" "$before"

    echo "test-integration: $passes passed, $fails failed"
    [ "$fails" = 0 ]

# shellcheck the scripts (fails if shellcheck is missing)
lint:
    #!/usr/bin/env bash
    set -eEuo pipefail
    command -v shellcheck >/dev/null || { echo "lint: shellcheck not installed (brew install shellcheck)" >&2; exit 1; }
    shellcheck "{{ root }}"/bin/*
