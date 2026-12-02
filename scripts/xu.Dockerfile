# Semliii only: immutable official image fixes Debian, gcc, Python and modern Go.
FROM --platform=linux/amd64 golang@sha256:a2469f84a2a394bf8a511c978e518a8f3086e66d9dd0085daf458724782f37a1
# Additional packages come from a fixed, signed snapshot, with exact versions.
RUN rm -f /etc/apt/sources.list.d/* \
 && printf 'deb [check-valid-until=no] https://snapshot.debian.org/archive/debian/20241101T000000Z bookworm main\n' > /etc/apt/sources.list \
 && apt-get -o Acquire::Check-Valid-Until=false update \
 && apt-get install -y --no-install-recommends patch=2.7.6-7 unzip=6.0-28 \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /workspace
ENV XU_TOOLS_DIR=/opt/xu-tools XU_CONTAINER=1
COPY scripts/xu_environment.lock scripts/xu_env.sh scripts/xu_setup.sh scripts/
RUN mkdir -p /opt/xu-tools \
 && ln -s /usr/local/go /opt/xu-tools/go1.22.9 \
 && bash scripts/xu_setup.sh
COPY scripts/ scripts/
COPY code/harness/xu_boltdb_setup.sh code/harness/xu_boltdb_run.sh code/harness/
COPY code/cases/blocking/boltdb-begin-lock-leak/ code/cases/blocking/boltdb-begin-lock-leak/
COPY code/cases/blocking/grpc-1424/ code/cases/blocking/grpc-1424/
COPY code/cases/non-blocking/boltdb-341/ code/cases/non-blocking/boltdb-341/
COPY code/cases/non-blocking/grpc-1546/ code/cases/non-blocking/grpc-1546/
ENTRYPOINT ["bash", "scripts/xu_run.sh"]
CMD ["all"]
