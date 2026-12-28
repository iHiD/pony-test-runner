#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, a package with an actor named Main

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as `program`. If the traced build
# works, `program` sends @line_started and @variable_changed events, and the
# build leaves the file `.worlds-lines` to say so.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.executed_lines\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")

cd "$1" || exit 1
if [ -e .worlds-lines ]; then rm .worlds-lines; fi

# The traced build adds program/_worlds_lines.pony to the package, and the
# plugin plugin/worlds_lines.so adds calls to its tracer to main.pony. The
# image builds the plugin (see bin/build-plugins.sh). The traced build's
# errors stay out of the output, because they could come from the added
# calls. If it fails, the plain build below runs, and its errors describe the
# student's own code.
if [ -e "${runner_dir}/plugin/worlds_lines.so" ]; then
    cp "${runner_dir}/program/_worlds_lines.pony" . || exit 1
    ponyc --verbose 0 --bin-name program --path "${runner_dir}/program" \
        --plugin "${runner_dir}/plugin/worlds_lines.so" . > /dev/null 2>&1
    traced_exit_code=$?
    rm _worlds_lines.pony
    if [ "${traced_exit_code}" -eq 0 ]; then
        touch .worlds-lines
        exit 0
    fi
fi

# The folder is one package, and the build also compiles the packages in it that the program uses.
# --verbose 0 prints errors only, so a build that works prints nothing.
exec ponyc --verbose 0 --bin-name program .
