#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, a package with an actor named Main

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as `program`. If the traced build
# works, `program` sends @line_started and @variable_changed events and sends
# each print as @stdout_written, and the build leaves the files `.worlds-lines`
# and `.worlds-stdout` to say so.
# If the program doesn't compile, each error is also sent on the calls pipe as @error_raised.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")
lines_plugin="${runner_dir}/plugin/worlds_lines.so"
stdout_plugin="${runner_dir}/plugin/worlds_stdout.so"
errors_plugin="${runner_dir}/plugin/worlds_errors.so"

if [ -n "${INTEROP_CALLS:-}" ]; then
    features='tests.results_per_test\tprograms.stdout'
    if [ -e "${lines_plugin}" ] && [ -e "${stdout_plugin}" ]; then
        features="${features}\tprograms.executed_lines\tprograms.stdout_per_line"
    fi
    if [ -e "${errors_plugin}" ]; then
        features="${features}\tprograms.structured_errors"
    fi
    printf "@launched\t${features}\n" > "${INTEROP_CALLS}"
fi

cd "$1" || exit 1
for marker in .worlds-lines .worlds-stdout; do
    if [ -e "${marker}" ]; then rm "${marker}"; fi
done

# The traced build adds program/_worlds_lines.pony and program/_worlds_stdout.pony
# to the package. The plugin plugin/worlds_lines.so adds calls to the line
# tracer to main.pony, and plugin/worlds_stdout.so sends each
# `X.out.print(...)` in main.pony through the print hook. The image builds the
# plugins (see bin/build-plugins.sh). The traced build's errors stay out of the
# output, because they could come from the added calls. If it fails, the plain
# build below runs, and its errors describe the student's own code.
if [ -e "${lines_plugin}" ] && [ -e "${stdout_plugin}" ]; then
    cp "${runner_dir}/program/_worlds_lines.pony" "${runner_dir}/program/_worlds_stdout.pony" . || exit 1
    ponyc --verbose 0 --bin-name program --path "${runner_dir}/program" \
        --plugin "${lines_plugin}" --plugin "${stdout_plugin}" . > /dev/null 2>&1
    traced_exit_code=$?
    rm _worlds_lines.pony _worlds_stdout.pony
    if [ "${traced_exit_code}" -eq 0 ]; then
        touch .worlds-lines .worlds-stdout
        exit 0
    fi
fi

# The plugin plugin/worlds_errors.so writes ponyc's errors to the file named by
# WORLDS_ERRORS as @error_raised events.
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
