#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: rebrand the ADMIN-facing logo to Keyring. Upstream renders the
# DocuSeal flame mark from a single shared partial (shared/_logo.html.erb) on the
# navbar, the template builder header, submissions, the share-link QR, and the
# landing page. We replace that partial with the Keyring app icon (served at
# /keyring-mark.png by this image's brand assets), honouring the same
# class/width/height locals so the icon call sites keep their sizing. The NAVBAR
# additionally gets the full Keyring horizontal wordmark lockup (keyring-logo.svg)
# in place of the icon + "DocuSeal" text.
#
# IMPORTANT (AGPL §7(b)): this is logo/wordmark branding only. It does NOT touch
# the "Powered by DocuSeal" attribution (shared/_powered_by.html.erb, which uses
# Docuseal.product_name); a guard below asserts that partial is intact.
#
# Fails the build if the upstream markup it targets is gone, so a version bump
# can't silently leave the DocuSeal logo in place.

LOGO = '/app/app/views/shared/_logo.html.erb'
TITLE = '/app/app/views/shared/_title.html.erb'

# --- 1) shared/_logo: DocuSeal flame SVG -> Keyring mark <img> ----------------
abort "patch-admin-logo: #{LOGO} missing" unless File.exist?(LOGO)
logo_src = File.read(LOGO)
KEYRING_IMG = <<~ERB
  <img src="/keyring-mark.png" alt="Keyring"
       class="<%= local_assigns[:class] %> rounded-md object-contain"
       height="<%= local_assigns.fetch(:height, '37') %>"
       width="<%= local_assigns.fetch(:width, '37') %>" />
ERB
unless logo_src.include?('/keyring-mark.png')
  # Guard: confirm we are replacing the known upstream DocuSeal mark.
  abort 'patch-admin-logo: ERROR upstream DocuSeal logo markup not found in shared/_logo' \
    unless logo_src.include?('viewBox="0 0 180 180"') && logo_src.include?('color: #e97a42')
  File.write(LOGO, KEYRING_IMG)
end

# --- 2) navbar: icon + "DocuSeal" text -> Keyring wordmark lockup -------------
abort "patch-admin-logo: #{TITLE} missing" unless File.exist?(TITLE)
title_src = File.read(TITLE)
KEYRING_WORDMARK = %(<img src="/keyring-logo.svg" alt="Keyring" class="h-7 md:h-8 w-auto" />\n)
unless title_src.include?('/keyring-logo.svg')
  abort 'patch-admin-logo: ERROR navbar wordmark literal not found in shared/_title' \
    unless title_src.include?('<span>DocuSeal</span>')
  File.write(TITLE, KEYRING_WORDMARK)
end

# Guard: the §7(b) attribution partial must still rely on Docuseal.product_name.
abort 'patch-admin-logo: attribution partial unexpectedly altered' \
  unless File.read('/app/app/views/shared/_powered_by.html.erb').include?('Docuseal.product_name')

warn 'patch-admin-logo: OK — admin logo + navbar wordmark rebranded to Keyring (attribution intact)'
