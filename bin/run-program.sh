#!/usr/bin/env bash

# Synopsis:
# Run the program in a folder once, after bin/build-program.sh has built it.

# Arguments:
# $1: path to the folder that holds the program

# Environment:
# INTEROP_CALLS and INTEROP_REPLIES are the paths of two named pipes, set by the caller.
# The program inherits them, and its library uses them to talk to the caller.

# Output:
# The program's output, error output and exit code.

# Example:
# INTEROP_CALLS=/tmp/calls INTEROP_REPLIES=/tmp/replies ./bin/run-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/run-program.sh path/to/program/folder/" >&2
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    features='tests.results_per_test\tprograms.stdout'
    # bin/build-program.sh leaves .worlds-lines and .worlds-stdout when the traced build worked.
    if [ -e "$1/.worlds-lines" ]; then
        features="${features}\tprograms.executed_lines"
    fi
    if [ -e "$1/.worlds-stdout" ]; then
        features="${features}\tprograms.stdout_per_line"
    fi
    runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")
    if [ -e "${runner_dir}/plugin/worlds_errors.so" ]; then
        features="${features}\tprograms.structured_errors"
    fi
    printf "@launched\t${features}\n" >&9
fi

cd "$1" || exit 1

if [ ! -x program ]; then
    echo "$1 has no built program. Run bin/build-program.sh first." >&2
    exit 1
fi

# Pony programs have almost no runtime errors, because the compiler makes a
# program handle every error. A program can still crash from a signal, such as
# a segmentation fault from a C call, and then this script sends the error.
# When the caller stops a program that runs too long, it stops this script too,
# and this script waits for the program to end and sends nothing.
trap true TERM
./program 0<&0 &
program=$!
wait "${program}" 2> /dev/null
exit_code=$?
while kill -0 "${program}" 2> /dev/null; do
    wait "${program}" 2> /dev/null
    exit_code=$?
done
if [ "${exit_code}" -gt 128 ] && [ -n "${INTEROP_CALLS:-}" ]; then
    signal=SIG$(kill -l "$((exit_code - 128))")
    case "${signal}" in
        SIGTERM | SIGKILL | SIGINT) ;;
        *) printf '@error_raised\truntime\t\t%s\tThe program crashed with %s.\n' "${signal}" "${signal}" >&9 ;;
    esac
fi
exit "${exit_code}"
