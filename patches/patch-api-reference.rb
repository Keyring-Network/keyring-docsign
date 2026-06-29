#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: point the "Open full API reference" button at the SELF-HOSTED API
# reference (a Keyring-branded Redoc page rendering a vendored OpenAPI spec, served
# from this image at /keyring-api-reference.html) instead of docuseal.com/docs/api.
# The spec + Redoc bundle ship via brand/ (keyring-openapi.yml, keyring-redoc.
# standalone.js). Now that we run a fork, the reference is ours and stays on-domain.
#
# Idempotent; aborts the build if the upstream link literal is gone.

FILE = '/app/app/views/api_settings/index.html.erb'
abort "patch-api-reference: #{FILE} missing" unless File.exist?(FILE)

src = File.read(FILE)
OLD = '"#{Docuseal::PRODUCT_URL}/docs/api"'
NEU = "'/keyring-api-reference.html'"

if src.include?(NEU)
  warn 'patch-api-reference: already applied — skipping'
else
  abort 'patch-api-reference: ERROR upstream API-reference link literal not found (view changed?)' \
    unless src.include?(OLD)
  File.write(FILE, src.sub(OLD, NEU))
  warn 'patch-api-reference: OK — API reference repointed to self-hosted /keyring-api-reference.html'
end
