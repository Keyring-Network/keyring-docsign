#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: wire Templates::ExecutedDateBinding (overlaid by the Dockerfile
# COPY before this runs) into the Template model as a before_save — the one
# choke point every template-save path crosses (builder PUT, API PUT incl. its
# roles-append shortcut, clone, uploads, MCP). Every save SELF-HEALS fields
# carrying the preferences.executed_date marker: forces type 'date', readonly
# true, required false, default_value '{{date}}', and re-points them to the
# CURRENT last submitter — a tampered flag can never turn the system field back
# into a signer-facing date picker.
#
# Anchored on exact upstream literals; ABORTS the build if any moved (an
# upstream bump fails loudly). Asserts the seams the overlay leans on, incl.
# that both save controllers still permit arbitrary `preferences` keys (the
# marker's transport through strong params). Idempotent. Backend-only: no
# markup and no §7(b) attribution surface touched (re-asserted).

MODEL = '/app/app/models/template.rb'
LIB = '/app/lib/templates/executed_date_binding.rb'

ANCHOR = "  before_validation :maybe_set_default_folder, on: :create\n"
ADDITION =
  "  before_save { Templates::ExecutedDateBinding.normalize!(self) }" \
  " # ATRIUM: executed-date invariant\n"
MARKER = 'ExecutedDateBinding.normalize!'

abort 'patch-executed-date-binding: ERROR lib overlay missing — COPY it first' \
  unless File.exist?(LIB)

src = File.read(MODEL)

if src.include?(MARKER)
  warn 'patch-executed-date-binding: already applied — skipping'
  exit 0
end

count = src.scan(ANCHOR).length
abort "patch-executed-date-binding: ERROR model anchor found #{count}x " \
      '(expected 1; DocuSeal model changed?)' unless count == 1

File.write(MODEL, src.sub(ANCHOR, ANCHOR + ADDITION))

# Seams the normalization depends on — fail the BUILD, not the first request.
[
  [MODEL, 'serialize :fields, coder: JSON'],
  [MODEL, 'serialize :submitters, coder: JSON'],
  ['/app/app/controllers/templates_controller.rb', 'preferences: {},'],
  ['/app/app/controllers/api/templates_controller.rb', 'preferences: {},'],
  ['/app/config/application.rb', 'autoload_lib']
].each do |file, needle|
  abort "patch-executed-date-binding: ERROR seam missing: #{needle.inspect} in #{file}" \
    unless File.exist?(file) && File.read(file).include?(needle)
end

abort 'patch-executed-date-binding: ERROR template.rb failed syntax check' \
  unless system('ruby', '-c', MODEL, out: File::NULL, err: File::NULL)

# Guard: the §7(b) "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-executed-date-binding: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn 'patch-executed-date-binding: OK — executed-date fields self-heal ' \
     '(date/readonly/not-required/{{date}}/last submitter) on every save'
