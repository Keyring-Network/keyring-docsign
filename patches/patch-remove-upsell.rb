#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH (de-upsell): strip DocuSeal's commercial upsell / console chrome
# from the self-hosted admin UI so operators never see links to docuseal.com
# sign-up, console.docuseal.com, DocuSeal Pro, or DocuSeal's own GitHub repo —
# none of which exist for, or apply to, an unmodified self-host. Each removal
# targets the SMALLEST enclosing element (the <li>, <a>, <tr>, or section block)
# around an exact upstream literal.
#
# IDEMPOTENT: every removal is skipped if its anchor literal is already gone
# (re-running, or running after an upstream that already dropped one, is a no-op).
# RESILIENT to optional items: each of the 7 is removed only if present; we count
# how many we removed and ABORT only if ZERO were found (upstream restructured the
# views — fail loud, never silently ship the wrong UI). But if a TARGET FILE is
# missing entirely, abort immediately (the view moved/renamed — also loud).
#
# AGPL invariants (asserted at the end): this patch touches NEITHER
#   * Docuseal.product_name / the §7(b) "Powered by DocuSeal" notice, NOR
#   * our §13 "Source code" link to github.com/Keyring-Network/keyring-docsign,
# both of which live in shared/_powered_by.html.erb. It removes ONLY DocuSeal's
# OWN repo link (github.com/docusealco/docuseal) in _github_button.html.erb.

VIEWS = '/app/app/views'

# Each target: a file, the exact block to delete, and a label. Order = the 7
# items in the workstream brief. `block` is matched verbatim (String#include?).
TARGETS = [
  # 1) "Plans" + "Pro" badge nav item in settings (sign_up?redir=...on_premises).
  #    The <% if %> wraps ONLY this <li>, so we drop the whole conditional block
  #    (removing just the <li> would leave a dead empty <% if %><% end %>).
  {
    label: 'settings "Plans"/Pro upsell nav item',
    file: "#{VIEWS}/shared/_settings_nav.html.erb",
    block: <<~ERB.chomp,
      <% if !Docuseal.demo? && can?(:manage, EncryptedConfig) && (current_user != true_user || !current_account.linked_account_account) %>
              <li>
                <%= content_for(:pro_link) || link_to(Docuseal.multitenant? ? console_redirect_index_path(redir: "\#{Docuseal::CONSOLE_URL}/plans") : "\#{Docuseal::CLOUD_URL}/sign_up?\#{{ redir: "\#{Docuseal::CONSOLE_URL}/on_premises" }.to_query}", class: 'text-base hover:bg-base-300', data: { turbo: false }) do %>
                  <%= t('plans') %>
                  <span class="badge badge-warning"><%= t('pro') %></span>
                <% end %>
              </li>
            <% end %>
    ERB
  },

  # 2) "Console" nav item in settings (href ...CONSOLE_URL/on_premises). Its
  #    wrapping <% if %> also holds embedding/SSO/MCP items, so remove ONLY the
  #    <li> (the smallest enclosing element). The <% if Docuseal.multitenant? %>
  #    inside is dead on a self-host (API branch) — gone with the li either way.
  {
    label: 'settings "Console" nav item',
    file: "#{VIEWS}/shared/_settings_nav.html.erb",
    block: <<~ERB.chomp,
      <li>
                <%= link_to Docuseal.multitenant? ? console_redirect_index_path(redir: "\#{Docuseal::CONSOLE_URL}\#{'/test' if current_account.testing?}/api") : "\#{Docuseal::CONSOLE_URL}/on_premises", class: 'text-base hover:bg-base-300', data: { turbo: false } do %>
                  <% if Docuseal.multitenant? %> API <% else %> <%= t('console') %> <% end %>
                <% end %>
              </li>
    ERB
  },

  # 3) DocuSeal's OWN github link (github.com/docusealco/docuseal) — the entire
  #    _github_button.html.erb partial is just that <a>. Truthfully ours appears
  #    only in demo mode, but we strip the chrome regardless. NOT our §13 link.
  {
    label: 'DocuSeal github "Star on GitHub" button',
    file: "#{VIEWS}/shared/_github_button.html.erb",
    anchor: 'https://github.com/docusealco/docuseal',
    block: :whole_file_blank,
  },

  # 4) "Company Logo" subsection on Personalization (header + the locked
  #    "Unlock with DocuSeal Pro / Display your company name and logo..." form).
  #    Remove the header <p> and its render in show.html.erb so nothing dangles.
  {
    label: 'Personalization "Company Logo" subsection',
    file: "#{VIEWS}/personalization_settings/show.html.erb",
    block: <<~ERB.chomp,
      <p class="text-4xl font-bold mb-4 mt-8">
            <%= t('company_logo') %>
          </p>
          <%= render 'logo_form' %>
    ERB
  },

  # 5) "DocuSeal Trusted Signature" locked row (docuseal_aatl / "Unlock with
  #    DocuSeal Pro") — remove the whole <tr>.
  {
    label: 'esign_settings "DocuSeal Trusted Signature" row',
    file: "#{VIEWS}/esign_settings/_default_signature_row.html.erb",
    block: :whole_file_blank,
    anchor: "t('docuseal_trusted_signature')",
  },

  # 6) Navbar account-menu "Console" item (terminal icon, console_redirect /
  #    CONSOLE_URL, t('console')) — remove the whole <li> conditional block.
  {
    label: 'navbar "Console" account-menu item',
    file: "#{VIEWS}/shared/_navbar.html.erb",
    block: <<~ERB.chomp,
      <% if !Docuseal.demo? && can?(:manage, EncryptedConfig) %>
                  <li>
                    <%= link_to Docuseal.multitenant? ? console_redirect_index_path : Docuseal::CONSOLE_URL, data: { prefetch: false }, class: 'flex items-center' do %>
                      <%= svg_icon('terminal', class: 'w-5 h-5 flex-shrink-0 stroke-2') %>
                      <%= t('console') %>
                    <% end %>
                  </li>
                <% end %>
    ERB
  },

  # 7) Navbar "Upgrade" button (btn btn-warning, sign_up?redir=...on_premises) —
  #    remove the link_to ... <% end %> plus its trailing separator span.
  {
    label: 'navbar "Upgrade" button',
    file: "#{VIEWS}/shared/_navbar_buttons.html.erb",
    block: <<~ERB.chomp,
      <%= link_to "\#{Docuseal::CLOUD_URL}/sign_up?\#{{ redir: "\#{Docuseal::CONSOLE_URL}/on_premises" }.to_query}", class: 'hidden md:inline-flex btn btn-warning btn-sm', data: { prefetch: false } do %>
          <%= t('upgrade') %>
        <% end %>
        <span class="hidden md:inline-flex h-3 border-r border-base-content"></span>
    ERB
  },

  # 8) The "Give a star on GitHub" widget (the 17k-stars badge shown in the nav on
  #    settings pages) — the whole partial is just that <a>; blank it so any render
  #    call still resolves to nothing.
  {
    label: 'nav "Give a star on GitHub" widget',
    file: "#{VIEWS}/shared/_github.html.erb",
    block: :whole_file_blank,
    anchor: 'Give a star on GitHub',
  },
].freeze

# Idempotency sentinel: a no-op ERB comment we stamp into _settings_nav (always a
# target, always present) once removals succeed. On re-run we detect it and exit
# 0 immediately — so re-running after a fully-applied pass is a clean no-op rather
# than tripping the "zero anchors found" upstream-changed guard below.
SENTINEL = '<%# atrium:upsell-removed %>'
SENTINEL_FILE = "#{VIEWS}/shared/_settings_nav.html.erb"

# First, fail loud if ANY target file is missing entirely (view moved/renamed) —
# this check runs even on a re-run, before the sentinel short-circuit.
TARGETS.each do |t|
  abort "patch-remove-upsell: ERROR target file missing: #{t[:file]}" unless File.exist?(t[:file])
end

# Already fully applied? Clean no-op.
if File.exist?(SENTINEL_FILE) && File.read(SENTINEL_FILE).include?(SENTINEL)
  warn 'patch-remove-upsell: already applied (sentinel present) — skipping'
  exit 0
end

removed = []

TARGETS.each do |t|
  file = t[:file]
  src = File.read(file)
  anchor = t[:anchor] || t[:block]

  # Idempotent: nothing to do if the upstream literal is already gone.
  next unless src.is_a?(String) && src.include?(anchor)

  if t[:block] == :whole_file_blank
    # The whole partial is the element to remove; blank it (an empty partial
    # renders nothing). Keeps the file present so `render` calls don't 500.
    File.write(file, "")
  else
    abort "patch-remove-upsell: ERROR block for '#{t[:label]}' not matched verbatim in #{file}" \
      unless src.include?(t[:block])
    src = src.sub(t[:block], '')
    File.write(file, src)
  end

  removed << t[:label]
end

# 8) SMS settings nav item (submitter_invitation_sms). Removed via an
#    indentation-agnostic regex (the whole <% if %>...<% end %> block — it has no
#    nested erb-if, so the first <% end %> closes it). SMS is a paid/Twilio feature
#    with no place in this self-host.
sms_nav = "#{VIEWS}/shared/_settings_nav.html.erb"
sms_src = File.read(sms_nav)
sms_re = %r{\n[ \t]*<% if can\?\(:read, EncryptedConfig\.new\(key: 'submitter_invitation_sms'.*?<% end %>}m
if sms_src =~ sms_re
  File.write(sms_nav, sms_src.sub(sms_re, ''))
  removed << 'settings "SMS" nav item'
end

# Abort only if the views changed so much that NONE of the targets were found (and
# the sentinel short-circuit above already ruled out the "already applied" case).
abort 'patch-remove-upsell: ERROR no upsell anchors found (views restructured?)' \
  if removed.empty?

# Stamp the idempotency sentinel into the settings-nav file (renders nothing).
nav = File.read(SENTINEL_FILE)
File.write(SENTINEL_FILE, "#{SENTINEL}\n#{nav}") unless nav.include?(SENTINEL)

# --- AGPL invariants ---------------------------------------------------------
pb = "#{VIEWS}/shared/_powered_by.html.erb"
abort "patch-remove-upsell: §7(b) partial missing: #{pb}" unless File.exist?(pb)
powered_by = File.read(pb)
abort 'patch-remove-upsell: §7(b) "Powered by" attribution unexpectedly altered' \
  unless powered_by.include?('Docuseal.product_name') && powered_by.include?("t('powered_by')")
abort 'patch-remove-upsell: §13 keyring-docsign source link unexpectedly altered' \
  unless powered_by.include?('github.com/Keyring-Network/keyring-docsign')

warn "patch-remove-upsell: OK — removed #{removed.size} item(s): #{removed.join('; ')}"
