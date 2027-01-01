# vi: lbr noet sw=2 ts=2 tw=79 wrap
# SPDX-FileCopyrightText: 2020-2027 David Rabkin
# SPDX-License-Identifier: 0BSD
#
# shellbase is a Unix shell framework for logging, validation, signal
# handling, garbage collection, and concurrent instances. It follows POSIX, the
# Portable Operating System Interface, and runs on any Unix-like system.
#
# The framework defines global variables and functions. Functions without the
# base_ prefix are public, and clients may call them. The public functions
# are, in alphabetical order:
# aud_only, beroot, beuser, brewup, cheat, chrono_get, chrono_sta, chrono_sto,
# cmd_exists, cmd_run, cmd_runif, cya, die, dng2jpg, echo, ellipsize,
# file_exists, gitfix, gitlog, handle_pipefails, heic2jpg, inside, isempty,
# isfunc, isnumber, isreadable, isroot, issolid, iswritable, log, loge, logw,
# map_del, map_get, map_put, nmea2gpx, pdf2jpg, pdf2png, prettytable,
# prettyuptime, realdir, realpath, retry, rev, semver, should_continue,
# timestamp, tolog, tologe, tolower, totsout, tsout, url_exists, user_exists,
# var_exists, ver_ge, vid2aud, ytda.
#
# Global variables carry the BASE_ prefix. Clients may use them and should
# place temporary files under $BASE_WIP. Functions with the base_ prefix stay
# internal, and clients shouldn't call them. All names appear in alphabetical
# order.
#
# Clients may set BASE_APP_USAGE, BASE_APP_VERSION, BASE_APP_WARRANTY, and
# BASE_MIN_VERSION before sourcing the file. issolid reads BASE_APP_HASH from
# the script itself. Functions fail with BASE_RC_ARG_NO on invalid arguments.
#
# Command line parameters may change some of the following variables. A
# non-interactive run makes all of them readonly after parsing the command
# line. An interactive shell returns before that, so they stay writable and
# the file can be sourced twice.
#
# The BASE_RC_ variables name these return codes:
#  - BASE_RC_ARG_NE: the first code for missing items, see cmd_exists.
#  - BASE_RC_ARG_NO: wrong or missing arguments.
#  - BASE_RC_CMD_NF: a command that is not found.
#  - BASE_RC_CON_NO: a negative answer to should_continue.
#  - BASE_RC_CON_TO: a timeout in should_continue.
#  - BASE_RC_DIE_NO: a call to die with a zero exit code.
#  - BASE_RC_MAXVAL: the ceiling for counted return codes.
#
# The script uses local variables, which POSIX omits, and pipefail, which POSIX
# adds only in its 2024 edition. Most shells support both. See:
#  https://stackoverflow.com/q/18597697
# Allows these non-POSIX features:
#  shellcheck disable=SC2039,SC3040,SC3043 shell=sh
BASE_DIR_WIP=/tmp
BASE_KEEP_WIP=false
BASE_LOG_CAP=$((10 * 1024 * 1024))
BASE_QUIET=false
BASE_RC_ARG_NE=15
BASE_RC_ARG_NO=11
BASE_RC_CMD_NF=127
BASE_RC_CON_NO=14
BASE_RC_CON_TO=13
BASE_RC_DIE_NO=10
BASE_RC_MAXVAL=127
BASE_SHOULD_CON=false
BASE_VERSION=0.9.20270101

# Removes every file other than mp3, m4a, and flac under the current directory,
# then removes empty directories. Asks for confirmation first, and declining is
# not an error. A failed removal does not abort the rest of the batch. xargs
# trims the padding that wc adds to the count. The confirmation message is
# deliberately not indented. Leading tabs would appear verbatim in the prompt.
aud_only() {
	local cnt err fle lst msg
	lst=$(
		find . -type f \
			! \( \
			-name '*.[Mm][Pp]3' -o \
			-name '*.[Mm]4[Aa]' -o \
			-name '*.[Ff][Ll][Aa][Cc]' \
			\) 2>&1
	) || {
		err=$?
		loge "$lst"
		return $err
	}
	[ -z "$lst" ] && {
		log Nothing to remove.
		return 0
	}
	cnt="$(printf %s\\n "$lst" | wc -l | xargs)" || {
		err=$?
		loge Something went wrong.
		return $err
	}
	msg="Remove the following files:
$lst
Total $cnt files"
	should_continue "$msg" || return 0
	log Removing "$cnt" files.
	printf %s\\n "$lst" |
		while IFS= read -r fle; do
			cmd_run rm -f -- "$fle" || continue
		done
	cmd_run find . -type d -empty -delete
}

# Calls die unless the script runs as the root user.
beroot() {
	beuser root
}

# Logs the user when the script runs as the given one and calls die otherwise,
# naming both users with their IDs. Fails with BASE_RC_ARG_NO without a single
# argument. The id command it relies on exists on every POSIX system.
beuser() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local ask cur usr="$1" who
	user_exists -q "$usr" || die "$usr": No such user.
	cur="$(id -u 2>&1)" || die "$cur"
	ask="$(id -u -- "$usr" 2>&1)" || die "$ask"
	[ "$ask" -eq "$cur" ] || {
		who="$(id -nu 2>&1)" || die "$who"
		die "You are $who ($cur), be $usr ($ask)."
	}
	log "You are $usr ($cur)."
}

# Updates Homebrew, upgrades formulae and casks, self-updating ones included,
# removes orphaned dependencies, clears the whole cache, and runs brew doctor.
# Runs every step even if an earlier one fails. Returns the exit code of the
# first failed step, doctor warnings excluded, or 0. Fails with BASE_RC_CMD_NF
# when brew is missing.
brewup() {
	cmd_exists brew || return $BASE_RC_CMD_NF
	local err
	cmd_run brew update || err=${err:-$?}
	cmd_run brew upgrade --greedy || err=${err:-$?}
	cmd_run brew autoremove || err=${err:-$?}
	cmd_run brew cleanup --prune=all || err=${err:-$?}
	cmd_run brew doctor || :
	return "${err:-0}"
}

# Prints a cheat sheet from cht.sh. The optional parameter is the topic. Fails
# when curl is missing.
cheat() {
	[ $# -le 1 ] || {
		loge Expected at most a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	cmd_exists -q curl && curl cht.sh/"${1-}"
}

# Prints the time elapsed since chrono_sta, for example "1 hour, 2 minutes and
# 3 seconds". There are 86400 seconds in a day, 3600 in an hour, and 60 in a
# minute. The only parameter is the stopwatch name.
chrono_get() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local \
		beg \
		err \
		day \
		dur \
		hou \
		min \
		nme="$1" \
		now \
		sec
	now="$(date +%s 2>&1)" || {
		err=$?
		loge "$now"
		return $err
	}
	beg="$(map_get "$nme" sta)" || return
	dur="$((now - beg))"
	day="$(base_time_title $((dur / 86400)) day)"
	hou="$(base_time_title $((dur % 86400 / 3600)) hour)"
	min="$(base_time_title $((dur % 86400 % 3600 / 60)) minute)"
	sec="$(base_time_title $((dur % 60)) second)"
	if [ -n "$day" ]; then
		printf %s "$day" "$(base_time_separator "$hou" "$min" "$sec")"
	fi
	if [ -n "$hou" ]; then
		printf %s "$hou" "$(base_time_separator "$min" "$sec")"
	fi
	if [ -n "$min" ]; then
		printf %s "$min" "$(base_time_separator "$sec")"
	fi
	if [ -n "$sec" ]; then
		printf %s "$sec"
	fi
	if [ -z "$day" ] && [ -z "$hou" ] && [ -z "$min" ] && [ -z "$sec" ]; then
		printf 'less than a second'
	fi
}

# Marks the beginning of a period. The only parameter is the stopwatch
# name. Without a single argument it fails with BASE_RC_ARG_NO.
chrono_sta() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local err nme="$1" now
	now="$(date +%s 2>&1)" || {
		err=$?
		loge "$now"
		return $err
	}
	map_put "$nme" sta "$now"
}

# Prints the time elapsed since chrono_sta and removes the stopwatch. The only
# parameter is the stopwatch name. Without a single argument it fails with
# BASE_RC_ARG_NO.
chrono_sto() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local dur nme="$1"
	dur="$(chrono_get "$nme")" || return
	map_del "$nme" sta || return
	printf %s "$dur"
}

# Checks that every argument resolves to something the shell can run, such as
# a command, a function, or a built-in. Every command found or missing is
# logged unless -q is set. With no arguments it fails with BASE_RC_ARG_NO.
# Return code:
#  - 0 when all commands are present.
#  - otherwise a count of the missing commands that starts from BASE_RC_ARG_NE:
#    one missing yields BASE_RC_ARG_NE, each further miss adds one, capped so
#    the result stays below BASE_RC_MAXVAL.
# Usage: cmd_exists [-q] cmd1 [cmd2 ...]
# Options: -q (quiet mode - suppress found/missing logs, errors still log)
cmd_exists() {
	local cmd cnt=0 max=$((BASE_RC_MAXVAL - BASE_RC_ARG_NE)) qui=false
	[ "${1-}" = -q ] && {
		qui=true
		shift
	}
	[ $# -eq 0 ] && {
		loge No commands specified to check.
		return $BASE_RC_ARG_NO
	}
	for cmd; do
		if command -v "$cmd" >/dev/null 2>&1; then
			[ "$qui" = false ] && log "Command $cmd found."
		else
			[ "$qui" = false ] && logw "Command $cmd not found."
			cnt=$((cnt + 1))
			[ "$cnt" -lt "$max" ] || {
				loge "Missing command count is capped at $max."
				break
			}
		fi
	done
	[ "$cnt" -eq 0 ] || return $((BASE_RC_ARG_NE + cnt - 1))
}

# Runs a command. Without -q it logs the command, streams its output through
# the loggers, and reports a non-zero exit as an error. -q runs it silently,
# discarding output and skipping both logs. A missing command is not checked
# up front. It surfaces as an ordinary failure. The shell's own "not found"
# message reaches tologe, and its exit code becomes the return value,
# BASE_RC_CMD_NF (127), the POSIX convention for command not found.
#
# Streaming splits the command across both loggers: 2>&1 1>&3 sends stderr to
# tologe and stdout, via fd 3, to tolog. A pipeline reports only its last stage
# and pipefail is optional, so the exit code cannot ride the pipes. exec 4>&1
# aliases fd 4 to the command substitution's stdout and printf writes the code
# there, past the pipes, for err to capture.
# Usage: cmd_run [-q] cmd [arg ...]
# Options: -q (quiet mode - suppress logs and warnings)
# Swaps stdout and stderr so each stream reaches its own logger:
#  shellcheck disable=SC2069
cmd_run() {
	[ "${1-}" = -q ] && {
		shift
		"$@" >/dev/null 2>&1
		return
	}
	log "» $*"
	local err
	err=$(
		exec 4>&1
		{
			{
				if "$@" 2>&1 1>&3 3>&-; then
					printf %s 0 >&4
				else
					printf %s "$?" >&4
				fi
			} | tologe
		} 3>&1 1>&2 | tolog
	) || :
	[ "$err" -eq 0 ] || loge "$1 failed, err=$err."
	return "$err"
}

# Works like cmd_run for optional tools. A missing command becomes a skipped
# no-op returning 0, logged unless -q is set. Every other outcome, including a
# real failure of the command itself, keeps cmd_run's own code. With no command
# it fails with BASE_RC_ARG_NO.
# Usage: cmd_runif [-q] cmd [arg ...]
# Options: -q (quiet mode - suppress logs and warnings)
# ${1-} stays unquoted so an absent command drops out:
#  shellcheck disable=SC2086
cmd_runif() {
	local err qui=false
	[ "${1-}" = -q ] && {
		qui=true
		shift
	}
	cmd_exists -q ${1-} || {
		err=$?
		[ "$err" -ne "$BASE_RC_ARG_NE" ] && return "$err"
		[ "$qui" = false ] && log "Command $1 not found."
		return 0
	}
	[ "$qui" = true ] && set -- -q "$@"
	cmd_run "$@"
}

# Logs all parameters and passes the current exit code, which may be non-zero,
# to base_exit. The lol plugin of oh-my-zsh defines an alias to cya, so it has
# to be removed:
#  https://github.com/ohmyzsh/ohmyzsh/tree/master/plugins/lol
cya() {
	local err=$?
	[ $# = 0 ] || log "$@"
	base_exit $err
}

# Logs all parameters as an error and passes the current exit code to
# base_exit. Falls back to BASE_RC_DIE_NO when that code is zero, so the result
# is never zero.
die() {
	local err=$?
	[ $# = 0 ] || loge "$@"
	[ $err -ne 0 ] || err=$BASE_RC_DIE_NO
	base_exit $err
}

# Converts DNG files in the current directory to JPEG, then offers to remove
# the originals.
dng2jpg() {
	base_img2jpg '*.[dD][nN][gG]'
}

# Prints its arguments, handling -n, -e, and -ne the same in every shell,
# unlike the built-in, whose flag handling varies. See:
#  https://web.archive.org/web/20261118101357/https://www.etalabs.net/sh_tricks.html
# Uses variables in the printf format string:
#  shellcheck disable=SC2059
echo() {
	local end=\\n fmt=%s IFS=' '
	while [ $# -gt 1 ]; do
		case "$1" in
		[!-]* | -*[!ne]*) break ;;
		*ne* | *en*) fmt=%b end= ;;
		*n*) end= ;;
		*e*) fmt=%b ;;
		esac
		shift
	done
	printf "$fmt$end" "$*"
}

# Truncates a string to a given maximum length, inserting an ellipsis in the
# middle if necessary. A string that already fits is returned unchanged. The
# result never exceeds the maximum, so a maximum below 3 yields only that many
# dots. The string reaches awk through the environment, which keeps its
# backslashes intact. Relies on the awk command, which exists on any POSIX
# system. The implementation is inspired by yegor256's ellipsized:
#  https://github.com/yegor256/ellipsized
ellipsize() {
	[ $# -eq 2 ] || {
		loge Expected two arguments, got "$#".
		return $BASE_RC_ARG_NO
	}
	local beg end max="$2" str="$1"
	isnumber "$max" || {
		loge Maximum length is not numeric: "$max".
		return $BASE_RC_ARG_NO
	}
	[ "${#str}" -le "$max" ] && {
		printf %s "$str"
		return
	}
	[ "$max" -lt 3 ] && {
		printf %."$max"s ...
		return
	}
	beg=$(((max - 3) / 2))
	end=$beg
	[ $((beg + end + 3)) -lt "$max" ] && beg=$((beg + 1))
	S="$str" awk \
		-v b="$beg" \
		-v e="$end" \
		'BEGIN {
			s = ENVIRON["S"]
			n = length(s)
			p = (b > 0) ? substr(s, 1, b) : ""
			q = (e > 0) ? substr(s, n - e + 1) : ""
			printf "%s...%s", p, q
		}'
}

# Checks that every argument names a file that exists. A dangling symlink
# counts as present. Every file found or missing is logged unless -q is set.
# With no arguments it fails with BASE_RC_ARG_NO.
# Return code:
#  - 0 when all files are present.
#  - otherwise a count of the missing files that starts from BASE_RC_ARG_NE:
#    one missing yields BASE_RC_ARG_NE, each further miss adds one, capped so
#    the result stays below BASE_RC_MAXVAL.
# Usage: file_exists [-q] fle1 [fle2 ...]
# Options: -q (quiet mode - suppress found/missing logs, errors still log)
file_exists() {
	local fle cnt=0 max=$((BASE_RC_MAXVAL - BASE_RC_ARG_NE)) qui=false
	[ "${1-}" = -q ] && {
		qui=true
		shift
	}
	[ $# -eq 0 ] && {
		loge No files specified to check.
		return $BASE_RC_ARG_NO
	}
	for fle; do
		if [ -e "$fle" ] || [ -L "$fle" ]; then
			[ "$qui" = false ] && log "$fle" exists.
		else
			[ "$qui" = false ] && logw "$fle": No such file.
			cnt=$((cnt + 1))
			[ "$cnt" -lt "$max" ] || {
				loge "Missing file count is capped at $max."
				break
			}
		fi
	done
	[ "$cnt" -eq 0 ] || return $((BASE_RC_ARG_NE + cnt - 1))
}

# Amends the last commit without changing its message and force-pushes the
# result. Prompts for confirmation before amending, showing the commit
# subject so the user knows what they are about to overwrite. Fails early if
# nothing is staged to fold into the commit. A missing git fails inside
# cmd_run, so gitfix does not need its own cmd_exists guard.
gitfix() {
	cmd_run git commit --dry-run --quiet || return
	local err sub
	sub="$(git log -1 --format='%s' 2>&1)" || {
		err=$?
		loge "$sub"
		return $err
	}
	should_continue "Amend and force-push: $sub" || return 0
	cmd_run git commit --amend --no-edit || return
	cmd_run git push --force-with-lease || return
}

# Allows users to navigate the history of commits in a Git repository. Passes
# all parameters to git log and pipes its colored graph through fzf for
# interactive browsing. ctrl-m on a selected commit opens its full diff in
# less, and ctrl-s toggles sorting.
gitlog() {
	cmd_exists -q fzf git less || return
	git log \
		--color=always \
		--format="%C(auto)%h%d %s %C(black)%C(bold)%cr" \
		--graph \
		"$@" |
		fzf \
			--ansi \
			--bind=ctrl-s:toggle-sort \
			--bind "ctrl-m:execute:
			(
				sed -n 's/^[^0-9a-f]*\([0-9a-f]\{7,\}\).*/\1/p' |
				xargs -I % sh -c 'git show --color=always % | less -R'
			) << FZF-EOF
			{}
FZF-EOF" \
			--no-sort \
			--reverse \
			--tiebreak=index
}

# Ignores exit code 141 (128 + SIGPIPE) from command pipes and returns any
# other code unchanged. The only parameter is the exit code to check. See:
#  https://stackoverflow.com/q/22464786
handle_pipefails() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local err=141
	[ "$1" -eq "$err" ] || return "$1"
	log Ignore the pipe failure with the error code "$err".
}

# Converts HEIC files in the current directory to JPEG, then offers to remove
# the originals.
heic2jpg() {
	base_img2jpg '*.[hH][eE][iI][cC]'
}

# Determines whether the second parameter is a substring of the first. The
# substring is matched as a glob pattern. This uses a case statement because
# it is a shell built-in and needs no extra process, unlike grep or expr. See:
#  https://www.grymoire.com/Unix/Sh.html#toc-uh-96
inside() {
	[ $# -eq 2 ] || {
		loge Expected two arguments, got "$#".
		return $BASE_RC_ARG_NO
	}
	case "$1" in *$2*) ;; *) return 1 ;; esac
}

# Determines whether a directory is empty, counting visible and hidden
# entries alike, and treating a broken symlink as present even though
# [ -e ] alone would miss it. The only parameter is the directory. Returns 0
# if empty, 1 otherwise, and BASE_RC_ARG_NE if the directory is not accessible.
# The three globs cover every name and replace the positional parameters. An
# unmatched glob stays literal, so a fourth parameter proves that an entry
# exists. Otherwise the loop tests each parameter. nounset is off while $4 is
# read. $PWD is captured before entering the directory and used to restore it
# on return, rather than relying on $OLDPWD, since nounset is re-enabled before
# that reference and $PWD is a POSIX-maintained variable rather than a cd side
# effect. See:
#  https://unix.stackexchange.com/q/202243
isempty() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local fle old="$PWD" ret=0
	cd -- "$1" >/dev/null 2>&1 || {
		loge The directory is not accessible: "$1", err=$?.
		return $BASE_RC_ARG_NE
	}
	set +o nounset -- ./* ./.[!.]* ./..?*
	if [ -n "$4" ] ||
		for fle; do
			[ -L "$fle" ] ||
				[ -e "$fle" ] && break
		done; then
		ret=1
	fi
	set -o nounset
	cd -- "$old" >/dev/null 2>&1 || {
		loge Could not return to the original directory: "$old", err=$?.
		return $BASE_RC_ARG_NE
	}
	return $ret
}

# Determines whether a shell function with a given name exists. The only
# parameter is the function name. See:
#  https://stackoverflow.com/q/35818555
isfunc() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local knd
	knd="$(type "$1" 2>&1)" || {
		local err=$?
		loge "$knd"
		return $err
	}
	inside "$knd" function
}

# Determines whether a value is a number. This accepts only non-empty strings
# made of decimal digits and rejects everything else. See:
#  https://stackoverflow.com/q/806906
isnumber() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	case "$1" in '' | *[!0-9]*) return 1 ;; esac
}

# Verifies that all parameters are readable files. Each outcome is logged
# unless -q is set. Without arguments it fails with BASE_RC_ARG_NO.
# Return code:
#  - 0 when all files are readable.
#  - otherwise a count of the unreadable files that starts from
#    BASE_RC_ARG_NE: one miss yields BASE_RC_ARG_NE, each further miss adds
#    one, capped so the result stays below BASE_RC_MAXVAL.
# Usage: isreadable [-q] fle1 [fle2 ...]
# Options: -q (quiet mode - suppress found/missing logs, errors still log)
isreadable() {
	local cnt=0 fle max=$((BASE_RC_MAXVAL - BASE_RC_ARG_NE)) qui=false
	[ "${1-}" = -q ] && {
		qui=true
		shift
	}
	[ $# -gt 0 ] || {
		loge No files specified to check.
		return $BASE_RC_ARG_NO
	}
	for fle; do
		if [ -r "$fle" ]; then
			[ "$qui" = false ] && log "$fle" is readable.
		else
			[ "$qui" = false ] && logw "$fle" is not readable.
			cnt=$((cnt + 1))
		fi
		[ "$cnt" -lt "$max" ] || {
			loge "Unreadable file count is capped at $max."
			break
		}
	done
	[ "$cnt" -eq 0 ] || return $((BASE_RC_ARG_NE + cnt - 1))
}

# Determines whether the script runs as the root user, based on the numeric
# UID from id -u. Returns 0 for UID 0, 1 otherwise, and the code of a failed id
# call after logging it. Unlike beroot, it does not call die.
isroot() {
	local err uid
	uid="$(id -u 2>&1)" || {
		err=$?
		loge "$uid"
		return $err
	}
	[ "$uid" -eq 0 ]
}

# Verifies that the running script matches the SHA-1 hash in its BASE_APP_HASH
# line. Extracts the hash with grep, head, and awk, strips the line from a copy
# under $BASE_WIP, and checks the copy with shasum. Calls die when the script
# is not readable.
issolid() {
	cmd_exists -q shasum || return
	local \
		err \
		fle="$0" \
		hsh \
		lne \
		tmp="$BASE_WIP"/hashless \
		pat=^BASE_APP_HASH
	isreadable -q "$fle" || die File "$fle" is not readable.
	lne="$(
		grep --regexp "$pat" "$fle"
	)" || {
		err=$?
		loge File "$fle" doesn\'t have a hash.
		return $err
	}
	hsh="$(
		printf %s "$lne" | head -n 1 | awk -F = '{print $2}'
	)" || {
		err=$?
		loge File "$fle" has hash with unknown format: "$lne".
		return $err
	}
	grep --invert-match --regexp "$pat" "$fle" >"$tmp" || {
		err=$?
		loge Couldn\'t strip the hash line from "$fle".
		return $err
	}
	printf %s\ \ %s "$hsh" "$tmp" | shasum --check --status || {
		err=$?
		loge Hash of "$fle" does not match "$hsh".
		return $err
	}
	log File "$fle" is solid.
}

# Verifies that all parameters are writable files or creatable if missing. A
# missing file is created and removed again to prove it. Each outcome is logged
# unless -q is set. Without arguments it fails with BASE_RC_ARG_NO.
# Return code:
#  - 0 when all files are writable or creatable.
#  - otherwise a count of the unwritable files that starts from
#    BASE_RC_ARG_NE: one miss yields BASE_RC_ARG_NE, each further miss adds
#    one, capped so the result stays below BASE_RC_MAXVAL.
# Usage: iswritable [-q] fle1 [fle2 ...]
# Options: -q (quiet mode - suppress found/missing logs, errors still log)
iswritable() {
	local cnt=0 fle max=$((BASE_RC_MAXVAL - BASE_RC_ARG_NE)) qui=false
	[ "${1-}" = -q ] && {
		qui=true
		shift
	}
	[ $# -gt 0 ] || {
		loge No files specified to check.
		return $BASE_RC_ARG_NO
	}
	for fle; do
		if file_exists -q "$fle"; then
			if [ -w "$fle" ]; then
				[ "$qui" = false ] && log "$fle" is writable.
			else
				[ "$qui" = false ] && logw "$fle" is not writable.
				cnt=$((cnt + 1))
			fi
		elif touch -- "$fle" 2>/dev/null; then
			rm -- "$fle"
			[ "$qui" = false ] && log "$fle" is writable.
		else
			[ "$qui" = false ] && logw "$fle" is not writable.
			cnt=$((cnt + 1))
		fi
		[ "$cnt" -lt "$max" ] || {
			loge "Unwritable file count is capped at $max."
			break
		}
	done
	[ "$cnt" -eq 0 ] || return $((BASE_RC_ARG_NE + cnt - 1))
}

# The information logger prints to stderr unless --quiet is set. A
# non-interactive shell also appends the message to the log file.
log() {
	local tms
	tms="$(timestamp)" || exit $?
	[ "$BASE_QUIET" = false ] &&
		printf >&2 '%s%s%s %s\n' "$BASE_FMT_GREEN" "$tms" "$BASE_FMT_RESET" "$*"
	base_is_interactive || base_write_to_file "$tms" i "$*"
}

# The error logger always prints to stderr. A non-interactive shell also
# appends the message to the log file.
loge() {
	local tms
	tms="$(timestamp)" || exit $?
	printf >&2 '%s%s%s %s\n' "$BASE_FMT_RED" "$tms" "$BASE_FMT_RESET" "$*"
	base_is_interactive || base_write_to_file "$tms" e "$*"
}

# The warning logger prints to stderr unless --quiet is set. A non-interactive
# shell also appends the message to the log file.
logw() {
	local tms
	tms="$(timestamp)" || exit $?
	[ "$BASE_QUIET" = false ] &&
		printf >&2 '%s%s%s %s\n' "$BASE_FMT_YELLOW" "$tms" "$BASE_FMT_RESET" "$*"
	base_is_interactive || base_write_to_file "$tms" w "$*"
}

# Deletes a key from the key-value store and drops the directories it leaves
# empty. The parameters are the map name and the key.
map_del() {
	[ $# -eq 2 ] || {
		loge Expected two arguments, got "$#".
		return $BASE_RC_ARG_NO
	}
	local \
		dir="$BASE_WIP"/map \
		key="$2" \
		nme="$1"
	local fle="$dir/$nme/$key"
	cmd_run -q rm -- "$fle" || return
	isempty "$dir/$nme" || return 0
	cmd_run -q rmdir -- "$dir/$nme"
	isempty "$dir" || return 0
	cmd_run -q rmdir -- "$dir"
}

# Prints a value from the key-value store. The parameters are the map name and
# the key. A missing key logs one error and fails.
map_get() {
	[ $# -eq 2 ] || {
		loge Expected two arguments, got "$#".
		return $BASE_RC_ARG_NO
	}
	local \
		dir="$BASE_WIP"/map \
		err \
		key="$2" \
		nme="$1" \
		val
	local fle="$dir/$nme/$key"
	isreadable -q "$fle" || {
		err=$?
		loge "$fle" is not readable.
		return $err
	}
	val="$(cat "$fle" 2>&1)" || {
		err=$?
		loge "$val"
		return $err
	}
	printf %s "$val"
}

# Adds a key-value pair to the key-value store, overwriting an existing key.
# The store lives under $BASE_WIP/map, with one directory per map and one file
# per key. The parameters are the map name, the key, and the value.
map_put() {
	[ $# -eq 3 ] || {
		loge Expected three arguments, got "$#".
		return $BASE_RC_ARG_NO
	}
	local \
		dir="$BASE_WIP"/map \
		key="$2" \
		nme="$1" \
		val="$3"
	[ -d "$dir" ] || mkdir "$dir"
	[ -d "$dir/$nme" ] || mkdir "$dir/$nme"
	printf %s "$val" >"$dir/$nme/$key"
}

# Converts all .log files in the current directory to .gpx files. The check
# inside the loop skips the unmatched glob literal but keeps dangling links.
# gpsbabel reads its arguments as a sequence. Each -f and -F file uses the
# format set by the -i or -o preceding it, so sorting the options breaks the
# call. gpsbabel may also reject long option names, so the call uses short
# ones.
nmea2gpx() {
	cmd_exists gpsbabel || return
	local fle
	for fle in ./*.log; do
		[ -e "$fle" ] || [ -L "$fle" ] || continue
		cmd_run gpsbabel \
			-i nmea \
			-f "$fle" \
			-o gpx \
			-F "${fle%.log}.gpx"
	done
}

# Converts all PDF files in the current directory to JPEG files.
pdf2jpg() {
	base_pdf2img -jpeg
}

# Converts all PDF files in the current directory to PNG files.
pdf2png() {
	base_pdf2img -png
}

# Reads tab-separated rows from stdin and draws an ASCII table with sized
# columns, treating the first row as the header. Expects input as:
# {
# 	printf 'ID\tNAME\tTITLE\n'
# 	printf '123456789\tJohn Foo\tDirector\n'
# 	printf '12\tMike Bar\tEngineer\n'
# } | prettytable
# It produces output:
# +-----------+----------+----------+
# |ID         |NAME      |TITLE     |
# +-----------+----------+----------+
# |123456789  |John Foo  |Director  |
# |12         |Mike Bar  |Engineer  |
# +-----------+----------+----------+
# The sed script turns the padding of the three border lines into dashes. Sed
# is available on any Unix-like system. The implementation is inspired by
# Jakob Westhoff:
#  https://github.com/jakobwesthoff/prettytable.sh
prettytable() {
	cmd_exists -q column || return
	local bdy col hdr inp
	inp="$(cat)"
	hdr="$(printf %s "$inp" | head -n 1)" || handle_pipefails $?
	bdy="$(printf %s "$inp" | tail -n +2)" || handle_pipefails $?
	col="$(printf %s "$hdr" | awk -F\\t '{print NF}')"
	{
		base_prettytable_separator "$col"
		printf %s\\n "$hdr" | base_prettytable_prettify
		base_prettytable_separator "$col"
		printf %s\\n "$bdy" | base_prettytable_prettify
		base_prettytable_separator "$col"
	} |
		column -s '	' -t |
		sed "1s/ /-/g;3s/ /-/g;\$s/ /-/g"
}

# Prints uptime in a human-readable format after an arrow, using the sed and tr
# commands, available on any Unix-like system. Prints the arrow with the error
# code when uptime is missing. See:
#  https://stackoverflow.com/q/28353409
prettyuptime() {
	cmd_exists -q uptime || {
		local err=$?
		printf '↑ err=%d' "$err"
		return $err
	}
	uptime | sed -E '
		s/^[^,]*up *//
		s/mins/minutes/
		s/hrs?/hours/
		s/([[:digit:]]+):0?([[:digit:]]+)/\1 hours, \2 minutes/
		s/^1 hours/1 hour/
		s/ 1 hours/ 1 hour/
		s/min,/minutes,/
		s/ 0 minutes,/ less than a minute,/
		s/ 1 minutes/ 1 minute/
		s/  / /
		s/, *[[:digit:]]* users?.*//
		s/^/↑ /
	' | tr -d \\n
}

# Resolves a file's absolute directory by changing into its dirname and
# printing pwd -P, which expands any symlinks in the path. Empties CDPATH so cd
# resolves only the given path, and \cd bypasses any alias. Calls die on
# failure. See the description of realpath.
realdir() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local dir fle="$1"
	dir="$(dirname -- "$fle" 2>&1)" || die "$dir"
	dir="$(CDPATH='' \cd -- "$dir" 2>&1 && pwd -P)" || die "$dir"
	printf %s "$dir"
}

# Builds a file's absolute path by joining the symlink-resolved directory
# from realdir with the file's basename. A symlink in the last component stays
# unresolved, unlike in the realpath command. Calls die on failure. See:
#  https://stackoverflow.com/q/3915040
realpath() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	local dir nme fle="$1"
	dir="$(realdir "$fle")" || die
	nme="$(basename -- "$fle" 2>&1)" || die "$nme"
	[ / = "$dir" ] && printf /%s "$nme" || printf %s/%s "$dir" "$nme"
}

# Runs a command up to max attempts (-n num, default 5) with exponential
# backoff (1 s, 2 s, 4 s, ...), skipping the wait after the last attempt. Logs
# each attempt and exit code, plus a final error if all are exhausted. Stops
# after the first attempt, without sleeping or retrying, when the command
# itself is missing, since a missing command will not appear between
# attempts. Returns the last exit code on failure. Without a command or with an
# invalid count it fails with BASE_RC_ARG_NO.
# Usage: retry [-n num] cmd [arg ...]
retry() {
	local cnt=1 dly=1 err max=5
	[ "${1-}" = -n ] && {
		[ -n "${2-}" ] || {
			loge No count specified for -n.
			return $BASE_RC_ARG_NO
		}
		[ "$2" -ge 1 ] 2>/dev/null || {
			loge Invalid -n count="$2", needs a positive integer.
			return $BASE_RC_ARG_NO
		}
		max="$2"
		shift 2
	}
	[ $# -gt 0 ] || {
		loge No command specified to retry.
		return $BASE_RC_ARG_NO
	}
	while [ "$cnt" -le "$max" ]; do
		log Retry "$cnt"/"$max".
		cmd_run "$@" && return
		err=$?
		[ "$err" -eq $BASE_RC_CMD_NF ] && return $err
		[ "$cnt" -lt "$max" ] && {
			log Sleeping "$dly"s before next retry.
			sleep "$dly"
		}
		dly=$((dly * 2))
		cnt=$((cnt + 1))
	done
	loge All "$max" retries exhausted.
	return $err
}

# Reverses the characters of every line from the operand files or stdin,
# replacing the non-standard rev command. Relies on the awk command, which
# exists on any POSIX system. Some awk implementations reverse bytes rather
# than multibyte characters, so UTF-8 input may differ from rev.
rev() {
	awk '{
		out = ""
		for (pos = length($0); pos > 0; pos--) out = out substr($0, pos, 1)
		print out
	}' "$@"
}

# Prints the semantic version that ends a string. Prints 0.0.0+nil and returns
# grep's code when there is none. A version may follow any prefix, such as v,
# but not a digit or a digit and a dot, which rejects leading zeros and more
# than three numeric parts. See:
#  https://semver.org
#  1.2.3
#  1.2.3+meta
#  1.2.3-4-alpha
# Uses GNU grep with PCRE option and fails with BASE_RC_CMD_NF without it.
# Probes support by matching against the always-empty /dev/null. grep exits 0
# for a match, 1 for no match, and 2 or higher for a real error, such as an
# unrecognized option. A match is impossible here, so an exit code of 1 or less
# means grep understood the option, while 2 or higher means it did not.
semver() {
	[ $# -eq 1 ] || {
		loge Expected a single argument, got "$#".
		return $BASE_RC_ARG_NO
	}
	cmd_run grep --perl-regexp . /dev/null || {
		[ $? -le 1 ] || {
			loge GNU grep is required.
			return $BASE_RC_CMD_NF
		}
		log GNU grep check passed.
	}
	local ret=0 ver
	ver="$(
		printf %s "$1" |
			grep --only-matching --perl-regexp \
				'(?<!\d)(?<!\d\.)(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-((?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?(?:\+([0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*))?$' 2>&1
	)" || {
		ret=$?
		loge "$ver, err=$ret."
		ver=0.0.0+nil
	}
	printf %s "$ver"
	return "$ret"
}

# Asks for permission to continue. Returns BASE_RC_CON_NO unless the answer is
# y or Y, and BASE_RC_CON_TO if no answer arrives within 20 seconds. Returns 0
# at once with --yes. If parameters are provided, they are used as the
# question. Otherwise, the default message is used.
#
# A watchdog process sleeps for the timeout and then kills the parent and its
# children through their shared process group, which the negative parent PID
# names. The TERM trap then restores the base_sig_cleanup trap and the saved
# TTY settings, and prints the newline that the prompt lacks. The question
# prints without a newline so the answer stays on the same line, and it is not
# logged. head reads a single character from stdin in raw mode. An answer in
# time restores the same trap and settings, prints the missing newline, and
# kills the watchdog. The code of the wait command is ignored because the
# watchdog was just killed.
should_continue() {
	[ $BASE_SHOULD_CON = true ] && return
	local ans dad="$$" dog msg old tmo=20
	old="$(stty -g 2>&1)" || die "$old"
	trap '
		trap base_sig_cleanup TERM
		stty "$old"
		printf \\n
		logw User did not respond.
		return $BASE_RC_CON_TO
	' TERM
	set +m
	(
		sleep "$tmo"
		kill -- -$dad
	) &
	dog="$!"
	set -m
	log "Parent process $dad created watchdog process $dog."
	msg="${*:-Do you want to continue}"
	printf '%s? [y/N] ' "$msg"
	stty raw -echo
	ans=$(head -c 1 2>&1) || die "$ans"
	trap base_sig_cleanup TERM
	stty "$old"
	printf \\n
	kill "$dog"
	set +m
	wait "$dog" || :
	set -m
	log "Parent process $dad terminated watchdog process $dog."
	case "$ans" in
	[yY]) log User chose to continue. ;;
	*)
		log User chose not to continue.
		return $BASE_RC_CON_NO
		;;
	esac
}

# Prints the current time as YYYYMMDD-HH:MM:SS. Exits if date fails.
timestamp() {
	local err tms
	tms="$(date +%Y%m%d-%H:%M:%S 2>&1)" || {
		err=$?
		printf >&2 %s\\n "$tms"
		exit $err
	}
	printf %s "$tms"
}

# Redirects input to the logger line by line. Useful for logging multiple lines
# of output. To handle both standard and error output, use the following
# trick:
# {
# 	a-command \
# 		2>&1 1>&3 3>&- | tologe
# } \
# 	3>&1 1>&2 | tolog
# The order of lines across the two streams stays indeterminate. See:
#  https://stackoverflow.com/q/9112979
tolog() {
	local lne
	while IFS= read -r lne; do log "$lne"; done
}

# Redirects input to the error logger line by line. See the comment for tolog.
tologe() {
	local lne
	while IFS= read -r lne; do loge "$lne"; done
}

# Renames files and directories under the current directory to lowercase,
# children before parents. Changes only the last path component because the
# parents still have their old names at that point. Skips hidden entries. Logs
# an error and keeps both entries when the target already exists. The -ef test
# tells that apart from one entry that a case-insensitive filesystem reports
# under both names. Logs a failed rename without stopping.
# Uses -ef, which most shells support:
#  shellcheck disable=SC3013
tolower() {
	local dst nme out src
	find . -depth -not -path . -not -path '*/.*' |
		while IFS= read -r src; do
			nme="$(
				printf %s "${src##*/}" |
					tr '[:upper:]' '[:lower:]' 2>&1
			)" || die "$nme"
			dst="${src%/*}/$nme"
			if [ "$src" = "$dst" ]; then
				log "$src"
			elif { [ -e "$dst" ] || [ -L "$dst" ]; } && [ ! "$src" -ef "$dst" ]; then
				loge "$src->$dst: Target exists."
			elif out="$(mv -f "$src" "$dst" 2>&1)"; then
				log "$src->$dst."
			else
				loge "$src->$dst: $out."
			fi
		done
}

# Redirects input to tsout line by line.
totsout() {
	local lne
	while IFS= read -r lne; do tsout "$lne"; done
}

# Prints all parameters after a timestamp.
tsout() {
	local tms
	tms="$(timestamp)" || exit $?
	printf '%s %s\n' "$tms" "$*"
}

# Checks whether all URLs exist. Any returned HTTP code counts as success, and
# cmd_run logs it along with any curl failure. Returns the code of the last
# failed URL. Without arguments it fails with BASE_RC_ARG_NO.
url_exists() {
	[ $# -gt 0 ] || {
		loge No URLs specified to check.
		return $BASE_RC_ARG_NO
	}
	local ret=0 url
	for url; do
		cmd_run curl \
			--head \
			--output /dev/null \
			--show-error \
			--silent \
			--write-out %\{http_code\}\\n \
			-- "$url" || ret=$?
	done
	return $ret
}

# Verifies the existence of all users. Every user found or missing is logged
# unless -q is set. Without arguments it fails with BASE_RC_ARG_NO. Relies on
# the id command, which exists on any POSIX system.
# Return code:
#  - 0 when all users exist.
#  - otherwise a count of the missing users that starts from BASE_RC_ARG_NE:
#    one missing yields BASE_RC_ARG_NE, each further miss adds one, capped so
#    the result stays below BASE_RC_MAXVAL.
# Usage: user_exists [-q] usr1 [usr2 ...]
# Options: -q (quiet mode - suppress found/missing logs, errors still log)
user_exists() {
	local cnt=0 max=$((BASE_RC_MAXVAL - BASE_RC_ARG_NE)) qui=false usr
	[ "${1-}" = -q ] && {
		qui=true
		shift
	}
	[ $# -gt 0 ] || {
		loge No users specified to check.
		return $BASE_RC_ARG_NO
	}
	for usr; do
		if id -- "$usr" >/dev/null 2>&1; then
			[ "$qui" = false ] && log User "$usr" exists.
		else
			[ "$qui" = false ] && logw "$usr": No such user.
			cnt=$((cnt + 1))
		fi
		[ "$cnt" -lt "$max" ] || {
			loge "Missing user count is capped at $max."
			break
		}
	done
	[ "$cnt" -eq 0 ] || return $((BASE_RC_ARG_NE + cnt - 1))
}

# Checks that every argument names a defined variable. A name has to be a
# POSIX identifier: [A-Za-z_][A-Za-z0-9_]*. It is read with the ${name-}
# expansion, which keeps set -o nounset from failing on an undefined name.
# Each check is logged unless -q is set. A set variable appears with its
# value, an unset or null one by name, and an invalid or unreadable name as an
# error. With no arguments it fails with BASE_RC_ARG_NO.
# Return code:
#  - 0 when all variables are set and not null.
#  - otherwise a count of the failed checks that starts from BASE_RC_ARG_NE:
#    one failure yields BASE_RC_ARG_NE, each further failure adds one, capped
#    so the result stays below BASE_RC_MAXVAL.
# Usage: var_exists [-q] var1 [var2 ...]
# Options: -q (quiet mode - suppress errors and logs)
var_exists() {
	local cnt=0 max=$((BASE_RC_MAXVAL - BASE_RC_ARG_NE)) qui=false val var
	[ "${1-}" = -q ] && {
		qui=true
		shift
	}
	[ $# -eq 0 ] && {
		[ "$qui" = false ] && loge No variables specified to check.
		return $BASE_RC_ARG_NO
	}
	for var; do
		case "$var" in
		'' | [!A-Za-z_]* | *[!A-Za-z0-9_]*)
			[ "$qui" = false ] && loge "Invalid variable name $var."
			cnt=$((cnt + 1))
			;;
		*)
			if ! eval "val=\${$var-}"; then
				[ "$qui" = false ] && loge "Failed to read variable $var."
				cnt=$((cnt + 1))
			elif [ -n "$val" ]; then
				[ "$qui" = false ] && log "Variable $var is set to $val."
			else
				[ "$qui" = false ] && log "Variable $var is unset or null."
				cnt=$((cnt + 1))
			fi
			;;
		esac
		[ "$cnt" -lt "$max" ] || {
			[ "$qui" = false ] && logw "Failed variable count is capped at $max."
			break
		}
	done
	[ "$cnt" -eq 0 ] || return $((BASE_RC_ARG_NE + cnt - 1))
}

# Compares two versions and returns 0 if the first parameter is greater than
# or equal to the second, or 1 otherwise. Logs a sort failure and returns
# its code. Uses single-letter sort options for compatibility. See:
#  https://unix.stackexchange.com/q/285924
ver_ge() {
	[ $# -eq 2 ] || {
		loge Expected two arguments, got "$#".
		return $BASE_RC_ARG_NO
	}
	printf %s\\n "$2" "$1" | sort -cV >/dev/null 2>&1
	local err=$?
	[ $err -lt 2 ] && return $err
	loge Sort failed with $err.
	return $err
}

# Converts all video files in the current directory to MP3 files, then offers
# to remove the originals. Declining is not an error. find matches the avi,
# flv, m4v, mkv, mov, mp4, mpg, ogv, ts, webm, and wmv extensions and returns
# early if none are found. xargs trims the padding that wc adds to the count.
# The confirmation message is deliberately not indented. Leading tabs would
# appear verbatim in the prompt. ffmpeg treats options as positional. An option
# before -i applies to the input and the rest apply to the output, so only the
# output options after -i are sorted. The -q:a 0 option requests libmp3lame's
# highest VBR quality (V0), letting the bitrate adapt to content complexity
# instead of spending a fixed rate on simple passages. No -ar option is given,
# so ffmpeg keeps the source sample rate when libmp3lame supports it directly,
# such as 44100, 48000, or 32000. Otherwise every file, most often 48 kHz
# video audio, would drop to 44100.
vid2aud() {
	cmd_exists ffmpeg || return
	iswritable . || return
	local cnt dst end='' err lst msg src
	lst=$(
		find . -maxdepth 1 -type f \( \
			-name '*.[Aa][Vv][Ii]' -o \
			-name '*.[Ff][Ll][Vv]' -o \
			-name '*.[Mm]4[Vv]' -o \
			-name '*.[Mm][Kk][Vv]' -o \
			-name '*.[Mm][Oo][Vv]' -o \
			-name '*.[Mm][Pp]4' -o \
			-name '*.[Mm][Pp][Gg]' -o \
			-name '*.[Oo][Gg][Vv]' -o \
			-name '*.[Tt][Ss]' -o \
			-name '*.[Ww][Ee][Bb][Mm]' -o \
			-name '*.[Ww][Mm][Vv]' \
			\) 2>&1
	) || {
		err=$?
		loge Something went wrong: "$lst"
		return $err
	}
	[ -z "$lst" ] && {
		log Nothing to convert.
		return 0
	}
	cnt="$(printf %s\\n "$lst" | wc -l | xargs)" || {
		err=$?
		loge Something went wrong: "$cnt"
		return $err
	}
	printf %s\\n "$lst" |
		while IFS= read -r src; do
			src="${src#./}"
			isreadable "$src" || exit
			dst="${src%.*}".mp3
			file_exists -q "$dst" && {
				loge "$dst" already exists.
				exit $BASE_RC_ARG_NE
			}
			cmd_run ffmpeg \
				-nostdin \
				-i "$src" \
				-ac 2 \
				-f mp3 \
				-q:a 0 \
				-vn \
				"$dst"
		done || return
	[ "$cnt" -ne 1 ] && end=s
	msg="Remove the following source file$end:
$lst
Total $cnt file$end"
	should_continue "$msg" || return 0
	printf %s\\n "$lst" |
		while IFS= read -r src; do
			cmd_run rm -f -- "$src" || continue
		done
}

# Downloads a video from YouTube or another host supported by yt-dlp. Passes
# all parameters to yt-dlp. Embeds chapters, metadata, subtitles, and the
# thumbnail into an MKV file.
ytda() {
	cmd_run yt-dlp \
		--concurrent-fragments 4 \
		--cookies-from-browser chrome \
		--embed-chapters \
		--embed-metadata \
		--embed-subs \
		--embed-thumbnail \
		--file-access-retries 10 \
		--format 'bestvideo*+bestaudio/best' \
		--format-sort res \
		--merge-output-format mkv \
		--output "%(uploader)s-%(upload_date)s-%(title)s.%(ext)s" \
		--retry-sleep http:exp=1:120 \
		--sponsorblock-mark sponsor \
		--sub-langs 'en.*,he.*' \
		--trim-filenames 120 \
		"$@"
}

# Logs the program name, process ID, user name, and lifespan before exit.
# Avoids calling die() because this function runs during exit handling.
# Note that A && B || C is not if-then-else:
#  shellcheck disable=SC2015
base_bye() {
	local err=$? dur msg usr
	dur="$(chrono_sto lifespan)" || dur=err
	usr="$(id -nu 2>&1)" || {
		loge "$usr".
		usr=err
	}
	msg="${BASE_IAM}[$$] $usr \o ~ $dur"
	[ $err -eq 0 ] && log "$msg." || logw "$msg, err=$err."
}

# Asks to continue if other instances are running and calls cya on refusal.
# Finds process IDs of all possible instances in <dir-wip>/<script-name.*>/pid
# and writes them to a named pipe, which keeps the counting loop in the current
# shell. The loop counts only running processes. Writes the PID of this
# instance afterward, so the count excludes it.
base_check_instance() {
	local \
		ins=0 \
		end \
		pid="$BASE_WIP"/pid \
		pip="$BASE_WIP"/pip \
		pro \
		vrb
	mkfifo "$pip"
	find "$BASE_WIP/../$BASE_IAM".* -name "pid" -exec cat {} \; >"$pip" &
	while read -r pro; do
		kill -0 "$pro" >/dev/null 2>&1 && ins=$((ins + 1))
	done <"$pip"
	echo $$ >"$pid"
	[ $ins -ne 0 ] || return 0
	if [ $ins -gt 1 ]; then
		end=es
		vrb=are
	else
		end=e
		vrb=is
	fi
	should_continue "$ins instanc$end of $BASE_IAM $vrb running, continue" ||
		cya Stop working.
}

# Continues only if shellbase meets the caller's minimum required version, set
# in BASE_MIN_VERSION. Skips the check without that variable.
base_check_version() {
	if var_exists -q BASE_MIN_VERSION; then
		ver_ge "$BASE_VERSION" "$BASE_MIN_VERSION" ||
			die "Shellbase is $BASE_VERSION, needs $BASE_MIN_VERSION or above."
	fi
}

# Handles exit and runs on EXIT. Any first parameter suppresses the exit
# call. With --keep-wip, moves the WIP directory to a per-user path, replacing
# the one of the last finished instance. Otherwise deletes it. Calls base_bye
# just before moving or deleting the WIP directory. The (exit $err) subshell
# restores the exit code for base_bye to read.
# Note that A && B || C is not if-then-else:
#  shellcheck disable=SC2015
base_cleanup() {
	local err=$? out who wip
	trap - HUP EXIT INT QUIT TERM
	if [ "$BASE_KEEP_WIP" = true ]; then
		who="$(id -nu 2>&1)" || {
			loge "$who".
			who=none
		}
		wip="${BASE_WIP%.*}-$who"
		if out="$(rm -fr "$wip" 2>&1)"; then
			(exit $err) && base_bye || base_bye
			mv "$BASE_WIP" "$wip" || :
		else
			loge "$out".
			(exit $err) && base_bye || base_bye
			rm -fr "$BASE_WIP" || :
		fi
	else
		(exit $err) && base_bye || base_bye
		rm -fr "$BASE_WIP" || :
	fi
	[ -n "${1+x}" ] || exit $err
}

# Displays the shellbase banner. Width: 78 characters. Height: 8 lines.
# Generated with the Georgia 11 font by Richard Sabey
# <cryptic_fan@hotmail.com> (September 2003):
#  http://patorjk.com/software/taag/#p=display&f=Georgia11&t=shellbase
base_display_banner() {
	cmd_exists -q base64 || return
	printf \
		'ICAgICAgICAgICAgICwsICAgICAgICAgICAgICAgICAsLCAgICAsLCAgLCwgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgCiAgICAgICAgICAgYDdNTSAgICAgICAgICAgICAgIGA3TU0gIGA3TU0gKk1NICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgIAogICAgICAgICAgICAgTU0gICAgICAgICAgICAgICAgIE1NICAgIE1NICBNTSAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAKICAgICxwUCJZYmQgIE1NcE1NTWIuICAuZ1AiWWEgICBNTSAgICBNTSAgTU0sZE1NYi4gICAsNiJZYi4gICxwUCJZYmQgIC5nUCJZYSAgCiAgICA4SSAgIGAiICBNTSAgICBNTSAsTScgICBZYiAgTU0gICAgTU0gIE1NICAgIGBNYiA4KSAgIE1NICA4SSAgIGAiICxNJyAgIFliIAogICAgYFlNTU1hLiAgTU0gICAgTU0gOE0iIiIiIiIgIE1NICAgIE1NICBNTSAgICAgTTggICxwbTlNTSAgYFlNTU1hLiA4TSIiIiIiIiAKICAgIEwuICAgSTggIE1NICAgIE1NIFlNLiAgICAsICBNTSAgICBNTSAgTU0uICAgLE05IDhNICAgTU0gIEwuICAgSTggWU0uICAgICwgCiAgICBNOW1tbVAnLkpNTUwgIEpNTUwuYE1ibW1kJy5KTU1MLi5KTU1MLlBeWWJtZFAnICBgTW9vOV5Zby5NOW1tbVAnICBgTWJtbWQnIAo=' |
		base64 --decode
}

# Prints the usage instructions, followed by BASE_APP_USAGE if it is set.
base_display_usage() {
	base_display_banner
	printf \\n
	local use
	use="$(
		cat <<-EOM 2>&1
			Usage: $BASE_IAM [-d] [-h] [-k] [-q] [-t] [-v] [-w] [-x] [-y] ...

			Arguments:
			  -d, --dir-wip     Allows specifying a custom directory for work in
			                    progress, with the default being /tmp.
			  -h, --help        Displays the help message.
			  -k, --keep-wip    Preserves the work in progress directory upon
			                    exiting.
			  -q, --quiet       Suppresses information and warning logs.
			  -t, --trace       Displays information and warning logs.
			  -v, --version     Displays the version number.
			  -w, --warranty    Outputs the warranty statement to stdout.
			  -x, --execute     Prints each command before its execution.
			  -y, --yes         Automatically responds yes to the should_continue
			                    prompt without interruption.
		EOM
	)" || die "$use"
	var_exists -q BASE_APP_USAGE &&
		printf %s\\n "$use" "$BASE_APP_USAGE" ||
		printf %s\\n "$use"
}

# Prints the shellbase version, and the application version if BASE_APP_VERSION
# is set.
base_display_version() {
	var_exists -q BASE_APP_VERSION &&
		printf \
			'shellbase %s\n%s %s\n' \
			"$BASE_VERSION" "$BASE_IAM" "$BASE_APP_VERSION" | sort ||
		printf 'shellbase %s\n' "$BASE_VERSION"
}

# Prints the license text, followed by BASE_APP_WARRANTY if it is set. The 0BSD
# license is intentionally written without line breaks.
base_display_warranty() {
	base_display_banner
	printf \\n
	local war
	war="$(
		cat <<-EOM 2>&1
			Copyright 2020-2027 David Rabkin

			Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted.

			THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
		EOM
	)" || die "$war"
	var_exists -q BASE_APP_WARRANTY &&
		printf '%s\n\n%s\n' "$war" "$BASE_APP_WARRANTY" ||
		printf %s\\n "$war"
}

# Terminates with the error code given as the first parameter, defaulting to
# zero when omitted. Called from cya and die. In interactive mode, avoids
# killing the shell. It logs the outcome and returns the error code instead of
# exiting.
base_exit() {
	local err="${1:-0}" msg=Still\ alive
	base_is_interactive || exit "$err"
	if [ "$err" -eq 0 ]; then
		log "$msg."
	else
		logw "$msg, err=$err."
	fi
	return "$err"
}

# Logs the program name, process ID, and user name at startup, then starts the
# lifespan stopwatch.
base_hi() {
	local usr
	usr="$(id -nu 2>&1)" || die "$usr"
	log "${BASE_IAM}[$$] $usr o/"
	chrono_sta lifespan || die
}

# Converts files matching the given pattern in the current directory to JPEG,
# then offers to remove the originals.
base_img2jpg() {
	[ $# -eq 1 ] || {
		loge Expected single file pattern, got "$#".
		return $BASE_RC_ARG_NO
	}
	local pat="$1"
	cmd_exists magick || return
	cmd_run find . \
		-maxdepth 1 \
		-name "$pat" \
		-type f \
		-exec magick mogrify -format jpg -monitor {} + || return
	should_continue 'Remove the source files' || return 0
	cmd_run find . \
		-maxdepth 1 \
		-name "$pat" \
		-type f \
		-exec rm -f {} +
}

# Determines whether the shell is running in interactive mode.
if inside "$-" i; then
	base_is_interactive() {
		true
	}
else
	base_is_interactive() {
		false
	}
fi

# Runs the [ -t 1 ] check once at source time because it returns false inside a
# command substitution, whose stdout is a pipe. Sets the color codes only when
# stdout is a terminal and defines base_is_tty accordingly.
if [ -t 1 ]; then
	BASE_FMT_GREEN=$(printf '\033[32m')
	BASE_FMT_RED=$(printf '\033[31m')
	BASE_FMT_RESET=$(printf '\033[0m')
	BASE_FMT_YELLOW=$(printf '\033[33m')
	base_is_tty() {
		true
	}
else
	BASE_FMT_GREEN=''
	BASE_FMT_RED=''
	BASE_FMT_RESET=''
	BASE_FMT_YELLOW=''
	base_is_tty() {
		false
	}
fi

# Sets the script name without the extension, if any. Creates a working
# directory, where busybox mktemp requires six Xs. Creates the log file so it
# is writable. Otherwise base_write_to_file skips every write because [ -w ] is
# false on a missing file. Reports failures with printf because the loggers
# need BASE_LOG.
base_init_workspace() {
	local err
	BASE_IAM="$(basename -- "$0" 2>&1)" || {
		err=$?
		printf >&2 %s\\n "$BASE_IAM"
		exit $err
	}
	BASE_IAM="${BASE_IAM%.*}"
	BASE_WIP="$(mktemp -d "$BASE_DIR_WIP/$BASE_IAM.XXXXXX" 2>&1)" || {
		err=$?
		printf >&2 %s\\n "$BASE_WIP"
		exit $err
	}
	BASE_LOG="$BASE_WIP"/log
	readonly \
		BASE_IAM \
		BASE_LOG \
		BASE_WIP
	: >"$BASE_LOG" 2>/dev/null || {
		err=$?
		printf >&2 %s\\n "Unable to create $BASE_LOG."
		exit $err
	}
}

# Loops through arguments before any logging and only notes those with
# 'do-and-exit' logic. Sets global variables and handles signals. See:
#  https://mywiki.wooledge.org/SignalTrap
# Checks the required version. Detects running processes with the same name and
# asks to continue if found. Then handles the noted options, where usage takes
# priority over version and version over warranty.
base_main() {
	local arg use=false ver=false war=false
	for arg; do
		case "$arg" in
		-h | --help) use=true ;;
		-v | --version) ver=true ;;
		-w | --warranty) war=true ;;
		esac
	done
	base_init_workspace
	base_hi
	trap base_cleanup EXIT
	trap base_sig_cleanup HUP INT QUIT TERM
	base_check_version
	base_check_instance
	[ false = $use ] || {
		base_display_usage
		cya
	}
	[ false = $ver ] || {
		base_display_version
		cya
	}
	[ false = $war ] || {
		base_display_warranty
		cya
	}
}

# Converts all PDF files in the current directory to image files. The only
# parameter selects the image format, -jpeg or -png.
base_pdf2img() {
	[ $# -ne 0 ] || {
		loge No format specified to convert.
		return $BASE_RC_ARG_NO
	}
	local fle fmt="$1"
	case "$fmt" in
	-jpeg) log Convert PDF files to JPEG. ;;
	-png) log Convert PDF files to PNG. ;;
	*)
		loge Unable to convert PDF files to unsupported format "$fmt".
		return $BASE_RC_ARG_NO
		;;
	esac
	for fle in *.pdf; do
		cmd_run pdftoppm "$fmt" -- "$fle" "${fle%.*}"
	done
}

# Adds vertical borders. Prepends a bar to each line, appends a tab, and places
# a bar after every tab.
base_prettytable_prettify() {
	sed "s/^/|/;s/\$/	/;s/	/	|/g"
}

# Adds a horizontal line with column separators. The parameter is the column
# count.
base_prettytable_separator() {
	local i="$1"
	printf +
	while [ "$i" -gt 1 ]; do
		printf \\t+
		i=$((i - 1))
	done
	printf '\t+\n'
}

# Prevents double cleanup. Some shells call EXIT after the INT handler, so it
# drops the EXIT trap before running the cleanup. See:
#  https://unix.stackexchange.com/q/57940
base_sig_cleanup() {
	local err=$?
	trap - EXIT
	base_cleanup 1
	exit $err
}

# Prints the separator that follows a time title. The parameters are the titles
# after it. Prints nothing when all are empty, ' and ' when one remains, and
# ', ' otherwise.
base_time_separator() {
	[ "$#" -gt 3 ] && {
		loge Expected at most three arguments, got "$#".
		return $BASE_RC_ARG_NO
	}
	local arg cnt=0
	for arg; do
		[ -n "$arg" ] && cnt=$((cnt + 1))
	done
	case "$cnt" in
	0) ;;
	1) printf ' and ' ;;
	*) printf ', ' ;;
	esac
}

# Formats a time title. The first parameter is a count. The second is the
# title word. Prints nothing for zero and adds a plural s above one.
base_time_title() {
	case "$1" in
	0) printf '' ;;
	1) printf %d\ %s "$1" "$2" ;;
	*) printf %d\ %ss "$1" "$2" ;;
	esac
}

# Truncates the log file when it exceeds BASE_LOG_CAP. Assumes BASE_LOG is
# writable. The caller guards that. The log call re-enters this function, which
# stops there because the file is now empty.
base_truncate() {
	[ "$(wc -c <"$BASE_LOG")" -gt "$BASE_LOG_CAP" ] || return 0
	: >"$BASE_LOG"
	log "$BASE_LOG" is truncated.
}

# Appends a log string to the log file. Skips silently when the log is not
# writable so logging never aborts the caller.
base_write_to_file() {
	[ -w "$BASE_LOG" ] || return 0
	base_truncate
	printf %s\\n "$*" >>"$BASE_LOG"
}

# Entry point. Prints the banner and returns at once in interactive mode.
# Otherwise turns on errexit, nounset, and pipefail where the shell supports
# it. Then loops through the script's arguments, handles only those with
# set-and-go logic, and keeps the rest for the client. skp drops the value of
# --dir-wip. --quiet and --trace offset each other, and a positive balance
# turns quiet mode on.
base_is_interactive && {
	base_display_banner || :
	return 0
}
set -o errexit -o nounset
(set -o pipefail 2>/dev/null) && set -o pipefail
cnt=0
skp=false
for arg; do
	shift
	case "$arg" in
	-d | --dir-wip)
		set +o nounset
		[ -n "$1" ] || {
			printf >&2 -- '--dir-wip requires a non-empty argument.\n'
			exit $BASE_RC_ARG_NO
		}
		set -o nounset
		[ -w "$1" ] || {
			printf >&2 'Unable to write to %s.\n' "$1"
			exit $BASE_RC_ARG_NO
		}
		BASE_DIR_WIP="$1"
		skp=true
		;;
	-k | --keep-wip)
		BASE_KEEP_WIP=true
		BASE_LOG_CAP=$((1024 * 1024 * 1024))
		;;
	-q | --quiet) cnt=$((cnt + 1)) ;;
	-t | --trace) cnt=$((cnt - 1)) ;;
	-x | --execute) set -x ;;
	-y | --yes) BASE_SHOULD_CON=true ;;
	*)
		if [ $skp = false ]; then
			set -- "$@" "$arg"
		else
			skp=false
		fi
		;;
	esac
done
[ "$cnt" -gt 0 ] && BASE_QUIET=true
unset arg cnt skp
readonly \
	BASE_DIR_WIP \
	BASE_FMT_GREEN \
	BASE_FMT_RED \
	BASE_FMT_RESET \
	BASE_FMT_YELLOW \
	BASE_KEEP_WIP \
	BASE_LOG_CAP \
	BASE_QUIET \
	BASE_RC_ARG_NE \
	BASE_RC_ARG_NO \
	BASE_RC_CMD_NF \
	BASE_RC_CON_NO \
	BASE_RC_CON_TO \
	BASE_RC_DIE_NO \
	BASE_RC_MAXVAL \
	BASE_SHOULD_CON \
	BASE_VERSION
base_main "$@"
