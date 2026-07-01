#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: load the Keyring brand override stylesheet AFTER each layout's
# Shakapacker pack so its :root DaisyUI-variable overrides win the cascade and
# recolor DocuSeal to the Keyring brand (cream/ink/amber/blue, flat, brand fonts).
#
# Pure overlay: adds one same-origin <link> per layout; touches NO compiled pack,
# product_name, PRODUCT_URL, the §7(b) "Powered by DocuSeal" notice, or the §13
# "Source code" link. Idempotent. FAILS THE BUILD if the upstream pack anchor is
# gone (an upstream bump can't silently ship an unstyled UI) and re-asserts both
# AGPL attribution invariants.

LINK = %(<link rel="stylesheet" href="/keyring-brand.css?v=10" media="all">).freeze

# Each layout emits its own pack; inject our <link> right after it.
# NOTE: anchor literals are the UPSTREAM 3.1.0 forms; if a bump changes them the
# abort below catches it — re-read the layout and update the anchor.
TARGETS = {
  '/app/app/views/layouts/application.html.erb' =>
    "<%= stylesheet_pack_tag 'application', media: 'all' %>",
  '/app/app/views/layouts/form.html.erb' =>
    "<%= stylesheet_pack_tag 'form', media: 'all' %>",
  '/app/app/views/layouts/plain.html.erb' =>
    "<%= stylesheet_pack_tag 'application', media: 'all' %>",
}.freeze

TARGETS.each do |path, anchor|
  abort "patch-brand-css: #{path} missing" unless File.exist?(path)
  src = File.read(path)
  next if src.include?(LINK) # idempotent
  abort "patch-brand-css: ERROR pack anchor not found in #{path}: #{anchor}" \
    unless src.include?(anchor)
  src = src.sub(anchor, "#{anchor}\n    #{LINK}")
  File.write(path, src)
end

# Guard: the §7(b) attribution partial must still render the upstream notice.
# Verified literals (see add-source-link.rb / patch-meta.rb): it contains BOTH
# Docuseal.product_name AND t('powered_by').
powered_by = File.read('/app/app/views/shared/_powered_by.html.erb')
abort 'patch-brand-css: §7(b) attribution unexpectedly altered' \
  unless powered_by.include?('Docuseal.product_name') && powered_by.include?("t('powered_by')")

warn 'patch-brand-css: OK — Keyring brand stylesheet linked after packs (§7(b) intact)'
