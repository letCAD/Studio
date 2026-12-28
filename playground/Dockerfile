# The machine each visitor of the playground gets: Swift, Studio, and the cube example already compiled.
# From Studio's folder: docker build --platform linux/amd64 -f playground/Dockerfile -t letcad-playground .
FROM ubuntu:24.04 AS system
RUN apt-get update && apt-get install -y --no-install-recommends binutils ca-certificates curl fonts-liberation git \
      libc6-dev libcurl4-openssl-dev libgcc-13-dev libncurses6 libsqlite3-0 libstdc++-13-dev libxml2 make tzdata unzip zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
ENV PATH=/opt/swift/usr/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin HOME=/root

FROM system AS build
ARG SWIFT=6.3.2
RUN mkdir -p /opt/swift && curl -fsSL "https://download.swift.org/swift-$SWIFT-release/ubuntu2404/swift-$SWIFT-RELEASE/swift-$SWIFT-RELEASE-ubuntu24.04.tar.gz" | tar xz -C /opt/swift --strip-components=1
WORKDIR /studio
COPY Package.swift Package.resolved ./
COPY Sources Sources
COPY Tests Tests
COPY Examples/cube /play/cube
RUN swift build --configuration release --product c2c && .build/release/c2c prepare
COPY playground/warm.sh playground/trim.sh /usr/local/bin/
RUN sh /usr/local/bin/trim.sh && bash /usr/local/bin/warm.sh

FROM system
COPY --from=build /opt/swift /opt/swift
COPY --from=build /studio /studio
COPY --from=build /play /play
WORKDIR /play/cube
# STUDIO_HOST is the machine's own address, see WebAddress.swift
CMD ["/studio/.build/release/c2c", "view", "/play/cube", "8787", "--no-open"]
