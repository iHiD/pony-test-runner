#!/usr/bin/env bash

# Synopsis:
# Test bin/build-program.sh and bin/run-program.sh by building the programs in
# program-tests/ and running them with a stand-in for the caller on the other
# end of the two named pipes.

# Output:
# Outputs what differs from the expected calls, output and exit codes.

# Example:
# ./bin/run-program-tests.sh

exit_code=0
work_dir=$(mktemp -d)

# Copies a program's folder to a place the build can write to, and builds it.
# $1: program folder
build_program() {
    program_dir=$(mktemp -d "${work_dir}/program.XXXXXX")
    cp -r "$1/." "${program_dir}"
    bin/build-program.sh "${program_dir}" > "${work_dir}/build-output" 2>&1
    build_exit_code=$?
}

# Runs the built program, records each line it sends, and answers each one with the given reply.
# $1: reply to each call
run_program() {
    pipes_dir=$(mktemp -d "${work_dir}/pipes.XXXXXX")
    mkfifo "${pipes_dir}/calls" "${pipes_dir}/replies"
    : > "${work_dir}/received"

    INTEROP_CALLS="${pipes_dir}/calls" INTEROP_REPLIES="${pipes_dir}/replies" \
        bin/run-program.sh "${program_dir}" > "${work_dir}/output" 2>&1 &
    program=$!

    # A program that never opens the pipes would leave these opens waiting, so they run in the background.
    (
        exec 3< "${pipes_dir}/calls" 4> "${pipes_dir}/replies"
        while IFS= read -r call <&3; do
            echo "${call}" >> "${work_dir}/received"
            case "${call}" in @*) continue ;; esac
            case "${call}" in
                program_started*) printf 'ok\n' >&4 ;;
                *) printf '%b\n' "$1" >&4 ;;
            esac
        done
    ) &
    caller=$!

    wait "${program}"
    program_exit_code=$?
    kill "${caller}" 2> /dev/null
    wait "${caller}" 2> /dev/null
}

check() {
    if [ "$2" != "$3" ]; then
        echo "$1: expected '$3', got '$2'"
        exit_code=1
    fi
}

echo "maze: one build, then three runs of it"
build_program program-tests/maze
check "maze: build exit code" "${build_exit_code}" 0
check "maze: build output" "$(cat "${work_dir}/build-output")" ""
# The runs below would fail if they built the program again.
rm "${program_dir}/main.pony"

echo "maze: comparing the calls to expected_calls.txt"
run_program 'ok\ttrue'
diff "${work_dir}/received" program-tests/maze/expected_calls.txt || exit_code=1
check "maze: exit code" "${program_exit_code}" 0
check "maze: output" "$(cat "${work_dir}/output")" "Finished"

echo "maze: a failed call stops the program"
run_program 'error\tYou walked into a wall'
check "maze, failed call: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.executed_lines,@line_started 5,program_started 0,@line_started 7,move 7,"
check "maze, failed call: exit code" "${program_exit_code}" 1

echo "maze: a done reply ends the program"
run_program 'done'
check "maze, done: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.executed_lines,@line_started 5,program_started 0,@line_started 7,move 7,"
check "maze, done: exit code" "${program_exit_code}" 0

echo "lines: the traced build sends each line and each change"
build_program program-tests/lines
check "lines: build exit code" "${build_exit_code}" 0
check "lines: build output" "$(cat "${work_dir}/build-output")" ""
run_program 'ok\ttrue'
check "lines: exit code" "${program_exit_code}" 0
head -n 40 "${work_dir}/received" | diff - program-tests/lines/expected_start.txt || exit_code=1
# The program runs about 12,000 lines, and the tracer stops after 10,000.
check "lines: lines started" "$(grep -c '^@line_started' "${work_dir}/received")" 10000
check "lines: lines stopped" "$(grep '^@lines_stopped' "${work_dir}/received" | tr '\t' ' ')" "@lines_stopped 11"
check "lines: last call" "$(tail -n 1 "${work_dir}/received" | tr '\t' ' ')" "move 13"

echo "untraced: a program whose traced build fails runs untraced"
build_program program-tests/untraced
check "untraced: build exit code" "${build_exit_code}" 0
check "untraced: build output" "$(cat "${work_dir}/build-output")" ""
run_program 'ok\ttrue'
check "untraced: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout,program_started 0,move 6,"

echo "does-not-compile: the compiler's error and exit code come back from the build"
build_program program-tests/does-not-compile
if [ "${build_exit_code}" -eq 0 ]; then
    echo "does-not-compile: expected a build exit code other than 0"
    exit_code=1
fi
grep -q -F "main.pony:4:" "${work_dir}/build-output" || {
    echo "does-not-compile: the build's output has no compile error for line 4"
    cat "${work_dir}/build-output"
    exit_code=1
}

echo "does-not-compile: a program that wasn't built doesn't run"
run_program 'ok'
check "does-not-compile: exit code" "${program_exit_code}" 1
grep -q "Run bin/build-program.sh first" "${work_dir}/output" || {
    echo "does-not-compile: the output doesn't say that the program wasn't built"
    exit_code=1
}

rm -r "${work_dir}"
exit ${exit_code}
