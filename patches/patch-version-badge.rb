#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: deployed-version badge in the ADMIN top navbar, immediately LEFT
# of the "Settings" link, so the operator can tell at a glance whether the latest
# deploy has gone through. The chip shows the deployed git SHA (7 chars); its
# title tooltip carries the full SHA + the image build time (UTC). Version
# sources, in order:
#   1. ENV['RAILWAY_GIT_COMMIT_SHA'] at runtime (Railway injects it for
#      GitHub-triggered deploys),
#   2. /app/.atrium-build-meta, baked at build time by the Dockerfile (carries
#      the RAILWAY_GIT_COMMIT_SHA build arg on Railway; builds that pass no args
#      — the esign-image.yml CI check, plain local `docker build` — bake 'dev'),
#   3. the literal 'dev'.
#
# ADMIN-only by construction: shared/_navbar is rendered by layouts/application
# alone (signer-facing submit_form/start_form use layout 'form', which has no
# navbar), and the insertion point sits inside the signed_in? branch. Display
# only: no behaviour change, no JS bundle edit (ERB only, no .gz regen). The
# text-xs class picks up the brand CSS uppercase caption treatment; no new CSS.
#
# Idempotent; aborts the build if the upstream Settings-link anchor is gone; does
# NOT touch the §7(b) "Powered by DocuSeal" attribution (asserted below).

NAVBAR = '/app/app/views/shared/_navbar.html.erb'
abort "patch-version-badge: #{NAVBAR} missing" unless File.exist?(NAVBAR)

src = File.read(NAVBAR)

if src.include?('atrium-version-badge')
  warn 'patch-version-badge: already applied — skipping'
  exit 0
end

# The exact upstream Settings link — the brand CSS already targets its id.
ANCHOR = "<%= link_to t('settings'), settings_profile_index_path, " \
         "class: 'hidden md:inline-flex font-medium text-lg', id: 'account_settings_button' %>"
abort 'patch-version-badge: ERROR Settings link anchor not found in shared/_navbar' \
  unless src.include?(ANCHOR)

# Non-interpolating heredoc: the \S regexes below must land in the ERB verbatim.
BADGE = <<~'ERB'
  <% atrium_meta = File.exist?('/app/.atrium-build-meta') ? File.read('/app/.atrium-build-meta') : '' %>
  <% atrium_sha = ENV['RAILWAY_GIT_COMMIT_SHA'].presence || atrium_meta[/^ATRIUM_GIT_SHA=(\S+)/, 1].presence || 'dev' %>
  <% atrium_built = atrium_meta[/^ATRIUM_BUILT_AT=(\S+)/, 1] || 'unknown' %>
  <span id="atrium-version-badge" class="hidden md:inline-flex text-xs opacity-60 cursor-default" title="deployed commit: <%= atrium_sha %> — image built: <%= atrium_built %> (UTC)"><%= atrium_sha.first(7) %></span>
ERB

# The anchor is indented 10 spaces; the badge lands at the anchor's position, so
# its first line needs no indent and every following line (and the re-emitted
# anchor) gets the same 10.
INDENT = ' ' * 10
lines = BADGE.lines.map(&:chomp)
replacement = ([lines.fetch(0)] + lines.drop(1).map { |l| INDENT + l } + [INDENT + ANCHOR]).join("\n")
File.write(NAVBAR, src.sub(ANCHOR) { replacement })

# Guard: the §7(b) attribution partial must still rely on Docuseal.product_name.
abort 'patch-version-badge: attribution partial unexpectedly altered' \
  unless File.read('/app/app/views/shared/_powered_by.html.erb').include?('Docuseal.product_name')

warn 'patch-version-badge: OK — deployed-version badge added left of Settings (attribution intact)'
