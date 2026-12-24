# Só baixa e extrai: roda na arquitetura de quem constrói, sem emular a outra.
FROM --platform=$BUILDPLATFORM buildpack-deps:trixie-curl AS build
ARG TARGETARCH
ARG JDK_RELEASE
ARG MAVEN_VERSION

# Java 8 (JDK)
RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) arch=x64 ;; \
      arm64) arch=aarch64 ;; \
      *) echo "arquitetura não suportada: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    tag="$JDK_RELEASE"; \
    file="OpenJDK8U-jdk_${arch}_linux_hotspot_$(echo "${tag#jdk}" | tr -d -).tar.gz"; \
    base="https://github.com/adoptium/temurin8-binaries/releases/download/${tag}"; \
    cd /tmp; \
    curl -fsSLO "${base}/${file}"; \
    curl -fsSL "${base}/${file}.sha256.txt" | sha256sum -c -; \
    mkdir -p /out/opt/java/jdk8; \
    tar -xzf "$file" -C /out/opt/java/jdk8 --strip-components=1; \
    rm -rf /out/opt/java/jdk8/src.zip /out/opt/java/jdk8/sample /out/opt/java/jdk8/demo

# Maven 3
RUN set -eux; \
    file="apache-maven-${MAVEN_VERSION}-bin.tar.gz"; \
    base="https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/${MAVEN_VERSION}"; \
    cd /tmp; \
    curl -fsSLO "${base}/${file}"; \
    echo "$(curl -fsSL "${base}/${file}.sha512")  ${file}" | sha512sum -c -; \
    mkdir -p /out/opt/maven; \
    tar -xzf "$file" -C /out/opt/maven --strip-components=1

# Atalhos no PATH padrão, para funcionar mesmo fora de um shell bash.
RUN set -eux; \
    mkdir -p /out/usr/local/bin; \
    for f in /out/opt/java/jdk8/bin/* /out/opt/maven/bin/mvn /out/opt/maven/bin/mvnDebug; do \
      test -x "$f"; \
      ln -s "${f#/out}" /out/usr/local/bin/; \
    done

FROM --platform=$BUILDPLATFORM buildpack-deps:trixie-curl AS debs
ARG TARGETARCH
COPY dhi-deb-main.gpg /usr/share/keyrings/
RUN set -eux; \
    echo 'deb [signed-by=/usr/share/keyrings/dhi-deb-main.gpg] http://dhi.io/deb/debian/main trixie main' \
      > /etc/apt/sources.list.d/dhi.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends apt-utils; \
    mkdir -p /tmp/apt/lists/partial /tmp/apt/cache/archives/partial /debs; \
    touch /tmp/apt/status; \
    alvo="-o APT::Architecture=$TARGETARCH -o APT::Architectures=$TARGETARCH \
      -o Dir::State::status=/tmp/apt/status -o Dir::State::lists=/tmp/apt/lists \
      -o Dir::Cache=/tmp/apt/cache"; \
    apt-get $alvo update; \
    apt-get $alvo install -y --download-only --no-install-recommends \
      chromium fontconfig fonts-dejavu-core; \
    mv /tmp/apt/cache/archives/*.deb /debs/; \
    cd /debs; \
    apt-ftparchive packages . > Packages

# /out espelha a raiz do sandbox: /out -> /
FROM scratch
COPY --from=debs /debs/ /usr/local/lib/touch-sbx/debs/
COPY --from=build /out/ /
COPY --chmod=755 baixar-idd.sh instalar-chromium.sh instalar-idd.sh /usr/local/lib/touch-sbx/
