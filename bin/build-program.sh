#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, a package with an actor named Main

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as `program`. If the build with the
# print hook works, `program` sends each print as @stdout_written, and the
# build leaves the file `.worlds-stdout` to say so.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.stdout_per_line\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")

cd "$1" || exit 1
if [ -e .worlds-stdout ]; then rm .worlds-stdout; fi

# The hooked build adds program/_worlds_stdout.pony to the package, and the
# plugin plugin/worlds_stdout.so sends each `X.out.print(...)` in main.pony
# through it. The image builds the plugin (see bin/build-plugins.sh). The
# hooked build's errors stay out of the output, because they could come from
# the changed prints. If it fails, the plain build below runs, and its errors
# describe the student's own code.
if [ -e "${runner_dir}/plugin/worlds_stdout.so" ]; then
    cp "${runner_dir}/program/_worlds_stdout.pony" . || exit 1
    ponyc --verbose 0 --bin-name program \
        --plugin "${runner_dir}/plugin/worlds_stdout.so" . > /dev/null 2>&1
    traced_exit_code=$?
    rm _worlds_stdout.pony
    if [ "${traced_exit_code}" -eq 0 ]; then
        touch .worlds-stdout
        exit 0
    fi
fi

# The folder is one package, and the build also compiles the packages in it that the program uses.
# --verbose 0 prints errors only, so a build that works prints nothing.
exec ponyc --verbose 0 --bin-name program .
