#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: rebrand the signer-facing page HEADER to the Keyring wordmark —
# replace the DocuSeal logo render with the Keyring wordmark image (served at
# /keyring-logo.svg by the brand assets this image copies into /app/public) and
# REMOVE the separate product-name text element entirely. The result on both the
# submit_form and start_form headers is just the wordmark, no product-name text.
#
# The product-name text element is replaced by an HTML comment sentinel
# (<!--keyring-wordmark-->) rather than an empty string, so include?(sentinel)
# can detect an already-applied patch and stay idempotent across rebuilds.
#
# IMPORTANT (AGPL §7(b)): this is HEADER BRANDING only. It does NOT touch the
# "Powered by DocuSeal" attribution, which lives in a separate partial
# (shared/_powered_by.html.erb) and uses Docuseal.product_name (= "DocuSeal").
# That notice stays exactly as upstream ships it; a guard below asserts it.
#
# Fails the build if the upstream header markup changed (so a version bump can't
# silently leave the DocuSeal header in place).

WORDMARK = %(<img src="/keyring-logo.svg" alt="Keyring" class="h-8 md:h-10 w-auto" />)
SENTINEL = '<!--keyring-wordmark-->'

EDITS = {
  '/app/app/views/submit_form/_docuseal_logo.html.erb' => [
    ["<%= render 'shared/logo', class: 'w-9 h-9 md:w-12 md:h-12' %>", WORDMARK],
    ['<span><%= Docuseal.product_name %></span>', SENTINEL],
  ],
  '/app/app/views/start_form/_docuseal_logo.html.erb' => [
    ["<%= render 'shared/logo', width: '50px', height: '50px' %>", WORDMARK],
    ['<h1 class="text-5xl font-bold text-center">DocuSeal</h1>', SENTINEL],
  ],
}.freeze

EDITS.each do |path, subs|
  abort "patch-header-logo: #{path} missing" unless File.exist?(path)
  src = File.read(path)
  subs.each do |old, neu|
    next if src.include?(neu) # idempotent
    abort "patch-header-logo: ERROR literal not found in #{path}: #{old[0, 48]}..." \
      unless src.include?(old)
    src = src.sub(old, neu)
  end
  File.write(path, src)
end

# Guard: the §7(b) attribution partial must still rely on Docuseal.product_name.
abort 'patch-header-logo: attribution partial unexpectedly altered' \
  unless File.read('/app/app/views/shared/_powered_by.html.erb').include?('Docuseal.product_name')

warn 'patch-header-logo: OK — header rebranded to Keyring wordmark only (attribution intact)'
