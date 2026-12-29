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
# The build's events go to the file build-events.
# $1: program folder
build_program() {
    program_dir=$(mktemp -d "${work_dir}/program.XXXXXX")
    cp -r "$1/." "${program_dir}"
    INTEROP_CALLS="${work_dir}/build-events" bin/build-program.sh "${program_dir}" > "${work_dir}/build-output" 2>&1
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
check "maze: output" "$(cat "${work_dir}/output")" ""

echo "maze: a failed call stops the program"
run_program 'error\tYou walked into a wall'
check "maze, failed call: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.executed_lines programs.stdout_per_line programs.structured_errors,@line_started 5,program_started 0,@line_started 7,move 7,"
check "maze, failed call: exit code" "${program_exit_code}" 1

echo "maze: a done reply ends the program"
run_program 'done'
check "maze, done: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.executed_lines programs.stdout_per_line programs.structured_errors,@line_started 5,program_started 0,@line_started 7,move 7,"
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
check "untraced: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.structured_errors,program_started 0,move 6,"

echo "prints: each print is sent with its line, in order with the calls"
build_program program-tests/prints
check "prints: build exit code" "${build_exit_code}" 0
check "prints: build output" "$(cat "${work_dir}/build-output")" ""
run_program 'ok\ttrue'
check "prints: exit code" "${program_exit_code}" 0
diff "${work_dir}/received" program-tests/prints/expected_calls.txt || exit_code=1
check "prints: output" "$(cat "${work_dir}/output")" "through another name"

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

check "does-not-compile: build events" "$(tr '\t' ' ' < "${work_dir}/build-events")" "@launched tests.results_per_test programs.stdout programs.executed_lines programs.stdout_per_line programs.structured_errors
@error_raised compile 4  can't find declaration of 'missing' file main.pony start_column 5 raw main.pony:4:5: can't find declaration of 'missing'\n    missing()\n    ^"

echo "does-not-compile: a program that wasn't built doesn't run"
run_program 'ok'
check "does-not-compile: exit code" "${program_exit_code}" 1
grep -q "Run bin/build-program.sh first" "${work_dir}/output" || {
    echo "does-not-compile: the output doesn't say that the program wasn't built"
    exit_code=1
}

echo "syntax-error: the first syntax error is sent, as a syntax error"
build_program program-tests/syntax-error
check "syntax-error: build events" "$(tr '\t' ' ' < "${work_dir}/build-events")" "@launched tests.results_per_test programs.stdout programs.executed_lines programs.stdout_per_line programs.structured_errors
@error_raised syntax 5  unterminated call arguments\nexpected terminating ) before here file main.pony start_column 18 raw main.pony:5:18: syntax error: unterminated call arguments\n    env.out.print(\"three\"\n                 ^\nInfo: main.pony:5:19: expected terminating ) before here\n    env.out.print(\"three\"\n                  ^"

echo "crash: a program that crashes from a signal sends a runtime error"
build_program program-tests/crash
check "crash: build exit code" "${build_exit_code}" 0
run_program 'ok\ttrue'
check "crash: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.executed_lines programs.stdout_per_line programs.structured_errors,@line_started 7,program_started 0,@line_started 8,move 8,@line_started 10,@error_raised runtime  SIGSEGV The program crashed with SIGSEGV.,"
check "crash: exit code" "${program_exit_code}" 139

rm -r "${work_dir}"
exit ${exit_code}
