#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: rebrand the page <title> + SEO/OpenGraph metadata to Keyring
# Docsign. These are page-title / meta strings, not the "Powered by DocuSeal"
# attribution — and they are hardcoded "DocuSeal" string LITERALS, NOT
# Docuseal.product_name, so this leaves the §7(b) attribution (which uses
# product_name in shared/_powered_by) fully intact. Fails the build if any target
# literal is gone.

def patch_file(path, subs)
  abort "patch-meta: #{path} missing" unless File.exist?(path)
  src = File.read(path)
  subs.each do |old, neu|
    next if src.include?(neu) # idempotent
    abort "patch-meta: ERROR literal not found in #{path}: #{old[0, 48]}..." unless src.include?(old)
    src = src.gsub(old, neu) # literal (string args) replacement of all occurrences
  end
  File.write(path, src)
end

# 1) signer-facing page titles: "<name> | DocuSeal" -> "<name> | Keyring Docsign"
%w[
  /app/app/views/submit_form/show.html.erb
  /app/app/views/submit_form/email_2fa.html.erb
  /app/app/views/start_form/show.html.erb
  /app/app/views/start_form/private.html.erb
  /app/app/views/start_form/email_verification.html.erb
].each { |f| patch_file(f, [['| DocuSeal")', '| Keyring Docsign")']]) }

# 2) title fallback (used in both the <title> tag and the meta partial)
FALLBACK = ["(signed_in? ? 'DocuSeal' : 'DocuSeal | Open Source Document Signing')",
            "(signed_in? ? 'Keyring Docsign' : 'Keyring Docsign | Secure Document Signing')"]
patch_file('/app/app/views/layouts/_head_tags.html.erb', [FALLBACK])

# 3) meta partial: title fallback + og:site_name + description
patch_file('/app/app/views/shared/_meta.html.erb', [
             FALLBACK,
             ['<meta property="og:site_name" content="DocuSeal">',
              '<meta property="og:site_name" content="Keyring Docsign">'],
             ["'Open source, self-hosted tool to streamline document filling and signing. " \
              "Create custom PDF forms to complete and sign with an easy to use online tool.'",
              "'Keyring Docsign — secure document filling and signing.'"],
           ])

# Guard: the §7(b) attribution partial still relies on Docuseal.product_name.
abort 'patch-meta: attribution partial unexpectedly altered' \
  unless File.read('/app/app/views/shared/_powered_by.html.erb').include?('Docuseal.product_name')

warn 'patch-meta: OK — titles + meta rebranded to Keyring Docsign (attribution intact)'
