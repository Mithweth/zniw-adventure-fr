FROM ubuntu:noble AS tools

RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates curl xz-utils && \
    curl -fsSL https://github.com/rofl0r/agsutils/releases/download/v1.0.2/agsutils-1.0.2-linux-x86_64.tar.xz -o /tmp/agsutils.tar.xz && \
    tar -xJf /tmp/agsutils.tar.xz --strip-components=1 -C /usr/local/bin

FROM ubuntu:noble

RUN apt-get update && \
	apt-get install --no-install-recommends -y python3 ffmpeg && \
	rm -rf /var/lib/apt/lists/*

COPY --from=tools /usr/local/bin/ /usr/local/bin/
COPY patches /patches
COPY scripts /scripts

VOLUME /input /work

WORKDIR /scripts

ENTRYPOINT ["/scripts/apply_full_patch.sh"]
CMD ["-P", "/patches", "/input", "/work/output"]
