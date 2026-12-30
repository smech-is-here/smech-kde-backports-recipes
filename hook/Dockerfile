FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates curl debhelper devscripts dpkg-dev dput git gnupg lintian python3 xz-utils
COPY hook.py upload.sh /app/
CMD ["python3", "-u", "/app/hook.py"]
