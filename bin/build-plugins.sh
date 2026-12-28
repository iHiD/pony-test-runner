#!/usr/bin/env bash

# Synopsis:
# Build the ponyc plugins in plugin/ and the C files in program/ that join a traced program.

# Arguments:
# $1: path to ponyc's source at the same version as the ponyc that will load the plugins.
#     The plugins use ponyc's internal headers, so they must be rebuilt for each version.

# Output:
# plugin/<name>.so for each plugin/<name>.c, and program/lib<name>.a for each program/<name>.c.

# Example:
# ./bin/build-plugins.sh /tmp/ponyc-0.72.1

if [ -z "$1" ]; then
    echo "usage: ./bin/build-plugins.sh path/to/ponyc/source" >&2
    exit 1
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")
src=$(realpath "$1") || exit 1

# The macOS ponyc finds its own symbols when it loads a plugin.
shared=(-shared -fPIC)
if [ "$(uname)" = Darwin ]; then
    shared+=(-undefined dynamic_lookup)
fi

for plugin in "${runner_dir}"/plugin/*.c; do
    "${CC:-cc}" "${shared[@]}" -O2 -I"${src}/src/common" -I"${src}/src/libponyc" -I"${src}/src/libponyrt" \
        -o "${plugin%.c}.so" "${plugin}" || exit 1
done

for file in "${runner_dir}"/program/*.c; do
    [ -e "${file}" ] || continue
    name=$(basename "${file}" .c)
    "${CC:-cc}" -c -O2 -fPIC -o "${runner_dir}/program/${name}.o" "${file}" || exit 1
    ar rcs "${runner_dir}/program/lib${name}.a" "${runner_dir}/program/${name}.o" || exit 1
    rm "${runner_dir}/program/${name}.o"
done
