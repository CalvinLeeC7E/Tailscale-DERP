# Tailscale DERP

将 Tailscale 上游的 `cmd/derper` 打包成独立的 DERP 后端。容器在 `3340/tcp` 接收入站明文 HTTP/1.1 和 DERP 协议升级。Compose 默认把端口发布到宿主机回环地址 `127.0.0.1:3340`。容器关闭 UDP STUN，以非 root 用户运行，并在数据卷保存 DERP 身份密钥。

TLS 终止、证书续期和访问控制由外部入口负责。外部入口应使用 HTTP/1.1 转发 `/derp`、`/derp/probe` 和 `/derp/latency-check`，并传递 `Upgrade` 和 `Connection` 请求头。后端未启用 Tailnet 客户端验证，外部入口需要限制可信来源。

## 构建和发布

Dockerfile 固定了上游 `derper` 版本、Go 工具链和运行镜像摘要。更新依赖时请同时运行下面的本地验证。

```bash
docker build -t derper:local .
DERP_IMAGE=derper:local bash scripts/smoke-test.sh
```

推送本项目的 `vMAJOR.MINOR.PATCH` Git 标签会触发 GitHub Actions。在测试通过后，工作流把 `linux/amd64` 和 `linux/arm64` 镜像发布到 `ghcr.io/<owner>/<repo>:<tag>`，附带 SBOM 和 BuildKit 构建来源声明。仓库的 GitHub Actions 需要有发布对应 GHCR 包的权限。私有包的部署主机需要先登录 GHCR。

发布后可用 `docker buildx imagetools inspect <image>:<tag>` 查看镜像索引摘要。生产环境建议将 `DERP_IMAGE` 设置为 `ghcr.io/<owner>/<repo>@sha256:<digest>`，以部署已核对的镜像。

## 部署

1. 复制 `.env.example` 为 `.env`，把 `DERP_IMAGE` 改成自有镜像引用。在服务器上执行下列命令。正在本机试运行时可用环境变量 `DERP_IMAGE=derper:local`，并使用 `up -d --pull never`。

   ```bash
   docker compose config -q
   docker compose pull
   docker compose up -d
   docker compose logs --tail=50 derper
   ```

2. 将现有入口的上游地址设置为 `http://127.0.0.1:3340`。如果修改了 `DERP_HOST_PORT`，使用对应的宿主机端口。如果入口与 DERP 通过同一个受信任的 Docker 网络通信，上游地址使用 `http://derper:3340`，并可省去宿主机端口映射。

3. 将 `derp-map.example.json` 中的区域合并进 Tailnet 策略的 `derpMap.regions`，将 `HostName` 换成外部入口域名。如果区域 ID `900` 已用，请在 `900–999` 中选择一个未用 ID，并同步调整区域键、`RegionID` 和节点名。`DERPPort` 填外部入口的 TLS 端口，示例为 `443`。`STUNPort: -1` 对应关闭的 STUN。

## 验证线路

两端各执行 `tailscale debug derp hk-cn2`。若修改了 `RegionCode`，使用实际值。然后从 `hk-opt` 检查到 `sh-01` 的路径。

```bash
docker exec tailscale-tailscale-1 tailscale debug derp hk-cn2
docker exec tailscale-tailscale-1 tailscale ping --c=20 --until-direct=false 100.100.34.82
```

`via DERP(hk-cn2)` 表示这一轮使用了自建 DERP。若返回 `403`，请检查外部入口的访问规则。若延迟探测通过但 DERP 握手失败，请检查外部入口是否转发了 HTTP/1.1 的 `Upgrade` 和 `Connection` 头。

[Tailscale 上游 derper 文档](https://github.com/tailscale/tailscale/blob/v1.106.4/cmd/derper/README.md) · [Tailnet 策略语法](https://tailscale.com/docs/reference/syntax/policy-file#derpmap)
