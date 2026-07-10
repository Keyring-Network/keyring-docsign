#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: add a distinct "Executed Date" field type to the template/signing
# builder — a SYSTEM field: readonly, never a signing-form step, and stamped
# server-side with the date the contract became FULLY EXECUTED (all parties
# completed, latest completed_at — see patch-executed-date-stamp.rb), regardless
# of signing order. This lets you sign your side first and distribute, and still
# get a correct execution date — distinct from DocuSeal's per-signer "Date
# signed" (`datenow`), which stamps whichever signer it is assigned to at THEIR
# completion.
#
# DocuSeal has no native "all-parties-executed" field, so `executeddate` is a
# Keyring UI-only field-type key that is converted to a real DocuSeal `date` field
# (readonly, default `{{date}}`, preferences.executed_date marker) AND bound to
# `template.submitters[last]` (display/ownership only — the stamp is
# binding-independent) before it is ever stored — the persisted type is always a
# valid `date`, never `executeddate`. Mirrors the transform DocuSeal applies to
# `datenow`.
#
# Five surgical edits to the minified Vue bundle (each anchor is a globally-unique
# upstream literal; counts asserted == 1):
#   1. buildNewField  (draw-to-add path; field `r`, type `n`)
#   2. addField       (click-to-add path; field `i`, type `e`)
#   3. onDropfield    (drag-and-drop path; field `t`)
#      — each: executeddate -> {type:date, readonly, default_value:"{{date}}"} and
#        submitter_uuid := last submitter (falls back to the selected submitter).
#   4. fieldIcons     add `executeddate:f.A` (reuse the datenow calendar icon) so the
#                     tile renders in the field-types grid.
#   5. fieldNames     add `executeddate:"Executed Date"` so the tile is labelled.
#
# Modelled on patch-field-types.rb: glob packs/js/*.js, replace anchored on exact
# literals, regenerate each edited chunk's .gz sibling and drop the stale .br.
# ABORTS the build if any anchor is missing/duplicated, so an upstream DocuSeal bump
# fails loudly instead of silently shipping a broken picker. Touches no markup
# elsewhere, no product name, and not the §7(b) "Powered by DocuSeal" attribution
# (re-asserted below).

DIR = '/app/public/packs/js'
require 'zlib'

# Re-bind a new field to the LAST submitter (the executing party); `?.uuid` guards
# an empty list and `|| <field>.submitter_uuid` keeps the selected submitter then.
# The preferences.executed_date marker is the field's durable identity, surviving
# renames and never set on per-signer "Date Signed" (datenow) fields: the save
# hook (patch-executed-date-binding.rb) keys on it to SELF-HEAL the field's shape
# + binding on every save, and the completion overlay
# (patch-executed-date-stamp.rb) keys on it to stamp at FULL execution.
LAST = 'this.template.submitters[this.template.submitters.length-1]?.uuid'

# [name, old (unique upstream literal), new (old + the executeddate sibling)]
EDITS = [
  ['buildNewField',
   '"datenow"===n&&(r.type="date",r.readonly=!0,r.default_value="{{date}}")',
   '"datenow"===n&&(r.type="date",r.readonly=!0,r.default_value="{{date}}"),' \
   "\"executeddate\"===n&&(r.type=\"date\",r.readonly=!0,r.default_value=\"{{date}}\"," \
   "r.preferences={...r.preferences,executed_date:!0},r.submitter_uuid=#{LAST}||r.submitter_uuid)"],
  ['addField',
   '"datenow"===e&&(i.type="date",i.readonly=!0,i.default_value="{{date}}")',
   '"datenow"===e&&(i.type="date",i.readonly=!0,i.default_value="{{date}}"),' \
   "\"executeddate\"===e&&(i.type=\"date\",i.readonly=!0,i.default_value=\"{{date}}\"," \
   "i.preferences={...i.preferences,executed_date:!0},i.submitter_uuid=#{LAST}||i.submitter_uuid)"],
  ['onDropfield',
   '"datenow"===t.type&&(t.type="date",t.readonly=!0,t.default_value="{{date}}")',
   '"datenow"===t.type&&(t.type="date",t.readonly=!0,t.default_value="{{date}}"),' \
   "\"executeddate\"===t.type&&(t.type=\"date\",t.readonly=!0,t.default_value=\"{{date}}\"," \
   "t.preferences={...t.preferences,executed_date:!0},t.submitter_uuid=#{LAST}||t.submitter_uuid)"],
  ['fieldIcons', 'datenow:f.A,', 'datenow:f.A,executeddate:f.A,'],
  ['fieldNames', 'datenow:this.t("date_signed"),', 'datenow:this.t("date_signed"),executeddate:"Executed Date",'],
].freeze

MARKER = 'executeddate:f.A'

js = Dir.glob(File.join(DIR, '*.js')).reject { |p| p.end_with?('.map') }.sort
abort "patch-executed-date: ERROR no JS chunks under #{DIR}" if js.empty?

contents = js.to_h { |p| [p, File.read(p)] }

if contents.values.any? { |s| s.include?(MARKER) }
  warn 'patch-executed-date: already applied (executeddate tile present) — skipping'
  exit 0
end

# Each anchor MUST appear exactly once across the whole tree, or the bundle changed.
EDITS.each do |name, old, _new|
  count = contents.values.sum { |s| s.scan(old).length }
  abort "patch-executed-date: ERROR anchor '#{name}' found #{count}x (expected 1; DocuSeal bundle changed?)" \
    unless count == 1
end

modified = []
contents.each do |file, orig|
  src = orig.dup
  EDITS.each { |_name, old, new| src = src.sub(old) { new } if src.include?(old) }
  next if src == orig

  File.write(file, src)
  Zlib::GzipWriter.open("#{file}.gz") { |gz| gz.write(src) }
  File.delete("#{file}.br") if File.exist?("#{file}.br")
  modified << File.basename(file)
end

abort 'patch-executed-date: ERROR no chunk modified' if modified.empty?

# Guard: the §7(b) "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-executed-date: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn "patch-executed-date: OK — Executed Date tile added (system field, stamps at full execution) in: #{modified.join(', ')}"
