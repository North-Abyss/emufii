FROM alpine:3.20
RUN apk add --no-cache wireguard-tools iputils curl bash python3
COPY peer-a.sh peer-b.sh /scripts/
RUN chmod +x /scripts/*.sh
