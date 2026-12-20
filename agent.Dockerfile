FROM docker:27-cli AS tools
FROM jenkins/agent:alpine-jdk21
USER root
RUN apk add --no-cache git curl php84 php84-mysqli
COPY --from=tools /usr/local/bin/docker /usr/local/bin/docker
COPY --from=tools /usr/local/libexec/docker/cli-plugins/docker-compose /usr/local/libexec/docker/cli-plugins/docker-compose
USER jenkins
