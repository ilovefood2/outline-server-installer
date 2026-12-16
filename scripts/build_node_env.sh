#!/usr/bin/env bash
# Shared by the dependency installer and the image builder.
OUTLINE_NODE_VERSION="22.24.0"
OUTLINE_NODE_DIR="/opt/outline-build-tools/node-v${OUTLINE_NODE_VERSION}"
export PATH="${OUTLINE_NODE_DIR}/bin:${PATH}"
