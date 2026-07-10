# Atrium self-hosted DocuSeal — a MODIFIED build of the official image.
#
# This is no longer a thin passthrough. We overlay two changes on top of the
# pinned upstream image so the template builder accepts office documents
# (.docx/.doc/.xlsx/.xls/.odt/.rtf) and converts them to PDF with headless
# LibreOffice before DocuSeal's normal PDF ingest:
#   1. apk: install LibreOffice (writer+calc) + DejaVu fonts (for `soffice`).
#   2. patches/create_attachments.rb  -> /app/lib/templates/create_attachments.rb
#      (adds a document branch that shells out to LibreOffice, then reuses the
#       existing PDF path).
#   3. patches/patch-bundle.rb edits the compiled JS bundle so the file picker +
#      drag-drop guard allow office MIME types/extensions.
#   4. patches/add-source-link.rb injects an AGPL §13 "Source code" link into the
#      signer-facing attribution partial (pointing at the published corresponding
#      source), without altering the "Powered by DocuSeal" notice.
#   5. brand/ + patches/patch-header-logo.rb rebrand the signer-facing pages to
#      Keyring Docsign (app icon, favicons, header logo + name) — header branding
#      only; the "Powered by DocuSeal" attribution is left intact.
#   6. brand/keyring-brand.css + brand-fonts/ + patches/patch-brand-css.rb apply the
#      Keyring color/type theme via a :root DaisyUI-variable override loaded after
#      each layout's pack — pure restyle, §7(b)/§13 attribution untouched.
#   7. patches/patch-field-icons.rb swaps the template/signing builder's field-type
#      picker icons (@tabler/icons-vue, compiled into the lazy packs/js chunks) for
#      Keyring brand glyphs, regenerating each edited chunk's .gz; markup/attribution
#      untouched.
#   8. patches/patch-executed-date.rb adds a distinct "Executed Date" field tile to
#      the builder — a SYSTEM field (readonly `date`, preferences.executed_date
#      marker) that is never a signing step and is stamped at FULL EXECUTION by
#      the server-side overlays (items 10-11). Markup/attribution untouched.
#   9. patches/api_templates_uploads_controller.rb + patch-api-template-upload.rb
#      reimplement POST /api/templates/pdf|docx (absent upstream — those paths 404
#      into a Pro-Edition upsell) against AGPL internals only, so Atrium can create
#      a template from NEW document bytes over the token API (then position fields
#      via the free PUT). Clean-room: no Pro code exists in this image.
#  10. patches/executed_date_binding.rb + patch-executed-date-binding.rb SELF-HEAL
#      executed-date fields (preferences.executed_date marker) on every template
#      save: force type date / readonly / not-required / '{{date}}' and re-point
#      to the CURRENT last submitter — tampered flags or signer add/reorder can
#      never turn the system field back into a signer-facing date picker.
#  11. patches/executed_date_stamp.rb + patch-executed-date-stamp.rb stamp
#      executed-date fields at FULL EXECUTION: '{{date}}' is not resolved at the
#      bound submitter's completion; the final completer's layer renders the
#      LATEST completed_at across all parties, submitter-agnostically, exactly
#      once (result PDFs + combined attachment), independent of signing order.
#  12. patches/date_signed_binding.rb + patch-date-signed-binding.rb SELF-HEAL
#      per-signer "Date Signed" fields (preferences.date_signed marker, or the
#      builder datenow shape: date + '{{date}}' default) on every template save:
#      force type date / readonly / not-required / '{{date}}' WITHOUT touching
#      the submitter binding, so the auto-stamped signing date can never become
#      an editable prompt. Executed-date fields are excluded (items 10-11).
#  13. patches/text_mirror_fill.rb + patch-text-mirror-fill.rb finalize
#      per-placement text formatting at a submitter's completion: editable
#      fields marked preferences.letter_case='upper' get their stored value
#      upcased, and readonly preferences.text_mirror fields are filled with
#      their same-name, same-submitter text primary's FINAL value (then their
#      own letter_case) — the signer types a value once and it stamps in every
#      placement, each with its own caps/bold/wrap formatting.
#  14. patches/patch-version-badge.rb + a build-meta bake add a deployed-version
#      badge (short git SHA; full SHA + image build time in the tooltip) to the
#      ADMIN navbar, left of "Settings" — ENV RAILWAY_GIT_COMMIT_SHA at runtime,
#      else the baked /app/.atrium-build-meta, else 'dev'. Admin layout only
#      (signer pages have no navbar); ERB only, display only.
#
# AGPL-3.0 (read apps/esign/README.md before changing this):
#   * Because we MODIFY DocuSeal and serve the modified version to users over a
#     network, this is a "modified version" and AGPL §13 applies — we must offer
#     those users the corresponding source. That offer is the "Source code" link
#     from step 4, pointing at github.com/Keyring-Network/keyring-docsign.
#   * The "Powered by DocuSeal" attribution (AGPL §7(b)) is RETAINED, untouched.
#     Do NOT remove, shrink, hide, or relocate it here or in any patch.
#
# The image must boot identically to upstream: we do NOT set USER/ENTRYPOINT/CMD/
# EXPOSE. The base image leaves USER unset, i.e. it runs as root (uid 0) and
# self-manages the `docuseal` uid 2000 at boot — including chowning the
# /data/docuseal volume, which REQUIRES starting as root. The build steps below
# therefore also run as root (the base's default for RUN/COPY); we deliberately
# add NO `USER` instruction so `docker inspect .Config.User` stays empty, exactly
# matching the base, and Railway boots identically. (Adding `USER docuseal` would
# break the boot-time volume chown — a known self-host failure mode.) The
# conversion code is written to work under ANY uid (it forces a writable HOME +
# LibreOffice profile), so it is correct whether DocuSeal runs as root or drops
# to docuseal.
#
# Pinned to a specific tag for reproducible deploys; bump deliberately.
FROM docuseal/docuseal:3.1.0

# LibreOffice (writer for .docx/.doc/.odt/.rtf, calc for .xlsx/.xls) + a font so
# converted PDFs render text. --no-cache keeps the layer lean; both office
# subpackages share libreoffice-core, so calc adds only one extra package.
RUN apk add --no-cache \
      libreoffice-writer \
      libreoffice-calc \
      ttf-dejavu

# Overlay the patched backend that converts office docs -> PDF. The file keeps
# the upstream ownership/perms of the path it replaces.
COPY --chown=root:root patches/create_attachments.rb /app/lib/templates/create_attachments.rb

# AGPL reimplementation of POST /api/templates/pdf|docx (absent upstream — the
# paths 404 into a Pro-Edition upsell). The new controller reuses the same
# internal seams as the web upload path (incl. the LibreOffice docx conversion
# overlaid above), so API and UI ingest are ONE code path; the routes patch
# asserts every seam at build time and aborts on upstream drift. Clean-room:
# no Pro code exists in this image. Published in the keyring-docsign mirror (§13).
COPY --chown=root:root patches/api_templates_uploads_controller.rb /app/app/controllers/api/templates_uploads_controller.rb
COPY --chown=root:root patches/patch-api-template-upload.rb /usr/local/bin/atrium-patch-api-template-upload.rb
RUN ruby /usr/local/bin/atrium-patch-api-template-upload.rb \
 && rm -f /usr/local/bin/atrium-patch-api-template-upload.rb

# Executed-date fields SELF-HEAL on every template save (before_save on the
# model — the choke point every save path crosses): type date / readonly /
# not-required / '{{date}}' are forced and the field re-points to the CURRENT
# last submitter, so a tampered flag can never resurface it as a signer prompt.
# Selector = the preferences.executed_date marker set by the builder tile and
# the API provisioner; per-signer "Date Signed" fields are never captured.
COPY --chown=root:root patches/executed_date_binding.rb /app/lib/templates/executed_date_binding.rb
COPY --chown=root:root patches/patch-executed-date-binding.rb /usr/local/bin/atrium-patch-executed-date-binding.rb
RUN ruby /usr/local/bin/atrium-patch-executed-date-binding.rb \
 && rm -f /usr/local/bin/atrium-patch-executed-date-binding.rb

# Executed-date fields stamp at FULL EXECUTION: skip upstream's '{{date}}'
# resolution at the bound submitter's completion and render the latest
# completed_at across all parties, submitter-agnostically, exactly once, in the
# final completer's result layer (and the combined attachment, which reuses the
# same fill) — correct regardless of signing order. Depends on the binding
# overlay above for the marker predicate, so it MUST run after that COPY.
COPY --chown=root:root patches/executed_date_stamp.rb /app/lib/submissions/executed_date_stamp.rb
COPY --chown=root:root patches/patch-executed-date-stamp.rb /usr/local/bin/atrium-patch-executed-date-stamp.rb
RUN ruby /usr/local/bin/atrium-patch-executed-date-stamp.rb \
 && rm -f /usr/local/bin/atrium-patch-executed-date-stamp.rb

# Per-signer "Date Signed" fields SELF-HEAL on every template save (a SECOND
# before_save on the model, registered right after the executed-date hook):
# fields carrying the preferences.date_signed marker (Atrium's API provisioner)
# OR the builder "Date Signed" (datenow) shape — type date with the '{{date}}'
# default — are forced back to type date / readonly / not-required / '{{date}}',
# so a lost readonly flag can never resurface the auto-stamped signing date as
# an editable prompt. The submitter binding is NOT touched (a signing date
# belongs to its own signer); executed-date-marked fields are excluded (the
# hooks above own those). Anchors on the executed-date hook line, so it MUST
# run after patch-executed-date-binding.
COPY --chown=root:root patches/date_signed_binding.rb /app/lib/templates/date_signed_binding.rb
COPY --chown=root:root patches/patch-date-signed-binding.rb /usr/local/bin/atrium-patch-date-signed-binding.rb
RUN ruby /usr/local/bin/atrium-patch-date-signed-binding.rb \
 && rm -f /usr/local/bin/atrium-patch-date-signed-binding.rb

# Per-placement text formatting: at a submitter's completion, upcase editable
# preferences.letter_case='upper' values and fill readonly
# preferences.text_mirror fields with their same-name, same-submitter text
# primary's FINAL value (then the mirror's own letter_case) — one signer-typed
# answer stamps in every placement, each with its own caps/bold/wrap. Hooks the
# END of SubmitValues' completed-values chain, so the same completion pass then
# renders the mirrors natively (font_type/valign untouched upstream stamping).
COPY --chown=root:root patches/text_mirror_fill.rb /app/lib/submitters/text_mirror_fill.rb
COPY --chown=root:root patches/patch-text-mirror-fill.rb /usr/local/bin/atrium-patch-text-mirror-fill.rb
RUN ruby /usr/local/bin/atrium-patch-text-mirror-fill.rb \
 && rm -f /usr/local/bin/atrium-patch-text-mirror-fill.rb

# Rebrand the flame logo COMPILED INTO the JS bundle (Vue template-builder header,
# etc.) to the Keyring icon glyph. MUST run before patch-bundle.rb so that the
# rehash + .gz regeneration + manifest repoint there also covers this edit (the
# browser is served the .gz, and the fresh hash busts the year-long asset cache).
# Fails the build if the upstream flame markup is gone.
COPY --chown=root:root patches/patch-bundle-logo.rb /usr/local/bin/atrium-patch-bundle-logo.rb
RUN ruby /usr/local/bin/atrium-patch-bundle-logo.rb \
 && rm -f /usr/local/bin/atrium-patch-bundle-logo.rb

# Fix the field-type ADD-GRID compiled into the JS bundle: surface the built-in
# "date signed" (datenow) field type and remove the locked SMS "Phone" upsell tile.
# Edits application-*.js, so it MUST run before patch-bundle.rb (whose rehash + .gz
# regen + manifest repoint then cover this edit and bust the year-long asset cache).
# Fails the build if the upstream Vue literals are gone.
COPY --chown=root:root patches/patch-field-types.rb /usr/local/bin/atrium-patch-field-types.rb
RUN ruby /usr/local/bin/atrium-patch-field-types.rb \
 && rm -f /usr/local/bin/atrium-patch-field-types.rb

# Add a distinct "Executed Date" field tile (readonly auto-date bound to the LAST
# signer = the executing party) to the builder grid. Edits application-*.js
# (fieldIcons/fieldNames + the addField/onDropfield add paths) and the dynamic
# editor chunk (buildNewField), so — like patch-field-types — it MUST run before
# patch-bundle.rb, whose rehash + .gz regen + manifest repoint cover the edit and
# bust the year-long asset cache. Fails the build if the upstream Vue literals move.
COPY --chown=root:root patches/patch-executed-date.rb /usr/local/bin/atrium-patch-executed-date.rb
RUN ruby /usr/local/bin/atrium-patch-executed-date.rb \
 && rm -f /usr/local/bin/atrium-patch-executed-date.rb

# Patch the compiled JS bundle (file picker + drag-drop) at build time, using the
# Ruby that already ships with DocuSeal (busybox sed mishandles the single huge
# minified line). The script fails the build if the upstream string literals it
# targets are missing, so an upstream bump can never silently ship an unpatched UI.
COPY --chown=root:root patches/patch-bundle.rb /usr/local/bin/atrium-patch-bundle.rb
RUN ruby /usr/local/bin/atrium-patch-bundle.rb \
 && rm -f /usr/local/bin/atrium-patch-bundle.rb

# Swap the field-type picker icons (@tabler/icons-vue, compiled into the lazy
# packs/js/<id>-<hash>.js chunks) for Keyring brand glyphs, regenerating each
# edited chunk's gzip sibling. Self-contained (embeds the glyph paths); fails the
# build if any upstream tabler icon anchor is gone. Touches no markup/attribution.
COPY --chown=root:root patches/patch-field-icons.rb /usr/local/bin/atrium-patch-field-icons.rb
RUN ruby /usr/local/bin/atrium-patch-field-icons.rb \
 && rm -f /usr/local/bin/atrium-patch-field-icons.rb

# AGPL §13: inject the "Source code" link into the signer-facing attribution
# (separate from, and not altering, the upstream "Powered by DocuSeal" notice).
# Fails the build if the upstream attribution literal is gone.
COPY --chown=root:root patches/add-source-link.rb /usr/local/bin/atrium-add-source-link.rb
RUN ruby /usr/local/bin/atrium-add-source-link.rb \
 && rm -f /usr/local/bin/atrium-add-source-link.rb

# Rebrand to Keyring Docsign (signer-facing only): overlay the Keyring app icon +
# favicons into the served public dir (overwriting upstream's same-named files and
# adding /keyring-mark.png), then rewrite the page HEADER logo + name. This does
# NOT touch the "Powered by DocuSeal" attribution (§7(b)); the patch asserts it.
COPY --chown=root:root brand/ /app/public/
# Ensure correct perms: DocuSeal drops to the non-root `docuseal` user at runtime,
# so brand files must be world-readable (a 600-mode file 404s) and the asset dirs
# must stay traversable (0755). The `keyring-*.*` glob deliberately matches only the
# top-level brand FILES (all have extensions) — not the keyring-examples/ and
# keyring-guides/ DIRS, which the find below handles (a 0644 dir would 404 its files).
RUN chmod 0644 /app/public/keyring-*.* /app/public/favicon* /app/public/apple-* /app/public/logo.svg \
 && find /app/public/brand-fonts /app/public/keyring-examples /app/public/keyring-guides -type d -exec chmod 0755 {} + \
 && find /app/public/brand-fonts /app/public/keyring-examples /app/public/keyring-guides -type f -exec chmod 0644 {} +
COPY --chown=root:root patches/patch-header-logo.rb /usr/local/bin/atrium-patch-header-logo.rb
RUN ruby /usr/local/bin/atrium-patch-header-logo.rb \
 && rm -f /usr/local/bin/atrium-patch-header-logo.rb

# Rebrand the page <title> + SEO/OpenGraph meta to Keyring Docsign (hardcoded
# "DocuSeal" title literals only — NOT product_name, so the attribution is intact).
COPY --chown=root:root patches/patch-meta.rb /usr/local/bin/atrium-patch-meta.rb
RUN ruby /usr/local/bin/atrium-patch-meta.rb \
 && rm -f /usr/local/bin/atrium-patch-meta.rb

# Rebrand the ADMIN-facing logo: swap the DocuSeal flame mark in the shared logo
# partial (navbar, template builder, submissions, QR, landing) for the Keyring app
# icon, and the navbar wordmark "DocuSeal" -> "Keyring". Does NOT touch the
# "Powered by DocuSeal" attribution; the patch asserts it.
COPY --chown=root:root patches/patch-admin-logo.rb /usr/local/bin/atrium-patch-admin-logo.rb
RUN ruby /usr/local/bin/atrium-patch-admin-logo.rb \
 && rm -f /usr/local/bin/atrium-patch-admin-logo.rb

# Load the Keyring brand override stylesheet after each layout's Shakapacker pack
# so the :root DaisyUI-variable overrides win the cascade. Pure CSS restyle: no
# bundle/manifest edit, no markup change; the §7(b) "Powered by DocuSeal" notice
# and the §13 source link stay intact (the patch re-asserts the attribution).
# Fails the build if the upstream stylesheet_pack_tag anchor is gone.
COPY --chown=root:root patches/patch-brand-css.rb /usr/local/bin/atrium-patch-brand-css.rb
RUN ruby /usr/local/bin/atrium-patch-brand-css.rb \
 && rm -f /usr/local/bin/atrium-patch-brand-css.rb

# Surgical text rebrand: visible "DocuSeal" chrome (welcome/support) -> "Keyring
# Docsign" and the email footer (shared/_email_attribution) -> Keyring. Does NOT
# rename Pro/Console/MCP upsell strings, and leaves the §7(b) "Powered by
# DocuSeal" notice intact; the patch asserts both.
COPY --chown=root:root patches/patch-text-branding.rb /usr/local/bin/atrium-patch-text-branding.rb
RUN ruby /usr/local/bin/atrium-patch-text-branding.rb \
 && rm -f /usr/local/bin/atrium-patch-text-branding.rb

# Align submission status-badge colours with the DS: remap the "opened" status off
# amber (badge-warning) to blue (badge-info), since amber is the rationed accent and
# not a status colour. Fails the build if the upstream mapping literal is gone.
COPY --chown=root:root patches/patch-status-badges.rb /usr/local/bin/atrium-patch-status-badges.rb
RUN ruby /usr/local/bin/atrium-patch-status-badges.rb \
 && rm -f /usr/local/bin/atrium-patch-status-badges.rb

# Rewire the SAML SSO settings placeholder from a "Unlock with DocuSeal Pro" upsell
# to a Keyring "not implemented, talk to the Platform Lead" notice. Fails the build
# if the upstream placeholder is gone.
COPY --chown=root:root patches/patch-sso-notice.rb /usr/local/bin/atrium-patch-sso-notice.rb
RUN ruby /usr/local/bin/atrium-patch-sso-notice.rb \
 && rm -f /usr/local/bin/atrium-patch-sso-notice.rb

# Self-host the API reference: repoint "Open full API reference" from
# docuseal.com/docs/api to /keyring-api-reference.html (a Keyring-branded Redoc page
# rendering the vendored brand/keyring-openapi.yml via brand/keyring-redoc.standalone.js,
# both served from /app/public). Fails the build if the upstream link literal is gone.
COPY --chown=root:root patches/patch-api-reference.rb /usr/local/bin/atrium-patch-api-reference.rb
RUN ruby /usr/local/bin/atrium-patch-api-reference.rb \
 && rm -f /usr/local/bin/atrium-patch-api-reference.rb

# Swap the remaining off-brand inline-SVG Tabler icons (rendered as ERB partials in
# app/views/icons/_*.html.erb) for Keyring brand glyphs: the markdown/email-template
# editor toolbar (bold/italic/underline/link/undo/redo) and the "Sign Yourself"
# button pen icon. ERB-only (no .gz regen); fails the build if an anchor is gone.
COPY --chown=root:root patches/patch-editor-icons.rb /usr/local/bin/atrium-patch-editor-icons.rb
RUN ruby /usr/local/bin/atrium-patch-editor-icons.rb \
 && rm -f /usr/local/bin/atrium-patch-editor-icons.rb

# De-upsell: strip DocuSeal's commercial chrome from the self-hosted admin UI — the
# settings Plans/Pro + Console nav items, DocuSeal's own GitHub button, the
# Personalization "Company Logo" Pro upsell, the "DocuSeal Trusted Signature" locked
# row, and the navbar Console item + Upgrade button. Idempotent; fails the build if a
# target view is missing or all anchors vanished. Does NOT touch product_name, the
# §7(b) "Powered by DocuSeal" notice, or our §13 keyring-docsign source link.
COPY --chown=root:root patches/patch-remove-upsell.rb /usr/local/bin/atrium-patch-remove-upsell.rb
RUN ruby /usr/local/bin/atrium-patch-remove-upsell.rb \
 && rm -f /usr/local/bin/atrium-patch-remove-upsell.rb

# Deployed-version badge in the ADMIN navbar, left of "Settings": short git SHA,
# with the full SHA + image build time (UTC) in the tooltip, so the operator can
# tell at a glance whether the latest deploy has gone through. Reads
# ENV RAILWAY_GIT_COMMIT_SHA at runtime first (Railway injects it for
# GitHub-triggered deploys), then the build meta baked below, then 'dev'.
# ERB-only (no bundle/.gz edit); admin layout only — signer-facing pages have no
# navbar. Fails the build if the upstream Settings-link anchor is gone.
COPY --chown=root:root patches/patch-version-badge.rb /usr/local/bin/atrium-patch-version-badge.rb
RUN ruby /usr/local/bin/atrium-patch-version-badge.rb \
 && rm -f /usr/local/bin/atrium-patch-version-badge.rb

# Bake the build metadata the badge falls back on when the runtime env is absent
# (e.g. a Railway-built image run elsewhere). Railway exposes its RAILWAY_* vars
# as Docker build args; builds that pass none (the esign-image.yml CI check,
# plain local `docker build`) bake 'dev' and the badge renders that. World-
# readable: DocuSeal may drop to the non-root docuseal user at runtime. LAST
# RUN step on purpose — the ARG changes on every deploy and must not invalidate
# the patch layers above.
ARG RAILWAY_GIT_COMMIT_SHA
RUN printf 'ATRIUM_GIT_SHA=%s\nATRIUM_BUILT_AT=%s\n' \
      "${RAILWAY_GIT_COMMIT_SHA:-dev}" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      > /app/.atrium-build-meta \
 && chmod 0644 /app/.atrium-build-meta

# Final user/entrypoint/cmd/port are intentionally inherited from the base image.
