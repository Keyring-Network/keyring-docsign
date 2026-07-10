#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: wire Submitters::TextMirrorFill (overlaid by the Dockerfile
# COPY before this runs) into the ONE seam where the signing form finalizes a
# completing submitter's values —
# Submitters::SubmitValues#assign_completed_attributes, immediately after the
# upstream chain (merge_default_values -> conditions -> formulas -> '{{date}}'
# resolution) and before the save that ProcessSubmitterCompletionJob renders
# from. At that point:
#
#   1. editable fields marked preferences.letter_case='upper' get their stored
#      String value upcased (the caps half of Atrium's `format=` tags);
#   2. readonly fields marked preferences.text_mirror get the FINAL value of
#      their same-name, same-submitter editable text primary (then their own
#      letter_case) — the signer typed it once, it stamps everywhere.
#
# Result generation then stamps the filled mirrors natively in the same
# completion pass (font_type bold, valign top, wrapping — all untouched
# upstream stamper behaviour). Both transforms are idempotent, so re-running
# SubmitValues cannot double-apply. API-completion paths that take caller-
# supplied values wholesale are deliberately not hooked (see the lib overlay).
#
# Anchored on the exact upstream literal; ABORTS the build if it moved (an
# upstream bump fails loudly). Asserts every seam the overlay leans on and
# syntax-checks what it edits. Idempotent. Backend-only: no markup and no
# §7(b) attribution surface touched (re-asserted).

SUBMIT = '/app/lib/submitters/submit_values.rb'
RESULT = '/app/lib/submissions/generate_result_attachments.rb'
LIB = '/app/lib/submitters/text_mirror_fill.rb'

MARKER = 'TextMirrorFill'

# The end of the completed-values finalisation chain in
# assign_completed_attributes (the method body's only call of this shape; the
# method DEFINITION line differs, so the anchor stays unique).
ANCHOR = "      submitter.values = replace_current_date_placeholders(submitter)\n"
ADDITION =
  "      # ATRIUM: finalize per-placement text formatting — upcase letter_case\n" \
  "      # fields, then fill readonly text mirrors from their primary's FINAL\n" \
  "      # value. Idempotent; runs before save + result generation.\n" \
  "      submitter.values = Submitters::TextMirrorFill.call(submitter)\n"

abort 'patch-text-mirror-fill: ERROR lib overlay missing — COPY it first' unless File.exist?(LIB)

src = File.read(SUBMIT)

if src.include?(MARKER)
  warn 'patch-text-mirror-fill: already applied — skipping'
  exit 0
end

count = src.scan(ANCHOR).length
abort "patch-text-mirror-fill: ERROR anchor found #{count}x in #{SUBMIT} " \
      '(expected 1; DocuSeal changed?)' unless count == 1

File.write(SUBMIT, src.sub(ANCHOR, ANCHOR + ADDITION))

# Seams the fill leans on — fail the BUILD, not the first completion:
# * a readonly field is rejected on direct POST ('Read-only field'), so the
#   mirror can only ever be written by this overlay, and it never enters the
#   required-fields check (readonly excluded);
# * the stamper skips blank values (a valueless mirror renders nothing) and
#   honors font_type (native bold) + valign (top-aligned wrap) per field;
# * /app/lib autoloads, so Submitters::TextMirrorFill resolves.
[
  [SUBMIT, "raise ValidationError, 'Read-only field'"],
  [SUBMIT, "field['required'].present? && field['readonly'].blank?"],
  [RESULT, 'next if Array.wrap(value).compact_blank.blank?'],
  [RESULT, "font_variant = (field.dig('preferences', 'font_type').presence || 'none').to_sym"],
  [RESULT, "text_valign = (field.dig('preferences', 'valign').to_s.presence || 'center').to_sym"],
  ['/app/config/application.rb', 'autoload_lib']
].each do |file, needle|
  abort "patch-text-mirror-fill: ERROR seam missing: #{needle.inspect} in #{file}" \
    unless File.exist?(file) && File.read(file).include?(needle)
end

[SUBMIT, LIB].each do |file|
  abort "patch-text-mirror-fill: ERROR #{file} failed syntax check" \
    unless system('ruby', '-c', file, out: File::NULL, err: File::NULL)
end

# Guard: the §7(b) "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-text-mirror-fill: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn 'patch-text-mirror-fill: OK — text mirrors fill from their primary (caps applied) at completion'
