#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: wire Submissions::ExecutedDateStamp (overlaid by the Dockerfile
# COPY before this runs) into the two seams that decide WHEN an executed-date
# field (preferences.executed_date marker) gets its value:
#
#   1. Submitters::SubmitValues#merge_default_values SKIPS marked fields, so
#      '{{date}}' is never resolved at the bound submitter's completion — that
#      date is "when this signer signed", not "when the contract was executed".
#   2. Submissions::GenerateResultAttachments#fill_submitter_fields stamps a
#      marked field submitter-agnostically in the FINAL layer only (every party
#      completed, and the generating submitter is the last completer), value =
#      the LATEST completed_at, formatted by the untouched downstream
#      TimeUtils.format_date_string call (account timezone, preferences.format).
#      Earlier layers skip marked fields entirely, so the stamp renders exactly
#      once — including in the combined attachment, whose generation re-runs the
#      same fill for the final completer on top of the previous layer's docs.
#
# Anchored on exact upstream literals; ABORTS the build if any moved (an
# upstream bump fails loudly). Asserts every seam the overlay leans on and
# syntax-checks what it edits. Idempotent. Backend-only: no markup and no
# §7(b) attribution surface touched (re-asserted).

SUBMIT = '/app/lib/submitters/submit_values.rb'
RESULT = '/app/lib/submissions/generate_result_attachments.rb'
LIB = '/app/lib/submissions/executed_date_stamp.rb'
BINDING_LIB = '/app/lib/templates/executed_date_binding.rb'

MARKER = 'ExecutedDateStamp'

# --- edit 1: skip early '{{date}}' resolution for marked fields -------------
MERGE_ANCHOR =
  "    def merge_default_values(submitter, with_verification: true)\n" \
  "      default_values = submitter.submission.template_fields.each_with_object({}) do |field, acc|\n" \
  "        next if field['submitter_uuid'] != submitter.uuid\n"
MERGE_ADDITION =
  "        # ATRIUM: executed-date fields are system fields — never resolved at\n" \
  "        # the bound submitter's completion; stamped at FULL execution instead.\n" \
  "        next if Submissions::ExecutedDateStamp.system_field?(field)\n"

# --- edit 2: the field-loop gate in fill_submitter_fields -------------------
GATE_ANCHOR =
  "        next if field['submitter_uuid'] != submitter.uuid && field['type'] != 'heading' &&\n" \
  "                (field['type'] != 'strikethrough' || field['conditions'].present?)\n"
GATE_REPLACEMENT =
  "        # ATRIUM: executed-date fields render submitter-agnostically, exactly\n" \
  "        # once, in the final completer's layer — earlier layers skip them.\n" \
  "        executed_date_stamp = Submissions::ExecutedDateStamp.stamp_value(field, submitter)\n" \
  "        next if executed_date_stamp == :skip\n" \
  "        next if executed_date_stamp.nil? && field['submitter_uuid'] != submitter.uuid && " \
  "field['type'] != 'heading' &&\n" \
  "                (field['type'] != 'strikethrough' || field['conditions'].present?)\n"

# --- edit 3: inject the execution-date value ---------------------------------
VALUE_ANCHOR =
  "          value = submitter.values[field['uuid']]\n" \
  "          value = field['default_value'] if field['type'] == 'heading'\n"
VALUE_ADDITION =
  "          value = executed_date_stamp if executed_date_stamp # ATRIUM: full-execution date\n"

abort 'patch-executed-date-stamp: ERROR lib overlay missing — COPY it first' unless File.exist?(LIB)
abort 'patch-executed-date-stamp: ERROR executed_date_binding overlay missing (marker predicate)' \
  unless File.exist?(BINDING_LIB) && File.read(BINDING_LIB).include?('def executed_date_field?')

submit_src = File.read(SUBMIT)
result_src = File.read(RESULT)

if submit_src.include?(MARKER) && result_src.include?(MARKER)
  warn 'patch-executed-date-stamp: already applied — skipping'
  exit 0
end

[
  ['merge_default_values', SUBMIT, submit_src, MERGE_ANCHOR],
  ['fill gate', RESULT, result_src, GATE_ANCHOR],
  ['fill value', RESULT, result_src, VALUE_ANCHOR]
].each do |name, file, src, anchor|
  count = src.scan(anchor).length
  abort "patch-executed-date-stamp: ERROR anchor '#{name}' found #{count}x in #{file} " \
        '(expected 1; DocuSeal changed?)' unless count == 1
end

File.write(SUBMIT, submit_src.sub(MERGE_ANCHOR, MERGE_ANCHOR + MERGE_ADDITION))
File.write(RESULT, result_src.sub(GATE_ANCHOR, GATE_REPLACEMENT).sub(VALUE_ANCHOR, VALUE_ANCHOR + VALUE_ADDITION))

# Seams the stamp leans on — fail the BUILD, not the first completion:
# the downstream date formatting that renders the injected value, the blank-skip
# that keeps marked fields off earlier layers, the '{{date}}' shape helpers the
# value mirrors, autoloading of /app/lib, and the combined attachment reusing
# the same fill for the final completer.
[
  [RESULT, "value = TimeUtils.format_date_string(value, field.dig('preferences', 'format'), locale, timezone:)"],
  [RESULT, 'next if Array.wrap(value).compact_blank.blank?'],
  ['/app/lib/time_utils.rb', 'def format_with_time?'],
  ['/app/lib/time_utils.rb', 'def month_only_format?'],
  ['/app/config/application.rb', 'autoload_lib'],
  ['/app/lib/submissions/generate_combined_attachment.rb',
   'pdfs_index = Submissions::GenerateResultAttachments.generate_pdfs(submitter)']
].each do |file, needle|
  abort "patch-executed-date-stamp: ERROR seam missing: #{needle.inspect} in #{file}" \
    unless File.exist?(file) && File.read(file).include?(needle)
end

[SUBMIT, RESULT].each do |file|
  abort "patch-executed-date-stamp: ERROR #{file} failed syntax check" \
    unless system('ruby', '-c', file, out: File::NULL, err: File::NULL)
end

# Guard: the §7(b) "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-executed-date-stamp: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn 'patch-executed-date-stamp: OK — executed-date stamps once, at full execution, in the final layer'
