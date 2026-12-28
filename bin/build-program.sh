#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, a package with an actor named Main

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as `program`.
# If the program doesn't compile, each error is also sent on the calls pipe as @error_raised.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")
errors_plugin="${runner_dir}/plugin/worlds_errors.so"

if [ -n "${INTEROP_CALLS:-}" ]; then
    features='tests.results_per_test\tprograms.stdout'
    if [ -e "${errors_plugin}" ]; then
        features="${features}\tprograms.structured_errors"
    fi
    printf "@launched\t${features}\n" > "${INTEROP_CALLS}"
fi

cd "$1" || exit 1

# The plugin plugin/worlds_errors.so writes ponyc's errors to the file named by
# WORLDS_ERRORS as @error_raised events. The image builds the plugin (see bin/build-plugins.sh).
plugin=()
if [ -e "${errors_plugin}" ]; then
    plugin=(--plugin "${errors_plugin}")
    WORLDS_ERRORS=$(mktemp) || exit 1
    export WORLDS_ERRORS
fi

# The folder is one package, and the build also compiles the packages in it that the program uses.
# --verbose 0 prints errors only, so a build that works prints nothing.
ponyc --verbose 0 --bin-name program "${plugin[@]}" .
exit_code=$?

if [ -n "${WORLDS_ERRORS:-}" ]; then
    if [ "${exit_code}" -ne 0 ] && [ -n "${INTEROP_CALLS:-}" ]; then
        cat "${WORLDS_ERRORS}" >> "${INTEROP_CALLS}"
    fi
    rm "${WORLDS_ERRORS}"
fi
exit "${exit_code}"
