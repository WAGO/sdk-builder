ARG REGISTRY_PREFIX=''
ARG CODENAME='jammy'


FROM ${REGISTRY_PREFIX}ubuntu:${CODENAME} AS builder
COPY certs/* /usr/local/share/ca-certificates/
RUN apt update \
    && DEBIAN_FRONTEND=noninteractive TZ="Europe/Berlin" apt install -y --no-install-recommends \
        autoconf \
        autopoint \
        bc \
        bison \
        build-essential \
        ca-certificates \
        curl \
        dialog \
        doxygen \
        flex \
        g++ \
        gawk \
        gettext \
        groff \
        kmod \
        libc6-dev \
        libgmp-dev \
        libmpc-dev \
        libncurses5-dev \
        libncursesw5-dev \
        libparse-yapp-perl \
        libtool \
        lzop \
        pkg-config \
        python-dev-is-python3 \
        python2 \
        python3-setuptools \
        python3-venv \
        rsync \
        software-properties-common \
        texinfo \
        unzip \
        vim \
        wget \
        xmlstarlet \
        xsltproc \
        zip \
      && update-ca-certificates

FROM builder AS dumb_init
ARG BUILD_DIR=/tmp/build
ARG DUMB_INIT_VERSION=1.2.5
RUN mkdir -p "${BUILD_DIR}" \
  && cd "${BUILD_DIR}" \
  && curl -fSL -s -o dumb-init-${DUMB_INIT_VERSION}.tar.gz https://github.com/Yelp/dumb-init/archive/v${DUMB_INIT_VERSION}.tar.gz \
  && tar -xf dumb-init-${DUMB_INIT_VERSION}.tar.gz \
  && cd "dumb-init-${DUMB_INIT_VERSION}" \
  && make \
  && chmod +x dumb-init \
  && mv dumb-init /usr/local/bin/dumb-init \
  && dumb-init --version

FROM builder AS toolchain
ARG TOOLCHAIN_DIR=/opt/ybp-glibc-x86_64-wago-toolchain-03.00.05
ARG TOOLCHAIN_RELEASE_URL=https://github.com/WAGO/gcc-toolchain/releases/download/gcc-toolchain-gcc13.4-03.00.05
ARG TOOLCHAIN_FILE_AARCH64=ybp-glibc-x86_64-wago-toolchain-aarch64-wago-aarch64-toolchain-03.00.05-1-3686ba00f3.sh
ARG TOOLCHAIN_SHA256_AARCH64=daebca8c04eb4887536ba06ffe5d5d59da21c413eae7d471c473c1cb88e9848f
ARG TOOLCHAIN_FILE_ARM32=ybp-glibc-x86_64-wago-toolchain-cortexa8hf-neon-wago-arm-toolchain-03.00.05-1-3686ba00f3.sh
ARG TOOLCHAIN_SHA256_ARM32=59b126a5e7c324cae6a6273864b29bfe37a9faf5f75c06809012920e37190dfb
RUN mkdir -p "${TOOLCHAIN_DIR}" \
  && curl -fSL -s -o /tmp/ybp-toolchain-aarch64.sh "${TOOLCHAIN_RELEASE_URL}/${TOOLCHAIN_FILE_AARCH64}" \
  && echo "${TOOLCHAIN_SHA256_AARCH64}  /tmp/ybp-toolchain-aarch64.sh" | sha256sum -c - \
  && chmod +x /tmp/ybp-toolchain-aarch64.sh \
  && /tmp/ybp-toolchain-aarch64.sh -y -d "${TOOLCHAIN_DIR}/aarch64-wago-aarch64-toolchain" \
  && rm -f /tmp/ybp-toolchain-aarch64.sh \
  && curl -fSL -s -o /tmp/ybp-toolchain-arm32.sh "${TOOLCHAIN_RELEASE_URL}/${TOOLCHAIN_FILE_ARM32}" \
  && echo "${TOOLCHAIN_SHA256_ARM32}  /tmp/ybp-toolchain-arm32.sh" | sha256sum -c - \
  && chmod +x /tmp/ybp-toolchain-arm32.sh \
  && /tmp/ybp-toolchain-arm32.sh -y -d "${TOOLCHAIN_DIR}/cortexa8hf-neon-wago-arm-toolchain" \
  && rm -f /tmp/ybp-toolchain-arm32.sh

FROM builder AS locale_sources
ARG GLIBC_VERSION=2.39
ARG GLIBC_SHA256=f77bd47cf8170c57365ae7bf86696c118adb3b120d3259c64c502d3dc1e2d926
RUN curl -fSL -s -o /tmp/glibc.tar.xz "https://ftp.gnu.org/gnu/glibc/glibc-${GLIBC_VERSION}.tar.xz" \
  && echo "${GLIBC_SHA256}  /tmp/glibc.tar.xz" | sha256sum -c - \
  && mkdir -p /tmp/glibc \
  && tar -xJf /tmp/glibc.tar.xz -C /tmp/glibc --strip-components=1 \
       "glibc-${GLIBC_VERSION}/localedata/locales" \
       "glibc-${GLIBC_VERSION}/localedata/charmaps" \
       "glibc-${GLIBC_VERSION}/COPYING" \
       "glibc-${GLIBC_VERSION}/COPYING.LIB" \
       "glibc-${GLIBC_VERSION}/LICENSES" \
  && rm -f /tmp/glibc.tar.xz

FROM builder AS ptxdist
ARG PTXDIST_TAG=Update-2024.12.0
ARG PTXDIST_URL=https://github.com/WAGO/ptxdist/archive/refs/tags/${PTXDIST_TAG}.tar.gz
RUN cd /tmp \
  && curl -fSL -s -o ptxdist.tar.xz "${PTXDIST_URL}" \
  && tar -xf ptxdist.tar.xz \
  && mv "ptxdist-${PTXDIST_TAG}" ptxdist-source \
  && cd /tmp/ptxdist-source \
  && ./configure \
  && make -j

FROM builder AS image

ARG TOOLCHAIN_DIR=/opt/ybp-glibc-x86_64-wago-toolchain-03.00.05

COPY --from=dumb_init /usr/local/bin/dumb-init /usr/local/bin/dumb-init
COPY --from=toolchain "${TOOLCHAIN_DIR}" "${TOOLCHAIN_DIR}"
# Supply locale definitions and charmaps matching the SDK's glibc, not Ubuntu's.
COPY --from=locale_sources /tmp/glibc/localedata/ "${TOOLCHAIN_DIR}/cortexa8hf-neon-wago-arm-toolchain/sysroots/cortexa8hf-neon-poky-linux-gnueabi/usr/share/i18n/"
COPY --from=locale_sources /tmp/glibc/localedata/ "${TOOLCHAIN_DIR}/aarch64-wago-aarch64-toolchain/sysroots/aarch64-poky-linux/usr/share/i18n/"
COPY --from=locale_sources /tmp/glibc/COPYING /tmp/glibc/COPYING.LIB /tmp/glibc/LICENSES /usr/share/doc/glibc-localedata/

COPY --from=ptxdist /tmp/ptxdist-source /tmp/ptxdist-source
RUN cd /tmp/ptxdist-source \
  && make install \
  && cd - \
  && rm -rf /tmp/ptxdist-source

RUN mkdir -p /home/user/ptxproj
RUN rm /usr/local/share/ca-certificates/* \
  && update-ca-certificates --fresh

FROM scratch

LABEL maintainer="WAGO GmbH & Co. KG"
LABEL version="5.0.0"
LABEL description="SDK Builder"

COPY --from=image / /

WORKDIR "/home/user/ptxproj"

ENTRYPOINT ["dumb-init", "--"]
