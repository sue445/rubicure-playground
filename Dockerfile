# syntax=docker/dockerfile:1

ARG RUBY_VERSION=4.1.0-preview2

FROM gcr.io/distroless/cc-debian13:nonroot AS runtime

FROM ruby:${RUBY_VERSION}-slim-trixie AS build

ENV BUNDLE_DEPLOYMENT=true \
    BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_WITHOUT=development:test

WORKDIR /home/app/app

COPY Gemfile Gemfile.lock ./

RUN apt-get update && \
    apt-get install -y --no-install-recommends build-essential && \
    bundle install --jobs 2

# Include shared libraries used by Ruby and native gems that distroless lacks.
RUN --mount=from=runtime,target=/distroless <<'SH'
set -eu
mkdir -p /opt/ruby-libs
find /usr/local -type f \( -name '*.so' -o -name '*.so.*' -o -path /usr/local/bin/ruby \) \
    -exec ldd {} \; > /tmp/ruby-ldd
awk '/=> not found/ { print; missing = 1 } END { exit missing }' /tmp/ruby-ldd
awk '/=> \// { print $3 }' /tmp/ruby-ldd | sort -u | while read -r library; do
    if [ ! -e "/distroless${library}" ]; then
        cp -L "$library" /opt/ruby-libs/
    fi
done
SH

FROM runtime

ENV RACK_ENV=production \
    RUBYOPT=-EUTF-8 \
    GEM_HOME=/usr/local/bundle \
    BUNDLE_DEPLOYMENT=true \
    BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_WITHOUT=development:test \
    LD_LIBRARY_PATH=/opt/ruby-libs \
    SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt \
    PATH=/usr/local/bundle/bin:/usr/local/bin:/usr/bin:/bin

WORKDIR /home/app/app

COPY --from=build /usr/local/ /usr/local/
COPY --from=build /opt/ruby-libs/ /opt/ruby-libs/
COPY . .

CMD ["/usr/local/bin/ruby", "/usr/local/bin/bundle", "exec", "puma", "-C", "config/puma.rb"]
