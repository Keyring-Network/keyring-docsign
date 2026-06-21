# Keyring Docsign — corresponding source (AGPL-3.0 §13)

This repository is the **Corresponding Source** for the modified
[DocuSeal](https://github.com/docusealco/docuseal) instance that Keyring
self-hosts for e-signatures at:

- **https://docsign.keyring.network** (production)
- **https://docsign.dev.keyring.network** (development)

DocuSeal is licensed **AGPL-3.0**. Keyring runs a **modified** build of it, and
because that modified version is offered to users over a network, AGPL **§13**
requires us to offer those users the corresponding source of our version. This
repository is that offer, provided free of charge.

## What we changed

The upstream template builder only accepts PDFs and images. Our overlay lets it
also accept **office documents** (`.docx` / `.doc` / `.xlsx` / `.xls` / `.odt` /
`.rtf`), converting them to PDF with headless LibreOffice on upload and then
feeding them into DocuSeal's normal PDF ingest. Nothing else is changed.

- **Base image:** `docuseal/docuseal:3.1.0` — AGPL-3.0, upstream source at
  [docusealco/docuseal](https://github.com/docusealco/docuseal) tag `3.1.0`.
- **`Dockerfile`** — `FROM docuseal/docuseal:3.1.0`; installs LibreOffice +
  fonts, then applies the two patches below. Adds no `USER`/`ENTRYPOINT`/`CMD`,
  so the image boots identically to upstream.
- **`patches/create_attachments.rb`** — backend: adds an office-document branch
  to `handle_file_types` that shells out to `soffice --headless --convert-to pdf`
  and reuses the existing PDF path. Every other path is byte-identical to upstream.
- **`patches/patch-bundle.rb`** — build-time edit of the compiled webpack bundle
  so the file picker and drag-drop guard allow the office MIME types/extensions;
  it re-hashes the edited bundle and regenerates the gzip so the asset is served
  under a fresh, cache-correct URL.

## Reproducing the running image

```sh
docker build -t keyring-docsign .
```

This pulls the pinned upstream image and applies the overlay — byte-for-byte the
image Keyring runs. Configuration is supplied at runtime via environment
variables (see [`.env.example`](./.env.example)); nothing is baked in.

This repo mirrors the `apps/esign/` overlay of Keyring's private application repo
at the deployed commit (currently `b6ea00c`). It is kept in sync with whatever is
deployed.

## DocuSeal attribution is retained (AGPL §7(b))

Upstream DocuSeal carries a §7(b) additional term
([`LICENSE_ADDITIONAL_TERMS`](./LICENSE_ADDITIONAL_TERMS)) requiring its
attribution be preserved in interactive user interfaces. **None of our patches
remove, hide, shrink, or relocate the "Powered by DocuSeal" notice** — it is
preserved exactly as upstream ships it.

## License

[AGPL-3.0](./LICENSE), inherited from upstream DocuSeal, plus the upstream
[additional terms](./LICENSE_ADDITIONAL_TERMS).
