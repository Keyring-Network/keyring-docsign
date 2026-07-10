# `@atrium/docuseal` — self-hosted DocuSeal deploy

> **Naming.** **esign** = the e-signature capability in code (`packages/esign`,
> `apps/esign`, `ESIGN_*`, `/api/esign/webhook`); **DocuSeal** = the upstream engine;
> **Docsign** = the customer-facing brand of our deployed instance
> (`docsign.keyring.network`).
>
> **TODO:** collapse `esign` → `docsign` to drop the split. Mechanical for the
> package/dirs/tooling/docs, but three pieces are external contracts that need a
> coordinated, migrated change: the `/api/esign/webhook` route, the `ESIGN_*` env
> vars, and the `"esign"` DB item-type enum value.

This is **not** a Node app. It is the deploy configuration for a self-hosted
[DocuSeal](https://www.docuseal.com/) instance that Atrium uses for
e-signatures. The fork is in the repo [keyring-docsign](https://github.com/Keyring-Network/keyring-docsign/). It lives under `apps/*` only because that is the workspace glob;
the `package.json` is a minimal `private` stub with **no scripts and no deps**,
so pnpm and Turborepo have nothing to install, lint, typecheck, or build here.

DocuSeal runs as its own service (Railway). Atrium talks to it two ways:

- **Outbound:** admins create/send signing requests in DocuSeal.
- **Inbound:** DocuSeal POSTs lifecycle webhooks to atrium's
  `/api/esign/webhook`, which atrium authenticates with `ESIGN_WEBHOOK_SECRET`.
  DocuSeal does not HMAC-sign its payloads; instead it sends the secret as a
  **custom header** (`X-Atrium-Webhook-Secret`) that atrium compares
  constant-time. An HMAC-SHA256 body signature is also accepted as a fallback —
  see `packages/esign`.

## What we add on top of DocuSeal (office-document upload)

Upstream DocuSeal's template builder only accepts **images and PDFs**. We need
admins to upload **`.docx` / `.doc` / `.xlsx` / `.xls` / `.odt` / `.rtf`** too, so
this image is a **modified build** that converts those to PDF with headless
LibreOffice and then feeds them into DocuSeal's normal PDF ingest. The overlay is
deliberately minimal — see [`Dockerfile`](./Dockerfile) and
[`patches/`](./patches):

1. **`Dockerfile`** — `FROM docuseal/docuseal:3.1.0`, installs
   `libreoffice-writer` + `libreoffice-calc` + `ttf-dejavu` via `apk`, then
   overlays the patches below. It adds **no** `USER`/`ENTRYPOINT`/`CMD`/
   `EXPOSE`, so the image boots byte-for-byte like upstream.
2. **`patches/create_attachments.rb`** — replaces
   `/app/lib/templates/create_attachments.rb`. In `handle_file_types` it adds an
   office-document branch (matched by MIME type **or** filename extension) that
   shells out to `soffice --headless --convert-to pdf` and then reuses the
   existing PDF path. Conversion forces a writable `HOME` and a per-invocation
   LibreOffice profile into a fresh temp dir, so it works whether the process runs
   as root or as the non-root `docuseal` (uid 2000) user. Every existing path
   (image / PDF / zip / json) is untouched.
3. **`patches/patch-bundle.rb`** — at build time, edits the compiled Webpack
   bundle (`/app/public/packs/js/application-*.js`) so the file picker `accept`
   list and the drag-drop MIME guard allow the office types/extensions. It uses
   the Ruby that already ships in the image (busybox `sed` mishandles the single
   ~527 KB minified line) and **fails the build** if the upstream string literals
   it targets ever change, so a version bump can't silently ship an unpatched UI.
4. **`patches/add-source-link.rb`** — injects the AGPL §13 "Source code" link
   into the attribution partial (see the compliance section below).
5. **`brand/` + `patches/patch-header-logo.rb`** — rebrand the signer-facing
   pages to **Keyring Docsign**: `brand/` holds the Keyring app icon
   (`keyring-mark.png`) + the full favicon set, copied over `/app/public` (so the
   tab icon and on-page header are Keyring); the patch rewrites the two header
   partials (`submit_form` + `start_form`) to that icon and the name "Keyring
   Docsign". **Header branding only** — it does not touch `Docuseal.product_name`
   or the "Powered by DocuSeal" attribution, and fails the build if the upstream
   header markup changes.
6. **"Executed Date" system field** (`patches/patch-executed-date.rb` +
   `executed_date_binding.rb`/`patch-executed-date-binding.rb` +
   `executed_date_stamp.rb`/`patch-executed-date-stamp.rb`) — a builder tile and
   API-provisionable field (`preferences.executed_date` marker) that is never
   presented to any signer: every template save self-heals it to a readonly,
   not-required `date` bound to the current last submitter, and the stamp is
   applied server-side at **full execution** — the latest `completed_at` across
   all parties, rendered exactly once in the final result layer (and the
   combined attachment), regardless of signing order.
7. **"Date Signed" self-heal** (`patches/date_signed_binding.rb` +
   `patch-date-signed-binding.rb`) — per-signer auto-stamped signing dates
   (the builder's "Date Signed" tile and Atrium's `date_signed` manifest/tag
   type, `preferences.date_signed` marker or the datenow `date` + `{{date}}`
   shape) keep their invariant on every template save: a readonly, not-required
   `date` with the `{{date}}` default, **bound to its own signer** (the binding
   is never re-pointed) — so a tampered or dropped `readonly` flag can never
   turn the auto-date back into an editable prompt. Upstream stamps the value
   at that signer's completion; executed-date fields are excluded (item 6 owns
   those).
8. **Text mirrors + letter-case** (`patches/text_mirror_fill.rb` +
   `patch-text-mirror-fill.rb`) — one signer-typed answer, stamped in several
   placements with per-placement formatting (Atrium's repeated-tag / manifest
   `mirror` provisioning). At a submitter's completion, editable fields marked
   `preferences.letter_case: "upper"` get their stored value upcased, and
   readonly fields marked `preferences.text_mirror` are filled with the final
   value of their same-name, same-signer editable text **primary** (then the
   mirror's own letter-case). Mirrors are readonly, so the form never prompts
   for them and direct value POSTs are rejected upstream; bold (`font_type`)
   and top-aligned wrapping (`valign`) render via untouched upstream stamping.
9. **Deployed-version badge** (`patches/patch-version-badge.rb` + a build-meta
   bake in the `Dockerfile`) — a small chip in the **admin** top navbar,
   immediately left of "Settings", showing the deployed git SHA (7 chars) with
   the full SHA + image build time (UTC) in its tooltip, so the operator can
   tell at a glance whether the latest deploy has gone through. Sources, in
   order: `RAILWAY_GIT_COMMIT_SHA` from the runtime env (Railway injects it for
   GitHub-triggered deploys — never set it yourself), else
   `/app/.atrium-build-meta` (baked at build time from the same variable, which
   Railway also exposes as a Docker build arg), else the literal `dev` (what a
   plain `docker build` with no args, e.g. the CI image check, renders).
   Admin layout only — signer-facing pages have no navbar. Display-only, ERB
   only; no JS bundle edit and no new CSS.

## AGPL-3.0 compliance — read before changing the image

DocuSeal is licensed **AGPL-3.0**, and **this image is now a "modified version"**
of it (we patch its source and assets — see above). That changes our obligations
versus the old unmodified passthrough:

- **§7(b) attribution is retained.** DocuSeal's "Powered by DocuSeal" notice / logo
  is **not** removed, shrunk, hidden, or relocated by any patch here, and must
  stay that way. Do not touch it.
- **§13 (network-use / remote interaction) is satisfied.** Because we modify
  DocuSeal **and** serve the modified version to users over a network, the AGPL
  requires that we offer **those users** the _corresponding source_ of this
  modified version. `patches/add-source-link.rb` injects a **"Source code" link**
  into the signer-facing attribution partial, pointing at the published
  corresponding source: **https://github.com/Keyring-Network/keyring-docsign**
  (a public mirror of this `apps/esign/` overlay at the deployed commit). Keep
  that repo public and in sync with whatever is deployed.
- We do **not** redistribute the DocuSeal image itself to third parties (we run it
  as a service), so the only AGPL trigger that bites is §13's source-offer-to-users.

> **Why this code lives in two places.** DocuSeal's licence says: if you modify it
> and run it as a service, you must publish your modified source where its users can
> get it. This repo is **private**, so it can't be that public source. So the same
> overlay also lives in the **public** `keyring-docsign` repo — we edit it here, and
> that public copy is what we're required to publish. Keep the two in sync.

> [!IMPORTANT]
> Keep the modification **minimal and legible** (LibreOffice + the two patches),
> and **never alter the DocuSeal attribution**. Any deeper fork (rebranding,
> removing attribution, gutting features) needs explicit legal **sign-off first**
> and may create heavier AGPL obligations. Bump the pinned tag deliberately and
> re-verify the bundle patch still applies (the build will fail loudly if it
> doesn't).

## How it's deployed (Railway)

The `keyring-docsign` Railway service builds **this directory from the monorepo** —
Railway is connected to `Keyring-Network/keyring-atrium` (branch `master`, **root
directory `apps/esign`**) and **redeploys automatically on push to `master`** when
these build inputs change. The public `keyring-docsign` repo is **not** the build
source; it is only the AGPL §13 published mirror (see the compliance section) and is
kept in sync by [`.github/workflows/esign-mirror-publish.yml`](../../.github/workflows/esign-mirror-publish.yml).

- **Builder:** Dockerfile (`railway.json` → `build.builder: "DOCKERFILE"`),
  which builds the modified image (pinned upstream tag + LibreOffice + the two
  patches). The build adds ~1.4 GB over upstream, almost all of it LibreOffice.
- **Healthcheck:** `GET /up` (DocuSeal's Rails health endpoint).
- **Restart policy:** `ON_FAILURE`, up to 10 retries.

Set the service env from [`.env.example`](./.env.example):

- `SECRET_KEY_BASE` — required; `openssl rand -hex 64`.
- `DATABASE_URL` — managed Postgres, **or** leave unset and mount a Railway
  **volume** covering the bundled SQLite db (prod mounts it at `/data`, which is
  where DocuSeal keeps its SQLite + uploaded files). Without a volume, data is wiped
  on every redeploy.
- `HOST` — the public URL of this instance (no trailing slash).
- `ESIGN_WEBHOOK_SECRET` — shared secret (see below); `openssl rand -base64 32`.

Bump the DocuSeal version by editing the pinned tag in the `Dockerfile`
deliberately (don't rely on `:latest`).

## How to create a template

1. Sign in to the DocuSeal admin UI at your `HOST`.
2. **Templates → New** → upload a PDF, an image, **or an office document**
   (`.docx`/`.doc`/`.xlsx`/`.xls`/`.odt`/`.rtf` — converted to PDF on upload by
   this image's LibreOffice; see "What we add" above).
3. Drag signature / date / text fields onto the document and assign them to a
   signer role.
4. Save. Send a submission by entering the signer's email; DocuSeal emails them a
   signing link and emits webhooks through the lifecycle.

## How to wire the webhook to atrium

1. Generate one shared secret: `openssl rand -base64 32`.
2. Set it as **`ESIGN_WEBHOOK_SECRET`** on the atrium app (Vercel) — atrium uses
   it to authenticate inbound webhooks. (DocuSeal itself does not need this env
   var; you paste the same value into its webhook header config below.)
3. In DocuSeal: **Settings → Webhooks** → add a webhook:
   - **URL:** `https://<your-atrium-host>/api/esign/webhook`
   - **Custom header:** add header **`X-Atrium-Webhook-Secret`** with the value
     set to the same `ESIGN_WEBHOOK_SECRET` string. Atrium compares it
     constant-time and returns 401 if it is missing or wrong.
   - **Events:** `form.viewed`, `form.completed`, `submission.completed`
     (atrium normalises these to `document_viewed` / `document_signed`; other
     events are ignored — see `packages/esign/src/webhook.ts`).
4. Use DocuSeal's "Send test webhook" (or complete a test submission) and
   confirm atrium accepts it (a missing/wrong header returns 401).
