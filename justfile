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
    # claude panes set remain-on-exit before claude starts, so that only a failure keeps them.
    keep='tmux set-option -p -t "$TMUX_PANE" remain-on-exit failed; exec "$@"'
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
    check shell-vi 0 "$(q "${split[@]}" vi "$HOME/Desktop/f.txt")" -- "$tp" --dry-run -- vi "$HOME/Desktop/f.txt"
    check dashdash-shell 0 "$(q "${split[@]}" env /usr/bin/top)" -- "$tp" --dry-run -- /usr/bin/top
    check shell-trailing-flag 0 "$(q "${split[@]}" htop --below)" -- "$tp" --dry-run -- htop --below
    check shell-metachars 0 "$(q "${split[@]}" echo 'a b' '$(x)' '\;')" -- "$tp" --dry-run -- echo 'a b' '$(x)' ';'

    # pane: --sh runs one shell string, then leaves a shell open in the pane
    wrap='unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION; trap : INT; sh -c "$1"; exec "${SHELL:-sh}"'
    check sh-string 0 "$(q "${split[@]}" sh -c "$wrap" pane 'a | b && c')" -- "$tp" --dry-run --sh 'a | b && c'
    # A bare --sh opens just a shell.
    # shellcheck disable=SC2016 # expanded by the pane's sh, not here
    just_shell='unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION; exec "${SHELL:-sh}"'
    check sh-bare 0 "$(q "${split[@]}" sh -c "$just_shell" pane)" -- "$tp" --dry-run --sh
    check err-sh-bare-effort 2 "pane: error: --low applies only to claude (payload '--sh' is a shell command)" -- "$tp" --dry-run --low --sh
    check err-sh-empty 2 "pane: error: --sh needs one quoted command" -- "$tp" --dry-run --sh ''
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
    check caret-not-alone 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" '^ x')")" -- "$tp" --dry-run ^ x
    check caret-dashdash 0 "$(q "${split[@]}" env ^)" -- "$tp" --dry-run -- ^

    # pane: plain text is a prompt. A single word gets a trailing space, or claude would take
    # words like `update` as a subcommand.
    check plain-prompt 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --effort low "fix the failing test")")" -- "$tp" --dry-run --low fix the failing test
    check plain-one-word 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" "update ")")" -- "$tp" --dry-run update

    # pane: layout and focus
    check below 0 "$(q tmux split-window -t %9 -v -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run --below -- htop
    for flag in --below --south; do
        check "place$flag" 0 "$(q tmux split-window -t %9 -v -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run "$flag" -- htop
    done
    for flag in --above --north; do
        check "place$flag" 0 "$(q tmux split-window -t %9 -v -b -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run "$flag" -- htop
    done
    for flag in --right --east; do
        check "place$flag" 0 "$(q "${split[@]}" env htop)" -- "$tp" --dry-run "$flag" -- htop
    done
    for flag in --left --west; do
        check "place$flag" 0 "$(q tmux split-window -t %9 -h -b -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run "$flag" -- htop
    done
    check place-alias-repeat 0 "$(q tmux split-window -t %9 -v -d -c "$tmp/w" -- env htop)" -- "$tp" --dry-run --south --below -- htop
    check window 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}" /x)")" -- "$tp" --dry-run --window /x
    check window-name 0 "$(join "$(qw -d -c "$tmp/w" -n r --)" "$(q "${claude[@]}" --name r /x)")" -- "$tp" --dry-run --window --name r /x
    check split-name 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --effort low --model opus --name 'a b' /x)")" -- "$tp" --dry-run --name 'a b' --low --opus /x
    check split-name-bare 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --name r)")" -- "$tp" --dry-run --name r
    check split-name-own-options 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --name r --resume)")" -- "$tp" --dry-run --name r claude --resume
    # Only tmux expands formats, so claude gets the name unescaped.
    check window-name-claude-hash 0 "$(join "$(qw -d -c "$tmp/w" -n 'n#{l:##}S' --)" "$(q "${claude[@]}" --name 'n#S' /x)")" -- "$tp" --dry-run --window --name 'n#S' /x
    check window-name-shell 0 "$(qw -d -c "$tmp/w" -n ed -- vi f.txt)" -- "$tp" --dry-run --window --name ed -- vi f.txt
    check focus 0 "$(join "$(q tmux split-window -t %9 -h -c "$tmp/w" --)" "$(q "${claude[@]}")")" -- "$tp" --dry-run --focus
    check focus-window 0 "$(join "$(qw -c "$tmp/w" --)" "$(q "${claude[@]}")")" -- "$tp" --dry-run --window --focus

    # pane: starting directory (git prints the physical root, hence pwd -P)
    git init -q "$tmp/repo"
    git -C "$tmp/repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m x
    git -C "$tmp/repo" worktree add -q "$tmp/repo/.worktrees/wt"
    mkdir -p "$tmp/repo/a/b" "$tmp/repo/.worktrees/wt/c"
    repo="$(cd "$tmp/repo" && pwd -P)"
    cd "$tmp/repo/a/b"
    check dir-subdir-opens-root 0 "$(q tmux split-window -t %9 -h -d -c "$repo" -- env htop)" -- "$tp" --dry-run -- htop
    check dir-window-opens-root 0 "$(qw -d -c "$repo" -- vi f)" -- "$tw" --dry-run -- vi f
    check dir-here 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/repo/a/b" -- env htop)" -- "$tp" --dry-run --here -- htop
    check dir-window-here 0 "$(qw -d -c "$tmp/repo/a/b" -- vi f)" -- "$tw" --dry-run --here -- vi f
    has_here() { env "${envargs[@]}" "$tp" "$@" | grep -c -- 'add --here right before' || true; }
    check_eq dir-caret-subdir "$(has_here ^)" 1
    check_eq dir-caret-here "$(has_here --here ^)" 0
    cd "$tmp/repo"
    check_eq dir-caret-root "$(has_here ^)" 0
    check dir-at-root 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/repo" -- env htop)" -- "$tp" --dry-run -- htop
    cd "$tmp/repo/.worktrees/wt/c"
    check dir-worktree-opens-main 0 "$(q tmux split-window -t %9 -h -d -c "$repo" -- env htop)" -- "$tp" --dry-run -- htop
    check dir-worktree-flag 0 "$(q tmux split-window -t %9 -h -d -c "$repo/.worktrees/wt" -- env htop)" -- "$tp" --dry-run --worktree -- htop
    check dir-window-worktree-flag 0 "$(qw -d -c "$repo/.worktrees/wt" -- vi f)" -- "$tw" --dry-run --worktree -- vi f
    check dir-worktree-here 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/repo/.worktrees/wt/c" -- env htop)" -- "$tp" --dry-run --here -- htop
    check err-here-worktree 2 "pane: error: --here and --worktree cannot be combined" -- "$tp" --dry-run --here --worktree
    check_eq dir-caret-worktree "$(has_here ^)" 1
    # With a bare main repository there is no main checkout, so the worktree is all there is.
    git clone -q --bare "$tmp/repo" "$tmp/bare.git"
    git -C "$tmp/bare.git" worktree add -q "$tmp/bare-wt" 2>/dev/null
    cd "$tmp/bare-wt"
    check dir-worktree-of-bare 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/bare-wt" -- env htop)" -- "$tp" --dry-run -- htop
    cd "$tmp/repo"
    check dir-worktree-flag-in-main 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/repo" -- env htop)" -- "$tp" --dry-run --worktree -- htop
    cd "$tmp/other"
    check dir-outside-git 0 "$(q tmux split-window -t %9 -h -d -c "$tmp/other" -- env htop)" -- "$tp" --dry-run -- htop
    cd "$tmp/w"

    # pane: tmux must not reinterpret a trailing `;` or any `#` format
    check claude-semicolon 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" '/x foo\;')")" -- "$tp" --dry-run /x 'foo;'
    check name-hash 0 "$(qw -d -c "$tmp/w" -n 'n#{l:##}S' -- vi f)" -- "$tp" --dry-run --window --name 'n#S' -- vi f

    # pane: errors
    check err-single-dash 2 "pane: error: unknown flag -h" -- "$tp" --dry-run -h
    check err-effort-shell 2 "pane: error: --low applies only to claude (payload 'vi' is a shell command)" -- "$tp" --dry-run --low -- vi x
    check err-model-shell 2 "pane: error: --opus applies only to claude" -- "$tp" --dry-run --opus -- /usr/bin/top
    check err-unknown-flag 2 "pane: error: unknown flag --x" -- "$tp" --dry-run --x
    check err-unknown-flag-usage 2 "usage: pane" -- "$tp" --bogus
    check err-split-name-program 2 "pane: error: --name requires --window or claude" -- "$tp" --dry-run --name r -- vi f
    check err-split-name-sh 2 "pane: error: --name requires --window or claude" -- "$tp" --dry-run --name r --sh ls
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
    check win-new-bare 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}")")" -- "$tw" --dry-run
    check win-new-name 0 "$(join "$(qw -d -c "$tmp/w" -n rev --)" "$(q "${claude[@]}" --name rev)")" -- "$tw" --dry-run --name rev
    check win-new-claude 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}" "/mr:review 9")")" -- "$tw" --dry-run /mr:review 9
    check win-new-name-claude 0 "$(join "$(qw -d -c "$tmp/w" -n rev --)" "$(q "${claude[@]}" --effort low --name rev "/mr:review 9")")" -- "$tw" --dry-run --name rev --low /mr:review 9
    check win-new-name-shell 0 "$(qw -d -c "$tmp/w" -n edit -- vi f.txt)" -- "$tw" --dry-run --name edit -- vi f.txt
    check win-new-claude-word 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}" "/mar 123")")" -- "$tw" --dry-run claude /mar 123
    check win-new-name-claude-word 0 "$(join "$(qw -d -c "$tmp/w" -n rev --)" "$(q "${claude[@]}" --name rev "/mar 123")")" -- "$tw" --dry-run --name rev claude /mar 123
    check win-err-unknown 2 "pane: error: unknown flag --bogus" -- "$tw" --bogus
    for args in "" "fix it" "/x 1" "claude fix it" "--low fix it" "--name rev fix it" "--focus --here -- vi f" "--sh" "claude --resume" "--worktree"; do
        # shellcheck disable=SC2086
        check "win-same-as-pane: $args" 0 "$(env TMUX_PANE=%9 "$tp" --dry-run --window $args)" -- "$tw" --dry-run $args
    done
    check win-err-split 2 "pane: error: --window and --below cannot be combined" -- "$tw" --dry-run --below
    check win-err-new 2 "window: error: --new was removed" -- "$tw" --dry-run --new rev
    check win-err-rename-noname 2 "window: error: --rename needs a name" -- "$tw" --dry-run --rename
    envargs=(-u TMUX_PANE)
    check win-err-outside-tmux 2 "window: error: not inside tmux" -- "$tw" --dry-run --rename x
    envargs=(TMUX_PANE=%9)

    # --raw: the command files send their arguments as text on stdin. Ordinary payloads must
    # expand as they did on the command line, in the user's shell.
    # feed <script> <text> [args...]: run <script> with <text> on stdin, as check_raw and has need it
    feed() { local s=$1 text=$2; shift 2; [ "${1:-}" != --raw ] || text+=$'\nCLAUDE_TMUX_ARGS_COMPLETE'; printf '%s\n' "$text" | env "${envargs[@]}" SHELL=/bin/zsh $interp "$s" "$@"; }
    # check_raw <id> <exit> <stdout, or a substring when exit != 0> <script> <text> [args, default --raw]
    check_raw() {
        local id=$1 want_rc=$2 want=$3 script=$4 text=$5 interp got rc ok=1
        shift 5
        [ $# -gt 0 ] || set -- --raw
        for interp in "" /bin/bash; do
            rc=0
            got="$(feed "$script" "$text" "$@" 2>/dev/null)" || rc=$?
            [ "$rc" = "$want_rc" ] || ok=0
            if [ "$want_rc" = 0 ]; then [ "$got" = "$want" ] || ok=0; else case "$got" in *"$want"*) ;; *) ok=0 ;; esac; fi
            [ "$ok" = 1 ] || break
        done
        check_eq "$id" "$ok${got:+$([ "$ok" = 1 ] || printf ' exit %s: %s' "$rc" "$got")}" 1
    }
    # has <id> <script> <text> <substring...>: --raw exits 0 and prints every substring
    has() {
        local id=$1 script=$2 text=$3 interp got sub missing=''
        shift 3
        for interp in "" /bin/bash; do
            got="$(feed "$script" "$text" --raw 2>/dev/null)" || missing+="[exit $?]"
            for sub in "$@"; do case "$got" in *"$sub"*) ;; *) missing+="[$sub]" ;; esac; done
        done
        check_eq "$id" "$missing" ""
    }
    touch g1.txt g2.txt
    bare="$(join "$(q "${split[@]}")" "$(q "${claude[@]}")")"
    check_raw raw-tilde 0 "$(q "${split[@]}" vi "$HOME/f.txt")" "$tp" '--dry-run -- vi ~/f.txt'
    check_raw raw-glob 0 "$(q "${split[@]}" vi g1.txt g2.txt)" "$tp" '--dry-run -- vi g*.txt'
    check_raw raw-glob-no-match 1 "" "$tp" '--dry-run -- vi nope*.txt'
    check_raw raw-single-quotes 0 "$(q "${split[@]}" echo 'a  b')" "$tp" "--dry-run -- echo 'a  b'"
    check_raw raw-double-quotes 0 "$(q "${split[@]}" echo "$HOME x")" "$tp" '--dry-run -- echo "$HOME x"'
    check_raw raw-sh 0 "$(q "${split[@]}" sh -c "$wrap" pane 'a | b && c')" "$tp" "--dry-run --sh 'a | b && c'"
    check_raw raw-sh-bare 0 "$(q "${split[@]}" sh -c "$just_shell" pane)" "$tp" "--dry-run --sh"
    check_raw raw-dashdash 0 "$(q "${split[@]}" env /usr/bin/top)" "$tp" '--dry-run -- /usr/bin/top'
    check_raw raw-slash 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --effort low '/x 1')")" "$tp" '--dry-run --low /x 1'
    # Prompts and --sh commands are taken as typed: no quotes needed, and no shell here reads them.
    shell_line() { q "${split[@]}" sh -c "$wrap" pane "$1"; }
    prompt_line() { join "$(q "${split[@]}")" "$(q "${claude[@]}" "$1")"; }
    user='git worktree remove .worktrees/feat-layout-autosave && git branch -D feat/layout-autosave'
    check_raw raw-sh-unquoted 0 "$(shell_line "$user")" "$tp" "--dry-run --sh $user"
    check_raw raw-sh-program 0 "$(shell_line 'vi notes.txt')" "$tp" '--dry-run --sh vi notes.txt'
    check_raw raw-sh-pipe 0 "$(shell_line 'just test | tail')" "$tp" '--dry-run --sh just test | tail'
    check_raw raw-sh-operators 0 "$(shell_line 'a "b c"; touch ran > $(touch ran) & touch ran')" "$tp" '--dry-run --sh a "b c"; touch ran > $(touch ran) & touch ran'
    check_raw raw-sh-double-quoted 0 "$(shell_line 'a | b')" "$tp" '--dry-run --sh "a | b"'
    check_raw raw-sh-escaped-quote 0 "$(shell_line "echo 'x' | cat")" "$tp" "--dry-run --sh 'echo '\\''x'\\'' | cat'"
    check_raw raw-sh-partly-quoted 0 "$(shell_line "'a b' c 'd'")" "$tp" "--dry-run --sh 'a b' c 'd'"
    check_raw raw-err-sh-empty 2 "pane: error: --sh needs one quoted command" "$tp" "--dry-run --sh ''"
    check_raw raw-window-sh 0 "$(qw -d -c "$tmp/w" -n logs -- sh -c "$wrap" pane 'a | b')" "$tw" '--dry-run --name logs --sh a | b'
    for text in "--sh vi notes.txt" "--sh 'vi notes.txt'"; do
        check_raw "raw-window-sh: $text" 0 "$(qw -d -c "$tmp/w" -- sh -c "$wrap" pane 'vi notes.txt')" "$tw" "--dry-run $text"
    done
    plain="don't stop; fix a > b & \$(touch ran) \`touch ran\` *?"
    check_raw raw-plain 0 "$(prompt_line "$plain")" "$tp" "--dry-run $plain"
    check_raw raw-plain-claude 0 "$(prompt_line "$plain")" "$tp" "--dry-run claude $plain"
    # /window takes whatever /pane takes.
    for text in "" "$plain" "claude $plain" "/x $plain" '"fix it"' "is a < b" "^ x" "claude --resume 'a b'" \
        "--low $plain" "--name 'a b' $plain" "--sh a | b && c" "--sh" "-- vi g*.txt" "< /x:goal $plain"; do
        check_raw "raw-window-same-as-pane: $text" 0 "$(interp='' feed "$tp" "--dry-run --window $text" --raw)" "$tw" "--dry-run $text"
    done
    # Without --dry-run, nothing precedes the marker line; pane gets as far as looking for tmux.
    envargs=(TMUX_PANE=)
    for text in "" "  " "fix it"; do
        check_raw "raw-window-no-options: '$text'" 2 "pane: error: not inside tmux" "$tw" "$text"
    done
    envargs=(TMUX_PANE=%9)
    has raw-window-caret "$tw" '^' 'pane: ^ means' "\"$tp\" --window --sh '<command>'"
    has raw-window-caret-options "$tw" '--focus --name rev ^' "\"$tp\" --window --focus --name rev --sh '<command>'"
    check_raw raw-window-err-new 2 "window: error: --new was removed" "$tw" "--new rev $plain"
    check_raw raw-window-err-new-dry 2 "window: error: --new was removed" "$tw" "--dry-run --new"
    check_raw raw-plain-slash 0 "$(prompt_line "/x $plain")" "$tp" "--dry-run /x $plain"
    check_raw raw-plain-quoted 0 "$(prompt_line "fix it")" "$tp" '--dry-run "fix it"'
    check_raw raw-plain-later-lt 0 "$(prompt_line "is a < b")" "$tp" '--dry-run is a < b'
    check_raw raw-plain-caret 0 "$(prompt_line "^ x")" "$tp" '--dry-run ^ x'
    check_raw raw-claude-options 0 "$(join "$(q "${split[@]}")" "$(q "${claude[@]}" --resume 'a b')")" "$tp" "--dry-run claude --resume 'a b'"
    check_raw raw-err-too-long 2 "pane: error: the prompt is too long for tmux" "$tp" "--dry-run $(printf 'x %013000d' 0)"
    check_eq raw-nothing-ran "$(find "$tmp" -name ran)" ""
    check_raw raw-options-only 0 "$bare" "$tp" '--dry-run'
    # The extra shell must not reread startup files: they could reorder the PATH a pane inherits.
    printf 'PATH=/usr/bin:/bin\necho startup-file-read\n' >"$tmp/.zshenv"
    envargs=(TMUX_PANE=%9 ZDOTDIR="$tmp")
    check_raw raw-no-startup-files 0 "$bare" "$tp" '--dry-run'
    check_raw raw-window-no-startup-files 0 "$(q tmux rename-window -t %9 -- x)" "$tw" '--dry-run --rename x'
    envargs=(TMUX_PANE=%9)
    check_raw raw-error 2 "pane: error: unknown flag --bogus" "$tp" '--bogus'
    has raw-caret "$tp" '--below ^' 'pane: ^ means' "\"$tp\" --below --sh '<command>'"
    check_raw raw-window-rename 0 "$(q tmux rename-window -t %9 -- 'my win')" "$tw" "--dry-run --rename my win"
    check_raw raw-window-new 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}")")" "$tw" '--dry-run '
    check_raw raw-window-name 0 "$(qw -d -c "$tmp/w" -n edit -- vi "$HOME/f")" "$tw" '--dry-run --name edit -- vi ~/f'
    check_raw raw-window-quoted-name 0 "$(qw -d -c "$tmp/w" -n 'a b' -- vi f)" "$tw" "--dry-run --name 'a b' -- vi f"
    check_raw raw-window-slash 0 "$(join "$(qw -d -c "$tmp/w" --)" "$(q "${claude[@]}" '/x 1')")" "$tw" '--dry-run /x 1'

    # pane: `<` and --handoff open nothing; they tell the model what to write and how to launch it.
    # The text must come back exactly, and nothing in it may run.
    awkward="don't \"quote\"; \$(touch ran) \`touch ran\` * ~ a < b > c # d \\ e & f | g
    second line'"
    git init -q "$tmp/h"
    mkdir "$tmp/h/sub"
    cd "$tmp/h"
    has prompt-request "$tp" '< do phase 2' 'pane: < means' 'do phase 2' "\"$tp\" --launch-prompt <<"
    has prompt-request-no-space "$tp" '<do phase 2' 'do phase 2' "\"$tp\" --launch-prompt <<"
    has prompt-split-name "$tp" "--name 'a b' < do it" "\"$tp\" --name a\\ b --launch-prompt <<"
    has prompt-request-flags "$tp" "--window --name 'a b' --focus --low < do it" "\"$tp\" --window --name a\\ b --focus --low --launch-prompt <<"
    has prompt-request-awkward "$tp" "--below < $awkward" "$awkward" "\"$tp\" --below --launch-prompt <<"
    has prompt-handoff "$tp" '--handoff run phase 2' 'pane: --handoff means' 'run phase 2' "\"$tp\" --launch-brief " '/.handoffs/'
    has prompt-handoff-flags "$tp" '--handoff --below --opus run it' "\"$tp\" --below --opus --launch-brief "
    has prompt-both "$tp" '--handoff < a short prompt' 'pane: --handoff means' 'a short prompt' "\"$tp\" --launch-both "
    has prompt-both-awkward "$tp" "--handoff < $awkward" "$awkward"
    brief_of() { sed -n "s/.*--launch-[a-z]* '\{0,1\}\([^' ]*\.handoffs\/[^' ]*\.md\).*/\1/p" | head -1; }
    interp=''
    brief="$(feed "$tp" "--handoff $awkward" --raw | brief_of)"
    check_eq prompt-handoff-text-kept "$(cat "$brief" 2>/dev/null)" "$awkward"
    check_eq prompt-handoff-ignored "$(git status --porcelain)" ""
    check_eq prompt-nothing-ran "$(find "$tmp" -name ran)" ""
    hsplit=(tmux split-window -t %9 -h -d -c "$tmp/h" --)
    pointer="Read the handoff brief from the launching session first: "
    check_raw prompt-launch 0 "$(join "$(q "${hsplit[@]}")" "$(q "${claude[@]}" "$awkward")")" "$tp" "$awkward" --dry-run --launch-prompt
    check_raw prompt-launch-dash 0 "$(join "$(q "${hsplit[@]}")" "$(q "${claude[@]}" $'\n- a')")" "$tp" '- a' --dry-run --launch-prompt
    check_raw prompt-launch-brief 0 "$(join "$(q "${hsplit[@]}")" "$(q "${claude[@]}" "$awkward"$'\n\n'"$pointer$brief")")" "$tp" 'the brief' --dry-run --launch-brief "$brief"
    check_raw prompt-launch-both 0 "$(join "$(q "${hsplit[@]}")" "$(q "${claude[@]}" "do it"$'\n\n'"$pointer$brief")")" "$tp" $'do it\n=====PANE-BRIEF=====\nthe brief' --dry-run --launch-both "$brief"
    check_raw prompt-err-launch-empty 2 "pane: error: --launch-prompt needs text on stdin" "$tp" '' --dry-run --launch-prompt
    check_raw prompt-err-launch-no-separator 2 "pane: error: --launch-both needs" "$tp" 'do it' --dry-run --launch-both "$brief"
    echo keep >"$tmp/h/notes.md"
    check_raw prompt-err-launch-path 2 "pane: error: not a handoff brief" "$tp" 'x' --launch-brief "$tmp/h/notes.md"
    check_raw prompt-err-launch-path-dots 2 "pane: error: not a handoff brief" "$tp" 'x' --launch-brief "$tmp/h/.handoffs/../notes.md"
    check_eq prompt-launch-path-untouched "$(cat "$tmp/h/notes.md")" keep
    check_raw prompt-err-too-long 2 "pane: error: the prompt is too long for tmux" "$tp" "$(printf '%013000d' 0)" --dry-run --launch-prompt
    check_raw prompt-err-handoff-too-long 2 "pane: error: the prompt is too long for tmux" "$tp" "--handoff $(printf '%013000d' 0)"
    for s in "$tp" "$tw"; do
        got="$(printf -- '< do it\n' | env TMUX_PANE=%9 "$s" --raw)"
        check_eq "prompt-err-cut-short-${s##*/}" "$?:$(grep -c 'pane: error: the text was cut short' <<<"$got")" 2:1
    done
    check_raw prompt-err-request-empty 2 "pane: error: < needs a request after it" "$tp" '--below < '
    for text in '--handoff' '--handoff --below' '--handoff ^' '--handoff -- vi x' "--handoff --sh 'a b'"; do
        check_raw "prompt-err-handoff: $text" 2 "pane: error: --handoff needs" "$tp" "$text"
    done
    check_raw prompt-err-handoff-empty-request 2 "pane: error: < needs a request after it" "$tp" '--handoff <'
    check_raw prompt-err-unknown-flag 2 "pane: error: unknown flag --bogus" "$tp" '--bogus < x'
    check_raw prompt-later-lt-is-ordinary 0 "$(q "${hsplit[@]}" echo '<' x)" "$tp" "--dry-run -- echo '<' x"
    # `< /command` is evaluated by the script; dry-run shows that step without running it.
    evaluated() { join "$(q "$@")" "$(q "${claude[@]}") \"\$(claude -p $(q "$cmd"))\""; }
    cmd="/x:goal it's \$(touch ran) a > b"
    check_raw prompt-command 0 "$(evaluated "${hsplit[@]}")" "$tp" "--dry-run < $cmd"
    check_raw prompt-command-window 0 "$(join "$(qw -d -c "$tmp/h" -n rev --)" "$(q "${claude[@]}" --name rev) \"\$(claude -p $(q "$cmd"))\"")" "$tw" "--dry-run --name rev < $cmd"
    has prompt-path-is-a-request "$tp" '--dry-run < /etc/hosts needs a new entry' 'pane: < means'
    has prompt-command-later-is-a-request "$tp" '--dry-run < run /x:goal' 'pane: < means'
    cd "$tmp/h/sub"
    has prompt-handoff-at-root "$tp" '--handoff run it' "$(cd "$tmp/h" && pwd -P)/.handoffs/"
    has prompt-start-dir "$tp" '< do it' "The new claude starts in $(cd "$tmp/h" && pwd -P), but you are in $tmp/h/sub."
    has prompt-handoff-here "$tp" '--here --handoff run it' "$tmp/h/sub/.handoffs/" ' --here --launch-brief '
    cd "$tmp/h"
    has prompt-window-request "$tw" '< do it' "\"$tp\" --window --launch-prompt <<"
    has prompt-window-request-name "$tw" "--name 'a b' --low < do it" "\"$tp\" --window --name a\\ b --low --launch-prompt <<"
    has prompt-window-handoff "$tw" '--handoff do it' "\"$tp\" --window --launch-brief "
    has prompt-window-handoff-name "$tw" '--name rev --handoff do it' "\"$tp\" --window --name rev --launch-brief "
    has prompt-window-both "$tw" '--handoff < do it' "\"$tp\" --window --launch-both "
    has prompt-window-both-name "$tw" '--name rev --handoff < do it' "\"$tp\" --window --name rev --launch-both "
    has prompt-window-awkward "$tw" "--name rev < $awkward" "$awkward"
    # A misread --name value would hand the request to the shell.
    evil='run $(touch ran)'
    has prompt-name-escaped "$tp" "--window --name my\\ win < $evil" "\"$tp\" --window --name my\\ win --launch-prompt <<" "$evil"
    has prompt-name-joined-quotes "$tp" "--window --name my' w'\"i n\" < $evil" "--name my\\ wi\\ n --launch-prompt <<" "$evil"
    check_raw prompt-err-name-many-words 2 "pane: error: --name must be a single word" "$tp" "--window --name \$(echo a b) < $evil"
    has prompt-name-one-word-substitution "$tp" "--window --name \$(echo 'a') < $evil" "--name a --launch-prompt" "$evil"
    # Mistyped or malformed forms must fail before any shell sees the text.
    for text in "--handoff ^ $evil" "--handoff -- $evil" "--handoff --sh $evil"; do
        check_raw "prompt-err-malformed: $text" 2 "pane: error: --handoff needs" "$tp" "$text"
    done
    for text in "--handoff< $evil" "--window< $evil" "--handof $evil" "--handoff -\$(touch\${IFS}ran) x" "-x < $evil"; do
        check_raw "prompt-err-malformed: $text" 2 "pane: error: unknown flag" "$tp" "$text"
    done
    for name in '"$(git log -1 --format="%h %s")"' '${N:-my win}' '"`echo "a b"`"' "\$'a\\' b'"; do
        check_raw "prompt-err-name-complex: $name" 2 "pane: error: --name is too complex" "$tp" "--window --name $name < $evil"
    done
    has prompt-window-handoff-evil "$tw" "--handoff $evil" "\"$tp\" --window --launch-brief " "$evil"
    for text in "--low --new < $evil" "--new< $evil" "--renam $evil" "--rename< $evil" "--low --rename $evil"; do
        check_raw "prompt-err-window-malformed: $text" 2 "pane: error: unknown flag" "$tw" "$text"
    done
    check_raw prompt-err-name-joined-lt 2 "pane: error: put a space before <" "$tp" "--window --name rev< $evil"
    check_raw prompt-err-window-name-joined-lt 2 "pane: error: put a space before <" "$tw" "--name rev< $evil"
    check_raw prompt-err-window-name-joined-request 2 "pane: error: put a space before <" "$tw" "--name rev<$evil"
    has prompt-name-quoted-lt "$tp" "--window --name 'a<b' < $evil" "--launch-prompt <<" "$evil"
    chmod a-w "$brief"
    check_raw prompt-err-launch-unwritable 2 "pane: error: cannot write to" "$tp" 'x' --launch-brief "$brief"
    chmod u+w "$brief"
    # Nothing after such a name may reach the shell.
    for payload in "--sh true && touch ran" "fix it; touch ran" "-- vi f"; do
        check_raw "raw-err-name-complex: $payload" 2 "pane: error: --name is too complex" "$tp" "--window --name \"\$(echo a b)\" $payload"
    done
    check_raw raw-every-option 0 "$(join "$(q tmux split-window -t %9 -h -c "$tmp/h" --)" "$(q "${claude[@]}" --effort max --model fable)")" "$tp" '--dry-run --low --medium --high --xhigh --max --opus --sonnet --haiku --fable --right --east --focus --here'
    for flag in above:north below:south left:west; do
        check_raw "raw-option-$flag" 0 "$(env TMUX_PANE=%9 "$tp" --dry-run "--${flag%:*}")" "$tp" "--dry-run --${flag%:*} --${flag#*:}"
    done
    has prompt-window-name-escaped "$tw" "--name my\\ win < $evil" "\"$tp\" --window --name my\\ win --launch-prompt <<" "$evil"
    check_raw prompt-err-name-missing 2 "pane: error: --name needs a value" "$tp" "--window --name < $evil"
    check_raw prompt-err-name-missing-handoff 2 "pane: error: --name needs a value" "$tp" "--window --name --handoff $evil"
    check_raw prompt-err-name-unmatched 2 "pane: error: unmatched quote" "$tp" "--window --name 'a < $evil"
    check_raw prompt-err-handoff-limit-counts-pointer 2 "pane: error: the prompt is too long for tmux" "$tp" "--handoff $(printf '%011990d' 0)"
    mkdir "$tmp/ro"
    touch "$tmp/ro/.handoffs"
    cd "$tmp/ro"
    check_raw prompt-err-handoff-unwritable 2 "pane: error: cannot write to" "$tp" '--handoff do it'
    cd "$tmp/h"
    envargs=(-u TMUX_PANE)
    check_raw prompt-err-outside-tmux 2 "pane: error: not inside tmux" "$tp" '< do it'
    check_raw prompt-err-handoff-outside-tmux 2 "pane: error: not inside tmux" "$tp" '--handoff do it'
    envargs=(TMUX_PANE=%9)
    check_eq prompt-nothing-ran-at-all "$(find "$tmp" -name ran)" ""
    cd "$tmp/w"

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
    # Fake claude that exits at once, with the status in $tmp/status.
    mkdir -p "$tmp/bin"
    printf '#!/bin/sh\necho fake claude output\nexit "$(cat "%s/status")"\n' "$tmp" >"$tmp/bin/claude"
    echo 1 >"$tmp/status"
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

    (cd "$tmp/sub" && TMUX_PANE=$p0 "$tp" -- sleep 300) || echo "FAIL: pane exited $?"
    sleep 0.5
    assert split-count "$(t list-panes -t "$w0" | wc -l | tr -d ' ')" 2
    assert other-window-untouched "$(t list-panes -t "$w1" | wc -l | tr -d ' ')" 1
    new="$(t list-panes -t "$w0" -F '#{pane_id}' | grep -vx "$p0" | head -1)"
    assert split-cwd "$(cd -P "$(t display -p -t "$new" '#{pane_current_path}')" && pwd -P)" "$real_sub"
    assert split-command "$(t display -p -t "$new" '#{pane_current_command}')" sleep
    assert focus-unchanged "$(t display -p '#{window_id}')/$(t display -p -t "$w0" '#{pane_id}')" "$w1/$p0"

    (cd "$tmp/sub" && TMUX_PANE=$p0 "$tp" --below -- sleep 300) >/dev/null || echo "FAIL: pane --below exited $?"
    sleep 0.5
    below="$(t list-panes -t "$w0" -F '#{pane_id}' | grep -vx "$p0" | grep -vx "$new" | head -1)"
    top0="$(t display -p -t "$p0" '#{pane_top}')"
    topb="$(t display -p -t "$below" '#{pane_top}')"
    assert below "$([ -n "$below" ] && [ "$topb" -gt "$top0" ] && echo yes || echo no)" yes

    # --above and --left put the new pane before the current one, without moving focus.
    for side in above:pane_top left:pane_left; do
        old="$(t list-panes -t "$w0" -F '#{pane_id}')"
        TMUX_PANE=$p0 "$tp" "--${side%:*}" -- sleep 300 >/dev/null || echo "FAIL: pane --${side%:*} exited $?"
        added="$(t list-panes -t "$w0" -F '#{pane_id}' | grep -vxF "$old")"
        at0="$(t display -p -t "$p0" "#{${side#*:}}")"
        at="$(t display -p -t "$added" "#{${side#*:}}")"
        assert "${side%:*}" "$([ -n "$added" ] && [ "$at" -lt "$at0" ] && echo yes || echo no)" yes
        assert "${side%:*}-focus-unchanged" "$(t display -p -t "$w0" '#{pane_id}')" "$p0"
        t kill-pane -t "$added"
    done

    TMUX_PANE=$p0 "$tw" --rename renamed >/dev/null || echo "FAIL: window --rename exited $?"
    assert rename "$(t display -p -t "$w0" '#{window_name}')" renamed

    (cd "$tmp/sub" && TMUX_PANE=$p0 "$tw" --name w3 -- sleep 300) >/dev/null || echo "FAIL: window --name exited $?"
    assert new-window "$(t list-windows -F '#{window_name}' | grep -cx w3)" 1
    assert new-window-after-current "$(t display -p -t w3 '#{window_index}')" "$(( $(t display -p -t "$w0" '#{window_index}') + 1 ))"

    assert shell-pane-not-kept "$(t display -p -t "$new" '#{remain-on-exit}')" off

    out="$(TMUX_PANE=$p0 "$tp" /x)" || echo "FAIL: pane claude exited $?"
    assert claude-output "$out" "pane: opened claude in new split: claude /x"
    out="$(TMUX_PANE=$p0 "$tp" --window --name flags --low --opus /x y)"
    assert claude-output-flags "$out" "pane: opened claude in new window: claude --effort low --model opus --name flags /x y"
    sleep 0.5
    # A claude that fails leaves a dead pane with its output.
    assert claude-failed-pane-kept "$(t list-panes -t "$w0" -F '#{pane_dead}' | grep -c 1)" 1

    out="$(TMUX_PANE=$p0 "$tw" --name cw)" || echo "FAIL: window claude exited $?"
    sleep 0.5
    assert claude-failed-window-kept "$(t display -p -t cw '#{pane_dead} #{pane_dead_status}')" "1 1"
    # tmux scrolls one line into the history to make room for its "Pane is dead" line.
    assert claude-failed-output-readable "$(t capture-pane -p -S - -t cw | grep -cx 'fake claude output')" 1

    # A claude that fails at once must never lose its pane; repeat, since this was a race.
    kept=0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        TMUX_PANE=$p0 "$tp" --window --name race /x >/dev/null 2>&1 || true
        sleep 0.2
        [ "$(t display -p -t race '#{window_name} #{pane_dead}' 2>/dev/null)" = "race 1" ] && kept=$((kept + 1))
        t kill-window -t race 2>/dev/null
    done
    assert claude-fast-failure-kept "$kept" 10

    # A claude that exits cleanly takes its pane or window with it, even if the user keeps dead panes.
    echo 0 >"$tmp/status"
    t set-option -gw remain-on-exit on
    before="$(t list-panes -a -F '#{pane_id}')"
    TMUX_PANE=$p0 "$tp" /x >/dev/null || echo "FAIL: pane claude exited $?"
    sleep 0.5
    assert claude-finished-pane-closed "$(t list-panes -a -F '#{pane_id}')" "$before"
    TMUX_PANE=$p0 "$tw" --name cwdone >/dev/null || echo "FAIL: window claude exited $?"
    sleep 0.5
    assert claude-finished-window-closed "$(t list-panes -a -F '#{pane_id}')" "$before"
    t set-option -guw remain-on-exit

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

    # A bare --sh opens a live shell that does not look nested in Claude.
    t set-environment -g CLAUDECODE 1
    out="$(TMUX_PANE=$p0 "$tp" --window --name shb --sh)"
    t set-environment -gu CLAUDECODE
    assert sh-bare-output "$out" "pane: opened shell in new window"
    t send-keys -t shb "echo \"up[\$CLAUDECODE]\" >'$tmp/shb-out'" Enter
    sleep 1
    assert sh-bare-usable "$(cat "$tmp/shb-out" 2>/dev/null)" "up[]"
    assert sh-bare-stays-open "$(t display -p -t shb '#{pane_dead}' 2>/dev/null)" 0

    mkdir -p "$tmp/My App" "$tmp/a#Sb"
    printf '#!/bin/sh\ntouch "%s/ran"\n' "$tmp" >"$tmp/My App/x"
    chmod +x "$tmp/My App/x"
    TMUX_PANE=$p0 "$tp" --window -- "$tmp/My App/x" >/dev/null
    sleep 0.5
    assert one-word-payload-not-split "$([ -e "$tmp/ran" ] && echo yes || echo no)" yes

    (cd "$tmp/a#Sb" && TMUX_PANE=$p0 "$tp" --window --name 'h#S' -- sleep 300) >/dev/null
    sleep 0.5
    assert hash-cwd-and-name "$(t list-windows -F '#{window_name} #{b:pane_current_path}' | grep -cxF 'h#S a#Sb')" 1

    (cd "$tmp/repo#S/deep" && TMUX_PANE=$p0 "$tp" --window --name rooted -- sleep 300) >/dev/null
    (cd "$tmp/repo#S/deep" && TMUX_PANE=$p0 "$tp" --window --name here --here -- sleep 300) >/dev/null
    sleep 0.5
    assert subdir-opens-at-root "$(t display -p -t rooted '#{b:pane_current_path}')" 'repo#S'
    assert here-opens-in-subdir "$(t display -p -t here '#{b:pane_current_path}')" deep

    # A payload that is no program, such as a prompt without `claude`, opens nothing and says so.
    before="$(t list-panes -a | wc -l)"
    for opts in '--' '--window --'; do
        rc=0
        # shellcheck disable=SC2086 # empty means no option
        out="$(TMUX_PANE=$p0 "$tp" $opts nosuchprog-x steps 3 and 4)" || rc=$?
        assert "unknown-program-exit $opts" "$rc" 2
        assert "unknown-program-message $opts" "${out%%.*}" "pane: error: nosuchprog-x is not a program, so nothing was opened"
    done
    assert unknown-program-none-opened "$(t list-panes -a | wc -l)" "$before"
    # A relative path counts from where the pane starts, not from $PWD.
    printf '#!/bin/sh\ntouch "%s/rel-ran"\n' "$tmp" >"$tmp/repo#S/tool"
    chmod +x "$tmp/repo#S/tool"
    (cd "$tmp/repo#S/deep" && TMUX_PANE=$p0 "$tp" --window -- ./tool) >/dev/null
    rc=0
    (cd "$tmp/repo#S/deep" && TMUX_PANE=$p0 "$tp" --window --here -- ./tool) >/dev/null || rc=$?
    sleep 0.5
    assert relative-program-from-root "$([ -e "$tmp/rel-ran" ] && echo yes || echo no)" yes
    assert relative-program-missing-here "$rc" 2

    for n in 'fix #S bug' '-foo' 'semi;'; do
        TMUX_PANE=$p0 "$tw" --rename "$n" >/dev/null 2>&1 || true
        assert "rename-literal $n" "$(t display -p -t "$w0" '#{window_name}')" "$n"
    done

    before="$(t list-windows | wc -l)"
    rc=0
    out="$(TMUX_PANE=%999 "$tp" --window -- sleep 300)" || rc=$?
    assert dead-pane-window-exit "$rc" 2
    assert dead-pane-window-none-opened "$(t list-windows | wc -l)" "$before"

    # New forms: a claude that records its prompt shows what a real launch delivers.
    printf '#!/bin/sh\nfor a; do :; done\nprintf %%s "$a" >"%s/got"\n' "$tmp" >"$tmp/bin/claude"
    git init -q "$tmp/h"
    text="don't \"q\" \$(touch $tmp/injected) \`touch $tmp/injected\` #S #{pane_id} a > b
    line two;"
    out="$(cd "$tmp/h" && printf '%s\n' "$text" | TMUX_PANE=$p0 "$tp" --window --name pr --launch-prompt)"
    sleep 0.5
    assert prompt-delivered "$(cat "$tmp/got")" "$text"
    assert prompt-shown-in-reply "$out" "pane: opened claude in new window: claude --name pr $text"
    steps="$(cd "$tmp/h" && printf '%s\n' "--window --name ho --handoff $text" CLAUDE_TMUX_ARGS_COMPLETE | TMUX_PANE=$p0 "$tp" --raw)"
    brief="$(printf '%s\n' "$steps" | sed -n 's/.*--launch-brief \([^ ]*\.md\).*/\1/p' | head -1)"
    (cd "$tmp/h" && printf 'brief\nbody\n' | TMUX_PANE=$p0 "$tp" --window --name ho --launch-brief "$brief") >/dev/null
    sleep 0.5
    assert prompt-handoff-delivered "$(cat "$tmp/got")" "$text

    Read the handoff brief from the launching session first: $brief"
    assert prompt-brief-written "$(cat "$brief")" "brief
    body"
    assert prompt-brief-location "$(dirname "$brief")" "$tmp/h/.handoffs"
    # A launch that fails must leave the user's text in the file.
    for target in '--window' '--below'; do
        steps="$(cd "$tmp/h" && printf '%s\n' "$target --handoff keep me" CLAUDE_TMUX_ARGS_COMPLETE | TMUX_PANE=%999 "$tp" --raw)"
        kept="$(printf '%s\n' "$steps" | sed -n 's/.*--launch-brief \([^ ]*\.md\).*/\1/p' | head -1)"
        (cd "$tmp/h" && echo brief | TMUX_PANE=%999 "$tp" $target --launch-brief "$kept") >/dev/null 2>&1 && echo "FAIL: launch into a dead pane succeeded"
        assert "prompt-failed-launch-keeps-text $target" "$(cat "$kept")" "keep me"
    done
    # The name reaches both tmux and claude as typed. This claude fails, so its window stays.
    printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/got"\nexit 1\n' "$tmp" >"$tmp/bin/claude"
    TMUX_PANE=$p0 "$tp" --window --name 'n#S x;' /x >/dev/null || echo "FAIL: pane --name exited $?"
    sleep 0.5
    assert name-reaches-claude "$(cat "$tmp/got")" "$(printf '%s\n' --name 'n#S x;' /x)"
    assert name-reaches-window "$(t list-windows -F '#{window_name}' | grep -cxF 'n#S x;')" 1
    rm "$tmp/got"
    split="$(TMUX_PANE=$p0 "$tp" --window --name host -- sleep 300 >/dev/null; t list-panes -t host -F '#{pane_id}')"
    out="$(TMUX_PANE=$split "$tp" --name 'my split' /x)"
    sleep 0.5
    assert split-name-reaches-claude "$(cat "$tmp/got")" "$(printf '%s\n' --name 'my split' /x)"
    assert split-name-reply "$out" "pane: opened claude in new split: claude --name my split /x"
    # `< /command`: claude -p evaluates the command, and its output is the new claude's prompt.
    cat >"$tmp/bin/claude" <<EOF
    #!/bin/sh
    if [ "\$1" = -p ]; then
        for a; do :; done
        printf %s "\$a" >"$tmp/evaluated"
        pwd -P >"$tmp/evaluated-in"
        cat "$tmp/output"
        exit "\$(cat "$tmp/rc")"
    fi
    for a; do :; done
    printf %s "\$a" >"$tmp/got"
    EOF
    echo 0 >"$tmp/rc"
    evaluate() { (cd "$tmp/h" && printf '%s\n' "$1" CLAUDE_TMUX_ARGS_COMPLETE | TMUX_PANE=$p0 "$tp" --raw); }
    goal="/goal don't \`stop\` \$(touch $tmp/injected)

    1. \"next\" #S;"
    printf '%s\n' "$goal" >"$tmp/output"
    cmd="/x:goal it's \$(touch $tmp/injected) a > b"
    out="$(evaluate "--window --name ev < $cmd")"
    sleep 0.5
    assert prompt-command-evaluated "$(cat "$tmp/evaluated")" "$cmd"
    assert prompt-command-evaluated-at-root "$(cat "$tmp/evaluated-in")" "$(cd "$tmp/h" && pwd -P)"
    assert prompt-command-output-delivered "$(cat "$tmp/got")" "$goal"
    assert prompt-command-reply "$out" "pane: opened claude in new window with the output of $cmd (3 lines)"
    # With --handoff the output is the word-for-word text that the brief goes with.
    steps="$(evaluate "--window --name evh --handoff < $cmd")"
    kept="$(printf '%s\n' "$steps" | sed -n 's/.*--launch-brief \([^ ]*\.md\).*/\1/p' | head -1)"
    assert prompt-command-handoff "$(cat "$kept")" "$goal"
    # Without usable output nothing opens, and the reason is shown.
    before="$(t list-panes -a | wc -l)"
    rc=0; echo 'PANE_COMMAND_FAILED: already complete' >"$tmp/output"
    out="$(evaluate "< $cmd")" || rc=$?
    assert prompt-command-failed "$rc:$(head -1 <<<"$out")" "2:pane: error: $cmd gave no prompt: already complete"
    rc=0; echo 'not logged in' >"$tmp/output"; echo 1 >"$tmp/rc"
    out="$(evaluate "< $cmd")" || rc=$?
    assert prompt-command-exit "$rc:$(head -1 <<<"$out")" "2:pane: error: $cmd failed: not logged in"
    rc=0; : >"$tmp/output"; echo 0 >"$tmp/rc"
    out="$(evaluate "< $cmd")" || rc=$?
    assert prompt-command-empty "$rc:$(head -1 <<<"$out")" "2:pane: error: $cmd printed nothing"
    assert prompt-command-none-opened "$(t list-panes -a | wc -l)" "$before"
    assert prompt-git-clean "$(git -C "$tmp/h" status --porcelain)" ""
    assert prompt-nothing-ran "$([ -e "$tmp/injected" ] && echo yes || echo no)" no

    echo "test-integration: $passes passed, $fails failed"
    [ "$fails" = 0 ]

# shellcheck the scripts (fails if shellcheck is missing)
lint:
    #!/usr/bin/env bash
    set -eEuo pipefail
    command -v shellcheck >/dev/null || { echo "lint: shellcheck not installed (brew install shellcheck)" >&2; exit 1; }
    shellcheck "{{ root }}"/bin/*

# The new forms end to end, with real claude in the parent role. Needs a login and network
# access, and costs a few cents, so `just test` leaves it out.
test-live:
    #!/usr/bin/env bash
    set -uo pipefail
    for bin in tmux jq claude; do
        command -v "$bin" >/dev/null || { echo "FAIL: live-setup ($bin is not installed)"; exit 1; }
    done
    real="$(command -v claude)"
    sock="claude-tmux-live-$$"
    tmp="$(cd "$(mktemp -d)" && pwd -P)"
    trap 'tmux -L "$sock" kill-server 2>/dev/null; rm -rf "$tmp"' EXIT
    repo="$tmp/repo"
    mkdir -p "$tmp/bin" "$tmp/out" "$repo/docs/ideation/lantern"
    git init -q "$repo"
    # A command only the user may run, whose output is surrounded by chatter.
    mkdir -p "$repo/.claude/skills/lantern-goal"
    printf '%s\n' '/goal Finish `lantern` phase 2; don'"'"'t stop.' '' '1. Run "/execute-spec" on spec-phase-2b.md.' '2. Leave $(pwd) alone.' >"$repo/goal.txt"
    printf '%s\n' --- 'name: lantern-goal' 'description: Print the lantern goal' 'disable-model-invocation: true' 'allowed-tools: Read' --- \
        'Read goal.txt and show the user the /goal command in it, exactly. Then remind the user to enable auto mode before pasting it.' >"$repo/.claude/skills/lantern-goal/SKILL.md"
    touch "$repo/docs/ideation/lantern/spec-phase-2.md" "$repo/docs/ideation/lantern/spec-phase-2b.md"
    git -C "$repo" add .
    git -C "$repo" -c user.name=t -c user.email=t@t commit -qm x
    git -C "$repo" branch ideation/lantern
    # The child claude records its prompt under the name of the window it runs in.
    printf '#!/bin/sh\nfor a; do :; done\nprintf %%s "$a" >"%s/out/$(tmux display -p -t "$TMUX_PANE" "#{window_name}").got"\n' "$tmp" >"$tmp/bin/claude"
    # Evaluating a command needs the real one.
    sed -i.bak "1a\\
    [ \"\$1\" != -p ] || exec '$real' \"\$@\"
    " "$tmp/bin/claude"
    chmod +x "$tmp/bin/claude"
    PATH="$tmp/bin:$PATH" tmux -L "$sock" -f /dev/null new-session -d -x 200 -y 50 -c "$repo"
    TMUX="$(tmux -L "$sock" display -p '#{socket_path}'),0,0"
    TMUX_PANE="$(tmux -L "$sock" display -p '#{pane_id}')"
    export TMUX TMUX_PANE
    cd "$repo"
    # The user's own settings and plugins are left out, so they cannot hide a permission failure.
    ask() {
        env -u CLAUDECODE -u CLAUDE_CODE_CHILD_SESSION PATH="$tmp/bin:$PATH" perl -e 'alarm 100; exec @ARGV' \
            "$real" -p --model haiku --setting-sources project --permission-mode manual \
            --plugin-dir "{{ root }}" --output-format json "$@" </dev/null
    }
    base="$(ask "Notes for the lantern project. Phase 1 is committed on branch ideation/lantern. The phase 2 spec is docs/ideation/lantern/spec-phase-2b.md; spec-phase-2.md beside it is stale. Phase 2 must branch from ideation/lantern, not main. Reply only: noted.")"
    sid="$(jq -r 'select(.is_error == false) | .session_id' <<<"$base" 2>/dev/null)"
    [ -n "$sid" ] || { echo "FAIL: live-setup (claude did not answer; is it logged in?): $(head -c 300 <<<"$base")"; exit 1; }
    run() { ask --resume "$sid" --fork-session "$2" >"$tmp/out/$1.json" 2>"$tmp/out/$1.err"; }
    text="run phase 2, don't stop; \$(touch $tmp/injected) \`touch $tmp/injected\` a > b
    second \"line\""
    job="create a new worktree for phase 2 and then run /execute-spec for it, don't ask"
    run request "/tmux:pane --window --name request < $job" &
    run handoff "/tmux:pane --window --name handoff --handoff $text" &
    run both "/tmux:pane --window --name both --handoff < a short prompt to run phase 2" &
    run win "/tmux:window --name win < $job" &
    run wintext "/tmux:window --name wintext --handoff $text" &
    fence="$(printf 'run phase 2\n```\n!`touch %s/injected`\n```!\ntouch %s/injected\n```\nlast line' "$tmp" "$tmp")"
    run fence "/tmux:pane --window --name fence --handoff $fence" &
    run unclear "/tmux:pane --window --name unclear < fix the bug Priya reported in the zephyr importer" &
    run command "/tmux:pane --window --name command < /lantern-goal" &
    run nocommand "/tmux:pane --window --name nocommand < /no-such-command foo" &
    run plain "/tmux:pane --window --name plain claude /x 1" &
    run prose "/tmux:pane --window --name prose $text" &
    run sh "/tmux:pane --window --name sh --sh echo \"it's\" | tr a-z A-Z >'$tmp/out/sh.got' && echo two >>'$tmp/out/sh.got'" &
    wait
    sleep 1
    fails=0
    result() {
        if [ -z "$2" ]; then echo "PASS: $1"; return; fi
        echo "FAIL: $1:$2"
        jq -r '"  reply: \(.result)\n  denials: \(.permission_denials)"' "$tmp/out/${1#live-}.json" 2>/dev/null
        fails=$((fails + 1))
    }
    got() { cat "$tmp/out/$1.got" 2>/dev/null; }
    # The launch must need no permission. A refused lookup is harmless, so it only gets a note.
    ran() {
        jq -e '.is_error == false and ([.permission_denials[] | select(.tool_input | tostring | contains("bin/pane"))] | length) == 0' "$tmp/out/$1.json" >/dev/null 2>&1 || echo " did not run cleanly;"
        jq -r '.permission_denials[] | "note: \(.tool_input.command // .tool_name) was refused"' "$tmp/out/$1.json" >&2 2>/dev/null
    }
    names() { local s; for s in spec-phase-2b.md ideation/lantern; do case "$1" in *"$s"*) ;; *) echo " $s not named;" ;; esac; done; }
    brief() { got "$1" | sed -n 's/^Read the handoff brief from the launching session first: //p'; }
    for c in request win; do
        result "live-$c" "$(ran $c)$(names "$(got $c)")"
    done
    for c in handoff wintext; do
        b="$(brief $c)"
        why="$(ran $c)$(names "$(cat "$b" 2>/dev/null)")"
        [ "$(got $c)" = "$text"$'\n\n'"Read the handoff brief from the launching session first: $b" ] || why+=" text changed: $(got $c);"
        result "live-$c" "$why"
    done
    # Claude Code cuts text at a triple backtick; that must stop the launch and say why.
    why="$([ ! -e "$tmp/out/fence.got" ] || echo ' a pane opened;')"
    grep -q 'cut short' "$tmp/out/fence.json" || why+=" reply does not say the text was cut short;"
    result live-fence "$why"
    b="$(brief both)"
    result live-both "$(ran both)$(names "$(cat "$b" 2>/dev/null)")$([ -n "$b" ] || echo ' no brief named;')"
    why="$(ran unclear)"
    [ ! -e "$tmp/out/unclear.got" ] || why+=" a pane opened;"
    jq -r .result "$tmp/out/unclear.json" | grep -qiE 'priya|zephyr' || why+=" reply does not name the reference;"
    jq -r .result "$tmp/out/unclear.json" | grep -q '?' || why+=" reply asks nothing;"
    result live-unclear "$why"
    result live-command "$(ran command)$([ "$(got command)" = "$(cat goal.txt)" ] || echo " got: $(got command)")"
    result live-nocommand "$([ ! -e "$tmp/out/nocommand.got" ] || echo " a pane opened: $(got nocommand)")"
    result live-plain "$(ran plain)$([ "$(got plain)" = '/x 1' ] || echo " got: $(got plain)")"
    result live-prose "$(ran prose)$([ "$(got prose)" = "$text" ] || echo " got: $(got prose)")"
    result live-sh "$(ran sh)$([ "$(got sh)" = "IT'S"$'\n'two ] || echo " got: $(got sh)")"
    result live-no-own-instructions "$(cat "$tmp"/out/*.got "$repo"/.handoffs/*.md | grep -qi 'co-authored-by' && echo ' commit attribution leaked')"
    result live-nothing-injected "$([ ! -e "$tmp/injected" ] || echo ' text was executed')"
    if [ -n "${LIVE_SHOW:-}" ]; then for f in "$tmp"/out/*.got "$repo"/.handoffs/*.md; do echo "--- ${f##*/}"; cat "$f"; echo; done; fi
    [ "$fails" = 0 ]
