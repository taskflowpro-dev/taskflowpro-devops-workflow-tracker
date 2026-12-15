# Ansible runner for the release job. The Jenkins agent has rootless Docker
# only (no sudo), so Ansible and sshpass run in this image instead of being
# installed on the agent.
FROM python:3.12-alpine

RUN apk add --no-cache bash openssh-client sshpass \
    && pip install --no-cache-dir 'ansible-core>=2.17,<2.19'

WORKDIR /ansible
