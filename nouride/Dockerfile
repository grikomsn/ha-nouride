# Images are pinned by tag and multi-arch index digest; Renovate updates both
# (and `version` in config.yaml with the Nouride tag). Any change here needs a
# version bump and a CHANGELOG.md entry: see RELEASING.md.

FROM docker.io/tailscale/tailscale:v1.104.7@sha256:72c1e19e0aedca96b8533bbb0b4368564410ff20b17e53b804eb6c1f04a31be4 AS tailscale
FROM docker.io/cloudflare/cloudflared:2026.11.2@sha256:55c7e3e8d89d5e8d20b75a82f3602cbf98e06db406e73e282073cfdc5a9a3af6 AS cloudflared
FROM ghcr.io/jqlang/jq:1.8.2@sha256:b9c68867e5766576263a222e91db3de422d802069c7af70440e667a95344e486 AS jq

# Official Nouride image (Community edition, multi-arch: amd64, arm64), on
# Alpine with Bun. It starts as root and drops to the `bun` user (uid 1000).
FROM ghcr.io/nouverse/nouride:0.8.58@sha256:2a38803454226c8014a3495df9fbda8b80fc7698926e0c473bd3bb7469da8542

COPY --from=tailscale /usr/local/bin/tailscale /usr/local/bin/tailscaled /usr/local/bin/
COPY --from=cloudflared /usr/local/bin/cloudflared /usr/local/bin/
COPY --from=jq /jq /usr/local/bin/jq
COPY rootfs/ /
RUN chmod 0755 /ha/*.sh

# The dashboard's port is fixed: the tunnels, the HEALTHCHECK and the port
# mapping in config.yaml all name it. HOST=0.0.0.0 comes from the upstream
# image.
ENV PORT=18254

# Alive means the daemon answers HTTP at all; see healthcheck.sh.
HEALTHCHECK --interval=30s --timeout=15s --start-period=2m --retries=3 CMD ["/ha/healthcheck.sh"]

# Wraps the upstream entrypoint: turns the app options into the environment
# variables Nouride reads, prepares the data folder, starts the optional
# tunnels, then hands over to `docker-entrypoint.sh` as the `bun` user.
ENTRYPOINT ["/ha/run.sh"]
# Setting ENTRYPOINT clears the CMD inherited from the upstream image, so it
# is repeated here as upstream has it.
CMD ["bun", "--smol", "--no-install", "run", "nouride.bundle.js", "start"]
