# Guidelines

shellbase is a POSIX shell framework for logging, validation, signal
handling, garbage collection, and concurrent instances.
Scripts source lib/base.sh to get its functions and variables.
Read the shared rules at
https://raw.githubusercontent.com/rdavid/prompt/master/README.txt
before starting any task, unless they are already loaded.

## Structure

The library and main artifact is lib/base.sh.
Its version variable is BASE_VERSION, not BASE_APP_VERSION.
Helper scripts and test cases live in app/.
Images for the container tests live in container/, one Containerfile each.
Targets live in *.do files, which redo executes directly.
Never edit .redo/, which holds generated build metadata.

## Build

Use redo or goredo, since make only forwards targets to redo.
Run redo lint for the linters and the function links in README.adoc.
It skips linters that aren't installed, so a pass can be partial.
Run redo test for the tests in every supported shell installed locally.
Run redo test-container for lint and tests in each container image.
It requires Podman.
Run redo all for all three targets.

## Style

In lib/base.sh, list public functions alphabetically, then base_ helpers
alphabetically, with no main.
Public functions have no prefix, and global variables start with BASE_.

## Function links

README.adoc links every public function to its line in lib/base.sh.
After any edit that shifts those lines, run ./app/update --action to
regenerate the function list.
Then update the log, loge, logw, and prettytable links in the prose by hand.
The script requires GNU grep.
With BSD grep, the macOS default, it exits 0 without checking or updating
anything.
On macOS, put GNU grep first on PATH:
  PATH=/opt/homebrew/opt/grep/libexec/gnubin:$PATH ./app/update --action

## Testing

Name success cases app/test-*-ok and failure cases app/test-*-no.
Make them executable.
A *-no script passes only when it exits non-zero.
To assert inside one, exit 0 on the wrong outcome.
Append || exit 0 to a check that should succeed.
Append && exit 0 to a check that should fail.
Run redo test-container when changing portability-sensitive shell logic,
container files, or CI behavior.
