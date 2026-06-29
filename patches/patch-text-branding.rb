#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH (surgical text rebrand): replace the user-visible "DocuSeal"
# mentions that actually render in our signer/admin flows with "Keyring Docsign",
# and rebrand the email footer. Deliberately NARROW — it does NOT rename the
# Pro/Console/MCP/Salesforce/CFR upsell strings (renaming those would advertise
# products that don't exist).
#
# IMPORTANT (AGPL §7(b)): the "Powered by DocuSeal" notice in
# shared/_powered_by.html.erb (t('powered_by') + Docuseal.product_name) is left
# fully intact — this patch never touches product_name or that partial, and a
# guard below asserts it. The email footer rebranded here is the SEPARATE
# shared/_email_attribution.html.erb ("Sent using ... free document signing"),
# not the §7(b) attribution.
#
# Fails the build if a target literal is gone.

I18N = '/app/config/locales/i18n.yml'
EMAIL_ATTR = '/app/app/views/shared/_email_attribution.html.erb'

# --- 1) visible English chrome strings ---------------------------------------
abort "patch-text-branding: #{I18N} missing" unless File.exist?(I18N)
yml = File.read(I18N)
LINE_SUBS = {
  'welcome_to_docuseal: Welcome to DocuSeal' => 'welcome_to_docuseal: Welcome to Keyring Docsign',
  'docuseal_support: DocuSeal Support' => 'docuseal_support: Keyring Docsign Support',
}.freeze
LINE_SUBS.each do |old, neu|
  next if yml.include?(neu)
  abort "patch-text-branding: ERROR i18n literal not found: #{old}" unless yml.include?(old)
  yml = yml.sub(old, neu)
end
File.write(I18N, yml)

# --- 2) email footer: "Sent using DocuSeal ..." -> Keyring (NOT the §7(b) notice)
abort "patch-text-branding: #{EMAIL_ATTR} missing" unless File.exist?(EMAIL_ATTR)
unless File.read(EMAIL_ATTR).include?('Keyring Docsign')
  abort 'patch-text-branding: ERROR email attribution partial changed upstream' \
    unless File.read(EMAIL_ATTR).include?('sent_using_product_name_free_document_signing_html')
  File.write(EMAIL_ATTR, <<~ERB)
    <p>
      ---
    </p>
    <p>
      Sent securely via Keyring Docsign.
    </p>
  ERB
end

# Guard: the §7(b) attribution must still render "Powered by" + product_name.
powered_by = File.read('/app/app/views/shared/_powered_by.html.erb')
abort 'patch-text-branding: §7(b) attribution unexpectedly altered' \
  unless powered_by.include?('Docuseal.product_name') && powered_by.include?("t('powered_by')")

warn 'patch-text-branding: OK — visible DocuSeal chrome + email footer rebranded (§7(b) intact)'
