# Constrained Linux test environment for Emufii Desktop.
# Used locally and by .github/workflows/linux-hardening.yml.
FROM node:20-bookworm-slim

# Runtime libraries Electron 33 needs on a minimal Debian, plus xvfb for
# headless UI. No ROMs, no emulators, no secrets.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      xvfb xauth x11-utils python3 \
      libgtk-3-0 libnss3 libnspr4 libasound2 libgbm1 libxss1 \
      libatk1.0-0 libatk-bridge2.0-0 libatspi2.0-0 libcups2 \
      libdrm2 libxkbcommon0 libxcomposite1 libxdamage1 libxfixes3 \
      libxrandr2 libpango-1.0-0 libcairo2 libx11-xcb1 libxcb1 \
      libxext6 libx11-6 libglib2.0-0 libdbus-1-3 libexpat1 \
      libfontconfig1 libfreetype6 ca-certificates \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /work
