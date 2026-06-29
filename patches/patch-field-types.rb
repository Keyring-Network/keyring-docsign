#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: fix the template/signing builder's field-type ADD-GRID
# (#field-types-grid, compiled from fields.vue into the lazy packs/js chunks).
# Two surgical edits to the minified Vue bundle:
#
#   1. SHOW "date signed": DocuSeal already ships a 'datenow' field type
#      (t('date_signed'); on add it becomes a readonly date prefilled "{{date}}"),
#      but the grid's source list is `fieldIcons` filtered by a `skipTypes` array
#      that lists "datenow" — so the tile never renders. We drop "datenow" from
#      that array, so it becomes a normal selectable/draggable field-type button.
#      (The same `skipTypes` also gates field_type.vue's type-change dropdown, so
#      "date signed" becomes pickable there too — consistent, no extra behaviour.)
#
#   2. REMOVE the locked "Phone" upsell: when SMS phone isn't enabled the grid
#      renders a disabled tile linking to docuseal.com/pricing with the tooltip
#      "Unlock SMS-verified phone number field with paid plan…". That tile is the
#      `key:1` false-branch of the phone sub-ternary; we replace just that
#      expression with Vue's empty-render `(0,l.Q3)("",!0)` so phone renders
#      nothing. The payment / verification / kba locked tiles are untouched, and
#      the two other docuseal.com/pricing links (unrelated upgrade modals) are
#      out of scope — this only edits the field-grid phone tile.
#
# Modelled on patch-field-icons.rb: glob packs/js/*.js, regex-replace anchored on
# exact upstream literals, regenerate each edited chunk's .gz sibling (served when
# Accept-Encoding: gzip) and drop the stale .br. ABORTS the build if any anchor is
# missing, so an upstream DocuSeal bump fails loudly instead of silently shipping
# the wrong picker. Touches no markup elsewhere, no product name, and not the
# §7(b) "Powered by DocuSeal" attribution (re-asserted below).

DIR = '/app/public/packs/js'
require 'zlib'

# --- anchors (exact upstream literals; counts asserted across the whole tree) ---

# (1) the skipTypes array that hides 'datenow' from the grid + type dropdown.
SKIP_OLD = 'skipTypes:()=>["heading","datenow","strikethrough"]'
SKIP_NEW = 'skipTypes:()=>["heading","strikethrough"]'

# (2) the locked phone upsell tile (key:1) — start..end are each globally unique.
PHONE_TILE_START =
  '((0,l.uX)(),(0,l.CE)("div",{key:1,class:(0,r.C4)(["tooltip tooltip-bottom flex",' \
  '{"tooltip-bottom-end":n.withPayment'
PHONE_TILE_END = '],10,oi))'
PHONE_TILE_RE = /#{Regexp.escape(PHONE_TILE_START)}.*?#{Regexp.escape(PHONE_TILE_END)}/m
EMPTY_RENDER = '(0,l.Q3)("",!0)'

js = Dir.glob(File.join(DIR, '*.js')).reject { |p| p.end_with?('.map') }.sort
abort "patch-field-types: ERROR no JS chunks under #{DIR}" if js.empty?

# Idempotency: if the bundle already shows the fully-applied state — the post-edit
# skipTypes form present AND no chunk still carries the locked phone-tile anchor —
# this is a re-run; exit cleanly without rewriting anything.
contents = js.to_h { |p| [p, File.read(p)] }
already_skip  = contents.values.any? { |s| s.include?(SKIP_NEW) }
already_phone = contents.values.none? { |s| s.include?(PHONE_TILE_START) }
if already_skip && already_phone && contents.values.none? { |s| s.include?(SKIP_OLD) }
  warn 'patch-field-types: already applied (datenow shown, phone upsell removed) — skipping'
  exit 0
end

# Fresh apply. Both upstream anchors MUST be present or the bundle changed: abort so
# an upstream bump fails loudly instead of silently shipping the wrong picker.
abort 'patch-field-types: ERROR skipTypes/datenow anchor not found (DocuSeal bundle changed?)' \
  unless contents.values.any? { |s| s.include?(SKIP_OLD) }
abort 'patch-field-types: ERROR locked phone-tile anchor not found (DocuSeal bundle changed?)' \
  unless contents.values.any? { |s| s.include?(PHONE_TILE_START) }

skip_hits = 0
phone_hits = 0
modified = []

contents.each do |file, orig|
  src = orig.dup

  if src.include?(SKIP_OLD) # (1) datenow grid visibility
    skip_hits += src.scan(SKIP_OLD).length
    src = src.gsub(SKIP_OLD, SKIP_NEW)
  end

  if src.include?(PHONE_TILE_START) # (2) locked phone upsell tile
    abort "patch-field-types: phone tile end marker missing in #{File.basename(file)}" \
      unless src =~ PHONE_TILE_RE
    phone_hits += src.scan(PHONE_TILE_RE).length
    src = src.gsub(PHONE_TILE_RE, EMPTY_RENDER)
  end

  next if src == orig

  File.write(file, src)
  Zlib::GzipWriter.open("#{file}.gz") { |gz| gz.write(src) }
  File.delete("#{file}.br") if File.exist?("#{file}.br")
  modified << File.basename(file)
end

abort 'patch-field-types: ERROR no chunk modified' if modified.empty?

# Guard: the §7(b) "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-field-types: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn "patch-field-types: OK — datenow shown (#{skip_hits} skipTypes), " \
     "phone upsell removed (#{phone_hits} tile) in: #{modified.join(', ')}"
