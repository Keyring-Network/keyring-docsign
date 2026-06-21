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

# Patch the compiled JS bundle (file picker + drag-drop) at build time, using the
# Ruby that already ships with DocuSeal (busybox sed mishandles the single huge
# minified line). The script fails the build if the upstream string literals it
# targets are missing, so an upstream bump can never silently ship an unpatched UI.
COPY --chown=root:root patches/patch-bundle.rb /usr/local/bin/atrium-patch-bundle.rb
RUN ruby /usr/local/bin/atrium-patch-bundle.rb \
 && rm -f /usr/local/bin/atrium-patch-bundle.rb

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
COPY --chown=root:root patches/patch-header-logo.rb /usr/local/bin/atrium-patch-header-logo.rb
RUN ruby /usr/local/bin/atrium-patch-header-logo.rb \
 && rm -f /usr/local/bin/atrium-patch-header-logo.rb

# Rebrand the page <title> + SEO/OpenGraph meta to Keyring Docsign (hardcoded
# "DocuSeal" title literals only — NOT product_name, so the attribution is intact).
COPY --chown=root:root patches/patch-meta.rb /usr/local/bin/atrium-patch-meta.rb
RUN ruby /usr/local/bin/atrium-patch-meta.rb \
 && rm -f /usr/local/bin/atrium-patch-meta.rb

# Final user/entrypoint/cmd/port are intentionally inherited from the base image.
