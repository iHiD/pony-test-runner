## Using the Official Ponylang Docker Images
ARG FROM_TAG=0.72.1
FROM ghcr.io/ponylang/ponyc:${FROM_TAG}
ARG FROM_TAG

RUN apk add --update --no-cache pcre2-dev bash

WORKDIR /opt/test-runner
COPY . .

WORKDIR /opt/test-runner/src
RUN ponyc . -o ../bin -b pony_test_parser

# The plugins that bin/build-program.sh passes to ponyc use ponyc's internal
# headers, so they are built against the source of the same version.
WORKDIR /tmp
RUN wget -q -O ponyc.tar.gz "https://github.com/ponylang/ponyc/archive/refs/tags/${FROM_TAG}.tar.gz" \
    && tar xzf ponyc.tar.gz "ponyc-${FROM_TAG}/src" \
    && /opt/test-runner/bin/build-plugins.sh "ponyc-${FROM_TAG}" \
    && rm -r ponyc.tar.gz "ponyc-${FROM_TAG}"

WORKDIR /opt/test-runner
ENTRYPOINT ["/opt/test-runner/bin/run.sh"]
