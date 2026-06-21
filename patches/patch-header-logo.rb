#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: rebrand the signer-facing page HEADER to Keyring Docsign — swap
# the DocuSeal logo mark for the Keyring app icon (served at /keyring-mark.png by
# the brand assets this image copies into /app/public) and change the product
# name shown in the header to "Keyring Docsign".
#
# IMPORTANT (AGPL §7(b)): this is HEADER BRANDING only. It does NOT touch the
# "Powered by DocuSeal" attribution, which lives in a separate partial
# (shared/_powered_by.html.erb) and uses Docuseal.product_name (= "DocuSeal").
# That notice stays exactly as upstream ships it; a guard below asserts it.
#
# Fails the build if the upstream header markup changed (so a version bump can't
# silently leave the DocuSeal header in place).

EDITS = {
  '/app/app/views/submit_form/_docuseal_logo.html.erb' => [
    ["<%= render 'shared/logo', class: 'w-9 h-9 md:w-12 md:h-12' %>",
     %(<img src="/keyring-mark.png" alt="Keyring Docsign" class="w-9 h-9 md:w-12 md:h-12 rounded-md" />)],
    ['<span><%= Docuseal.product_name %></span>',
     '<span>Keyring Docsign</span>'],
  ],
  '/app/app/views/start_form/_docuseal_logo.html.erb' => [
    ["<%= render 'shared/logo', width: '50px', height: '50px' %>",
     %(<img src="/keyring-mark.png" alt="Keyring Docsign" width="50" height="50" class="rounded-lg" />)],
    ['<h1 class="text-5xl font-bold text-center">DocuSeal</h1>',
     '<h1 class="text-5xl font-bold text-center">Keyring Docsign</h1>'],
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

warn 'patch-header-logo: OK — header rebranded to Keyring Docsign (attribution intact)'
