# Dev Container

这是 taicode-labs 组织的基础开发容器镜像，提供统一的开发环境。

## 主要用途

- **本地开发环境**: 配合 VS Code Dev Containers 插件使用，提供一致的开发环境
- **CI/CD 加速**: 预装常用工具和依赖，大幅减少 GitHub Actions 的构建时间和费用
- **团队协作**: 确保所有开发者使用相同的工具链版本，避免"在我机器上可以运行"的问题

## 镜像特性

- **基础系统**: Ubuntu 22.04
- **默认 Shell**: Zsh + Oh My Zsh
- **Node.js**: 22.21.1（通过 nvm 安装并设为 default，精确 pin 版本）
- **包管理器**:
  - npm 10.9.4（随 Node.js 提供）
  - **pnpm 12.14.0（镜像内置，开箱可用）**
  - corepack 0.34.0（保留，用于 yarn 等场景）
- **开发工具**:
  - Git（已配置 `safe.directory=*`，容器内 root 拥有挂载仓库时不会再报 dubious ownership）
  - curl、wget、ca-certificates、gnupg
  - jq、unzip、less、make
  - python3（供 node-gyp 编译原生模块使用）
  - openssh-client
  - **postgresql-client**（`psql`，下游跑 Prisma / 数据库排查用）

所有 Node 相关命令（`node`、`npm`、`npx`、`corepack`、`pnpm`）都已软链到
`/usr/local/bin`，因此在**非交互、非登录的 shell**（CI 脚本、`docker exec`、
`bash -c`）中同样可用，不需要 `source .zshrc`。

## 为什么内置 pnpm

历史上直接依赖 `corepack prepare pnpm@<version> --activate`，在 Node 22 自带的
corepack 0.34.0 上会失败：

```text
Error: Cannot find module '/root/.cache/node/corepack/v1/pnpm/12.14.0/bin/pnpm.cjs'
```

原因是 corepack 生成的 shim 写死了 `bin/pnpm.cjs`，而 pnpm 12 起只提供
`bin/pnpm.mjs`。因此本镜像改为用 npm 全局安装 pnpm，并在构建期执行
`pnpm --version` 硬校验，安装失败即构建失败。

`corepack enable` 只启用了 `yarn` 的 shim（不启用 pnpm），避免 corepack 覆盖
npm 安装的 pnpm、再次引入上面这个 shim 缺失问题。注意 yarn shim 首次使用时会
按需从网络下载 yarn，离线环境请改用 npm 安装。

### 如何升级 pnpm 版本

`Dockerfile` 顶部的构建参数集中了所有版本号：

```dockerfile
ARG NVM_VERSION=v0.40.0
ARG NODE_VERSION=22.21.1
ARG PNPM_VERSION=12.14.0
```

升级 pnpm 只需改 `PNPM_VERSION` 后重新构建发布（构建期的 `pnpm --version`
会校验新版本是否可用），也可以临时指定：

```bash
docker build --build-arg PNPM_VERSION=12.26.0 -t dev-container:test .
```

## 使用方法

### 在项目中使用 Dev Container

在你的项目根目录创建 `.devcontainer/devcontainer.json`：

```json
{
  "name": "项目名称",
  "image": "ghcr.io/taicode-labs/dev-container:4.0.0",
  "customizations": {
    "vscode": {
      "extensions": [
        "dbaeumer.vscode-eslint",
        "esbenp.prettier-vscode"
      ]
    }
  },
  "forwardPorts": [3000, 8080],
  "postCreateCommand": "pnpm install",
  "remoteUser": "root"
}
```

> **建议锁具体版本**（如 `4.0.0`），不要用 `latest`。基础镜像的工具链变化会导致
> 本地和 CI 行为不一致，用精确版本才能保证可复现。

镜像已内置 pnpm，下游仓库**不再需要**为了装 pnpm 而自己写
`.devcontainer/Dockerfile`。

然后在 VS Code 中：

1. 安装 "Dev Containers" 插件
2. 按 `F1` 或 `Ctrl+Shift+P`
3. 选择 "Dev Containers: Reopen in Container"

### 直接使用 Docker 运行

拉取镜像：

```bash
docker pull ghcr.io/taicode-labs/dev-container:4.0.0
```

运行容器：

```bash
docker run -it --rm \
  -v $(pwd):/workspace \
  -v ~/.ssh:/root/.ssh:ro \
  ghcr.io/taicode-labs/dev-container:4.0.0
```

镜像的 `ENTRYPOINT` 是 `sleep infinity`，所以需要在容器内手动启动 shell，
或在执行一次性命令时覆盖 entrypoint：

```bash
docker run --rm --entrypoint bash ghcr.io/taicode-labs/dev-container:4.0.0 -lc 'pnpm --version'
```

### 使用特定版本

```bash
docker pull ghcr.io/taicode-labs/dev-container:4.0.0
```

## 开发说明

### 本地构建

```bash
docker build -t dev-container .
```

### 本地测试

```bash
# 版本断言
docker run --rm --entrypoint bash dev-container -lc 'node -v && pnpm -v && psql --version'

# 关键回归：pnpm 真能装包
docker run --rm --entrypoint bash dev-container -lc '
  mkdir -p /tmp/x && cd /tmp/x &&
  npm init -y >/dev/null &&
  pnpm add -D typescript >/dev/null &&
  pnpm exec tsc -v'
```

## 在 CI/CD 中使用

### GitHub Actions 示例

使用此镜像可以显著减少 Actions 运行时间，因为无需每次都安装 Node.js、工具等依赖。

```yaml
name: CI

on: [push, pull_request]

jobs:
  test:
    runs-on: ubuntu-latest
    container:
      image: ghcr.io/taicode-labs/dev-container:4.0.0
      credentials:
        username: ${{ github.actor }}
        password: ${{ secrets.GITHUB_TOKEN }}
    
    steps:
      - name: Checkout code
        uses: actions/checkout@v4
      
      - name: Install dependencies
        run: pnpm install
      
      - name: Run tests
        run: pnpm test
      
      - name: Build
        run: pnpm build
```

### 节省时间对比

- **不使用预构建镜像**: 每次 CI 运行需要 2-3 分钟安装 Node.js、工具等
- **使用此镜像**: 直接开始执行任务，节省 2-3 分钟/次

对于频繁运行的 CI/CD 流程，可以显著降低 GitHub Actions 使用时长和费用。

## 发布流程

1. 创建新的 Git tag（例如：`4.0.0`）
2. 推送 tag 到 GitHub
3. 创建 GitHub Release
4. GitHub Actions 会自动构建并推送镜像到 GitHub Container Registry（多架构：`linux/amd64`、`linux/arm64`）

```bash
git tag 4.0.0
git push origin 4.0.0
```

## 镜像版本说明

| 标签 | 说明 | 建议 |
| --- | --- | --- |
| `4.0.0` | 精确版本 | **推荐**，下游、CI 都锁这个 |
| `4.0` | 4.0.x 最新补丁 | 可接受 |
| `4` | 4.x 最新版本 | 谨慎使用 |
| `latest` | 最新正式版 | 仅试用，不要用于生产 |
| `sha-<commit>` | 对应提交的构建 | 排障 / 回溯用 |

预发布版本（如 `4.0.0-beta.1`）只会产生精确版本标签，不会更新 `4.0` / `4` / `latest`。

### 版本历史

- `1.0.0`: Ubuntu 22.04 + zsh + nvm/Node 22，无 pnpm
- `4.0.0`: 内置 pnpm 12.14.0，node/npm/pnpm 软链到 `/usr/local/bin`，
  补齐 python3、psql、jq 等常用工具

## 许可证

本仓库当前未附许可证文件。
