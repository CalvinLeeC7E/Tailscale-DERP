FROM --platform=$BUILDPLATFORM golang:1.27.5-trixie@sha256:523e75d7317f946a01ec5c2be132f9b54a7440a23c82cc1c05410652921e8001 AS build

ARG TARGETOS
ARG TARGETARCH
ARG DERPER_VERSION=v1.106.4
ENV GOTOOLCHAIN=local

RUN CGO_ENABLED=0 GOOS="$TARGETOS" GOARCH="$TARGETARCH" \
      go install -trimpath "tailscale.com/cmd/derper@${DERPER_VERSION}" \
    && mkdir -p /out/state \
    && if [ -f /go/bin/derper ]; then cp /go/bin/derper /out/derper; \
       else cp "/go/bin/${TARGETOS}_${TARGETARCH}/derper" /out/derper; fi \
    && cp "/go/pkg/mod/tailscale.com@${DERPER_VERSION}/LICENSE" /out/TAILSCALE-LICENSE \
    && touch /out/state/.keep

FROM gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5

COPY --from=build /out/derper /usr/local/bin/derper
COPY --from=build /out/TAILSCALE-LICENSE /usr/share/licenses/derper/LICENSE
COPY --from=build --chown=65532:65532 /out/state/ /var/lib/derper/

USER 65532:65532
EXPOSE 3340/tcp
ENTRYPOINT ["/usr/local/bin/derper"]
CMD ["-a=0.0.0.0:3340", "-http-port=-1", "-stun=false", "-verify-clients=false", "-c=/var/lib/derper/derper.key", "-home=blank"]
