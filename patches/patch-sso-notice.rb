#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: the SAML SSO settings page shipped a "Unlock with DocuSeal Pro"
# upsell (linking to docuseal.com sign-up). SSO is not implemented in this
# deployment, so replace the placeholder with a clear Keyring notice that directs
# operators to the Platform Lead, with no docuseal.com link.
#
# Idempotent; aborts the build if the upstream placeholder is gone.

FILE = '/app/app/views/sso_settings/_placeholder.html.erb'
abort "patch-sso-notice: #{FILE} missing" unless File.exist?(FILE)

NOTICE = <<~ERB
  <div class="alert">
    <%= svg_icon('info_circle', class: 'w-6 h-6') %>
    <div>
      <p>SAML SSO is not implemented in this deployment yet. To enable single sign-on, talk to the Platform Lead.</p>
    </div>
  </div>
ERB

src = File.read(FILE)
if src.include?('Platform Lead')
  warn 'patch-sso-notice: already applied — skipping'
else
  abort 'patch-sso-notice: ERROR upstream SSO placeholder marker gone (view changed?)' \
    unless src.include?('unlock_with_docuseal_pro') || src.include?('single_sign_on_with_saml_2_0')
  File.write(FILE, NOTICE)
  warn 'patch-sso-notice: OK — SSO placeholder rewired to "not implemented / talk to Platform Lead"'
end
