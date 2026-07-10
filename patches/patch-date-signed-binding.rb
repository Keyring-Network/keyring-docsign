#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: wire Templates::DateSignedBinding (overlaid by the Dockerfile
# COPY before this runs) into the Template model as a SECOND before_save,
# registered right after the executed-date hook — the one choke point every
# template-save path crosses (builder PUT, API PUT incl. its roles-append
# shortcut, clone, uploads, MCP). Every save SELF-HEALS per-signer "Date
# Signed" fields (preferences.date_signed marker, or the builder's datenow
# shape: type 'date' + '{{date}}' default): forces type 'date', readonly true,
# required false, default_value '{{date}}' — WITHOUT touching the submitter
# binding (a signing date belongs to its own signer) — so a lost readonly flag
# can never turn the auto-stamped date back into an editable prompt.
# Executed-date-marked fields are excluded; their own hook owns them.
#
# Anchored on the exact hook line patch-executed-date-binding added (that patch
# therefore MUST run first — the Dockerfile orders it so); ABORTS the build if
# it is missing (an upstream bump or patch reshuffle fails loudly). Asserts the
# seams the overlay leans on, incl. that both save controllers still permit
# arbitrary `preferences` keys (the marker's transport through strong params).
# Idempotent. Backend-only: no markup and no §7(b) attribution surface touched
# (re-asserted).

MODEL = '/app/app/models/template.rb'
LIB = '/app/lib/templates/date_signed_binding.rb'
BINDING_LIB = '/app/lib/templates/executed_date_binding.rb'

ANCHOR =
  "  before_save { Templates::ExecutedDateBinding.normalize!(self) }" \
  " # ATRIUM: executed-date invariant\n"
ADDITION =
  "  before_save { Templates::DateSignedBinding.normalize!(self) }" \
  " # ATRIUM: date-signed invariant\n"
MARKER = 'DateSignedBinding.normalize!'

abort 'patch-date-signed-binding: ERROR lib overlay missing — COPY it first' \
  unless File.exist?(LIB)

# The lib reuses the executed-date exclusion predicate + INVARIANT constant.
abort 'patch-date-signed-binding: ERROR executed_date_binding overlay missing (predicate + invariant)' \
  unless File.exist?(BINDING_LIB) &&
         File.read(BINDING_LIB).then { |s| s.include?('def executed_date_field?') && s.include?('INVARIANT') }

src = File.read(MODEL)

if src.include?(MARKER)
  warn 'patch-date-signed-binding: already applied — skipping'
  exit 0
end

count = src.scan(ANCHOR).length
abort "patch-date-signed-binding: ERROR executed-date hook anchor found #{count}x " \
      '(expected 1; patch-executed-date-binding must run first)' unless count == 1

File.write(MODEL, src.sub(ANCHOR, ANCHOR + ADDITION))

# Seams the normalization depends on — fail the BUILD, not the first request.
[
  [MODEL, 'serialize :fields, coder: JSON'],
  ['/app/app/controllers/templates_controller.rb', 'preferences: {},'],
  ['/app/app/controllers/api/templates_controller.rb', 'preferences: {},'],
  ['/app/config/application.rb', 'autoload_lib']
].each do |file, needle|
  abort "patch-date-signed-binding: ERROR seam missing: #{needle.inspect} in #{file}" \
    unless File.exist?(file) && File.read(file).include?(needle)
end

[MODEL, LIB].each do |file|
  abort "patch-date-signed-binding: ERROR #{file} failed syntax check" \
    unless system('ruby', '-c', file, out: File::NULL, err: File::NULL)
end

# Guard: the §7(b) "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-date-signed-binding: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn 'patch-date-signed-binding: OK — date-signed fields self-heal ' \
     '(date/readonly/not-required/{{date}}, own signer kept) on every save'
