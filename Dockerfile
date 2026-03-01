FROM alpine:latest

RUN apk add --no-cache \
        bash \
        coreutils \
        findutils \
        grep \
        sed \
        yq \
        util-linux

WORKDIR /app

COPY script.sh .

RUN chmod +x script.sh

ENTRYPOINT ["/app/script.sh"]