#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: align the submission status-badge colours with the Keyring DS.
# DocuSeal maps the "opened" status to badge-warning (amber) — but amber is the
# single rationed brand accent, not a status colour, and an amber badge on every
# opened submission floods it. Remap "opened" to badge-info (blue, the
# in-progress / viewed hue), matching the "awaiting"/"sent" statuses. The other
# mappings (completed=green, declined=red) already match the DS.
#
# Idempotent; aborts the build if the upstream mapping literal is gone.

FILE = '/app/app/views/templates/_submission.html.erb'
abort "patch-status-badges: #{FILE} missing" unless File.exist?(FILE)

src = File.read(FILE)
OLD = "'opened' => 'badge-warning'"
NEU = "'opened' => 'badge-info'"

if src.include?(NEU)
  warn 'patch-status-badges: already applied — skipping'
else
  abort 'patch-status-badges: ERROR opened/badge-warning mapping not found (view changed?)' \
    unless src.include?(OLD)
  File.write(FILE, src.sub(OLD, NEU))
  warn 'patch-status-badges: OK — "opened" status remapped from amber to blue (badge-info)'
end
