#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH (AGPL-3.0 §13 source-offer): this is a MODIFIED DocuSeal served to
# users over a network, so we must offer those users the Corresponding Source. We
# inject a small "Source code" link into the shared attribution partial
# (shared/_powered_by.html.erb) — which renders on the signer-facing pages — so
# the offer appears everywhere the attribution does.
#
# IMPORTANT (AGPL §7(b)): this does NOT touch the upstream "Powered by DocuSeal"
# notice. The link is appended AFTER it as a separate element; the attribution
# markup is left exactly as upstream ships it.
#
# Fragility note: targets an exact upstream literal and FAILS THE BUILD if it is
# gone, so an upstream bump can't silently drop the source offer.

VIEW = '/app/app/views/shared/_powered_by.html.erb'
SOURCE_URL = 'https://github.com/Keyring-Network/keyring-docsign'

abort "add-source-link: #{VIEW} missing" unless File.exist?(VIEW)
src = File.read(VIEW)

# Anchor: the end of the upstream attribution line (unique in this partial).
ANCHOR = "<%= t('open_source_documents_software') %>"
LINK = %(\n  <span class="block text-xs opacity-70 mt-0.5">) +
       %(<a href="#{SOURCE_URL}" target="_blank" rel="noopener noreferrer" class="underline">) +
       %(Source code</a></span>)

if src.include?(SOURCE_URL)
  warn 'add-source-link: already applied — skipping'
else
  abort 'add-source-link: ERROR anchor not found; DocuSeal attribution partial changed' \
    unless src.include?(ANCHOR)
  src = src.sub(ANCHOR, ANCHOR + LINK)
  File.write(VIEW, src)
  abort 'add-source-link: post-check FAILED (link missing)' \
    unless File.read(VIEW).include?(SOURCE_URL)
  # Guard: the upstream attribution must still be present and intact.
  abort 'add-source-link: post-check FAILED (attribution disturbed)' \
    unless File.read(VIEW).include?("<%= t('powered_by') %>")
  warn 'add-source-link: OK — source-offer link injected after attribution'
end
