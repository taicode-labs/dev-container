FROM ubuntu:22.04

# 镜像元数据：便于 ghcr 页面关联到源码仓库
LABEL org.opencontainers.image.source="https://github.com/taicode-labs/dev-container" \
      org.opencontainers.image.description="taicode-labs base dev container (zsh + oh-my-zsh + nvm/node22 + pnpm)" \
      org.opencontainers.image.licenses="MIT"

# 构建过程默认使用 bash（与 1.0.0 保持一致）
SHELL ["/bin/bash", "-c"]

# 仅在构建期生效，避免把 noninteractive 泄漏给下游容器内的 apt
ARG DEBIAN_FRONTEND=noninteractive

# 版本参数：升级时只需改这里
ARG NVM_VERSION=v0.40.0
ARG NODE_VERSION=22.21.1
ARG PNPM_VERSION=12.14.0

ENV NVM_DIR=/root/.nvm

# 指定工作目录
WORKDIR /workspace

# 声明 ssh key
VOLUME ["/root/.ssh"]

# 基础命令工具：update / install / 清理列表合并为同一层
# python3 供 node-gyp 使用；postgresql-client 供下游 Prisma / psql 排查
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      wget \
      git \
      zsh \
      gnupg \
      jq \
      unzip \
      less \
      make \
      python3 \
      openssh-client \
      postgresql-client \
    && rm -rf /var/lib/apt/lists/*

# 使用 zsh 作为默认 shell
RUN chsh -s /bin/zsh

# oh-my-zsh（--unattended：不交互、不重复 chsh）
RUN sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended

# 安装 nvm + Node.js 22（精确版本，避免 nvm install 22 随上游漂移）
RUN curl -o- "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh" | bash \
    && source "$NVM_DIR/nvm.sh" \
    && nvm install "${NODE_VERSION}" --default \
    && rm -rf "$NVM_DIR/.cache"

# 关键修复：把 node/npm/npx/corepack 软链到 /usr/local/bin
# 下游大量脚本以非交互 shell 运行（不会 source .zshrc），否则找不到 node
RUN source "$NVM_DIR/nvm.sh" \
    && NODE_BIN="$(dirname "$(nvm which default)")" \
    && for bin in node npm npx corepack; do ln -sf "${NODE_BIN}/${bin}" "/usr/local/bin/${bin}"; done

# 安装 pnpm：直接走 npm 全局安装
# 不要只依赖 `corepack prepare pnpm@x --activate`：
# corepack 0.34.0 的 shim 会 require "$COREPACK_HOME/v1/pnpm/<ver>/bin/pnpm.cjs"，
# 而 pnpm 12 起只提供 bin/pnpm.mjs，激活后报 Cannot find module '.../bin/pnpm.cjs'
RUN source "$NVM_DIR/nvm.sh" \
    && NODE_BIN="$(dirname "$(nvm which default)")" \
    && npm install --global --no-fund --no-audit "pnpm@${PNPM_VERSION}" \
    && ln -sf "${NODE_BIN}/pnpm" /usr/local/bin/pnpm \
    && pnpm --version \
    && rm -rf /root/.npm

# 保留 corepack（供 yarn / corepack 场景），只启用 yarn 的 shim，
# 避免 corepack 覆盖上面由 npm 安装的 pnpm，重新引入 shim 缺失问题
RUN corepack enable --install-directory /usr/local/bin yarn

# 容器内 root 拥有挂载进来的仓库时，git 会报 dubious ownership
RUN git config --system --add safe.directory '*'

ENTRYPOINT ["sleep", "infinity"]
