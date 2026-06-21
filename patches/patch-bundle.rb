#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH (see apps/esign/README.md): widen the DocuSeal template-builder
# file-picker so office documents can be selected and drag-dropped. The backend
# (create_attachments.rb) converts them to PDF; this only unblocks the UI.
#
# Two edits to the compiled Webpack bundle /app/public/packs/js/application-*.js:
#   1. the `accept` attribute string  "image/*, application/pdf, application/zip,
#      application/json"  (appears 9x) gains the office MIME types plus every
#      office extension, so the OS file dialog offers .docx/.doc/... files.
#   2. the drag-drop MIME guard regex gains the office MIME types so dropped
#      office files pass validation.
#
# Why Ruby and not sed: the bundle is a single ~527 KB minified line; busybox sed
# (the only sed in the base image) mishandles global replace on a line that long.
# Ruby ships with DocuSeal, and String#gsub with STRING arguments does literal,
# escape-free replacement of every occurrence. No new runtime dependency.
#
# Fragility note: the substitutions target exact upstream string literals. A
# future DocuSeal release that reworks these strings will make this script raise
# and FAIL THE BUILD (by design) rather than silently ship an unpatched UI. The
# bundle filename carries a content hash, so we glob for it instead of pinning.

BUNDLE = Dir.glob('/app/public/packs/js/application-*.js').first
abort 'patch-bundle: no application-*.js bundle found' if BUNDLE.nil?
warn "patch-bundle: target bundle = #{BUNDLE}"

src = File.read(BUNDLE)

# --- exact upstream literals ------------------------------------------------
ACCEPT_OLD = 'image/*, application/pdf, application/zip, application/json'
ACCEPT_ADD =
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document, ' \
  'application/msword, ' \
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet, ' \
  'application/vnd.ms-excel, ' \
  'application/vnd.oasis.opendocument.text, ' \
  'application/rtf, ' \
  '.docx, .doc, .xlsx, .xls, .odt, .rtf'
ACCEPT_NEW = "#{ACCEPT_OLD}, #{ACCEPT_ADD}"

# The bundle stores the regex slashes escaped as \/ ; these are literal strings,
# so the backslash here is a single real backslash byte.
REGEX_OLD = '(?:image\/)|(?:application\/pdf)|(?:application\/zip)|(?:application\/json)'
REGEX_ADD =
  '|(?:application\/vnd.openxmlformats-officedocument.wordprocessingml.document)' \
  '|(?:application\/msword)' \
  '|(?:application\/vnd.openxmlformats-officedocument.spreadsheetml.sheet)' \
  '|(?:application\/vnd.ms-excel)' \
  '|(?:application\/vnd.oasis.opendocument.text)' \
  '|(?:application\/rtf)'
REGEX_NEW = "#{REGEX_OLD}#{REGEX_ADD}"

# --- apply (literal, idempotent) -------------------------------------------
def patch(src, old, neu, label)
  if src.include?(neu)
    warn "patch-bundle: #{label} already patched — skipping"
    return [src, 0]
  end
  count = src.scan(old).size
  abort "patch-bundle: ERROR #{label} literal not found; DocuSeal bundle changed" if count.zero?
  # gsub with STRING args = literal replacement (no regex / no backref surprises).
  [src.gsub(old, neu), count]
end

src, accept_n = patch(src, ACCEPT_OLD, ACCEPT_NEW, 'accept')
src, regex_n = patch(src, REGEX_OLD, REGEX_NEW, 'drag-drop regex')

File.write(BUNDLE, src)

# --- verify the patch actually landed --------------------------------------
final = File.read(BUNDLE)
abort 'patch-bundle: post-check FAILED (accept MIME missing)' \
  unless final.include?('application/vnd.openxmlformats-officedocument.wordprocessingml.document, application/msword')
abort 'patch-bundle: post-check FAILED (accept extensions missing)' \
  unless final.include?('.docx, .doc, .xlsx, .xls, .odt, .rtf')
abort 'patch-bundle: post-check FAILED (drag-drop MIME missing)' \
  unless final.include?('(?:application\/msword)')

# --- re-hash so the edited bundle is served under a NEW url -----------------
# Railway edge-caches /packs assets for a year (cache-control s-maxage=31536000)
# keyed on the URL. Editing the bundle in place keeps the upstream content hash,
# so the edge (and browsers) would serve the STALE unpatched copy. We therefore
# rename the patched bundle to a fresh content hash, regenerate its gzip sibling
# (every browser sends Accept-Encoding: gzip, so the .gz is what actually ships),
# drop the now-stale brotli sibling (no brotli tool in the image — Rails falls
# back to .gz), and repoint manifest.json so the app emits the new, uncached url.
require 'digest'
require 'zlib'

dir       = File.dirname(BUNDLE)
old_base  = File.basename(BUNDLE, '.js')          # application-<oldhash>
old_hash  = old_base.sub('application-', '')
new_hash  = Digest::SHA256.hexdigest(src)[0, 20]  # 20 hex chars, like webpack
new_base  = "application-#{new_hash}"
new_js    = File.join(dir, "#{new_base}.js")

File.write(new_js, src)
Zlib::GzipWriter.open("#{new_js}.gz") { |gz| gz.write(src) }

# remove the in-place old functional variants (.js/.gz/.br). The *.js.map files
# stay at the old hash — the patched bundle's sourceMappingURL still points there.
['.js', '.js.gz', '.js.br'].each do |ext|
  f = File.join(dir, "#{old_base}#{ext}")
  File.delete(f) if File.exist?(f)
end

# repoint manifest.json: application-<old>.js -> application-<new>.js, but NOT the
# .map entry (negative lookahead) since maps keep the old hash.
manifest = '/app/public/packs/manifest.json'
mj = File.read(manifest)
mj = mj.gsub(/application-#{Regexp.escape(old_hash)}\.js(?!\.map)/, "#{new_base}.js")
File.write(manifest, mj)

abort 'patch-bundle: rehash FAILED (new bundle missing)' unless File.exist?(new_js)
abort 'patch-bundle: rehash FAILED (gzip missing)' unless File.exist?("#{new_js}.gz")
abort 'patch-bundle: rehash FAILED (old bundle still present)' if File.exist?(BUNDLE)
abort 'patch-bundle: rehash FAILED (manifest not repointed)' \
  unless File.read(manifest).include?("#{new_base}.js")

warn "patch-bundle: OK — accept patched: #{accept_n}, regex patched: #{regex_n}; " \
     "rehashed #{old_hash} -> #{new_hash}"
