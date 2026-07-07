#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: route POST /api/templates/pdf|docx to the AGPL reimplementation
# (Api::TemplatesUploadsController, overlaid by the Dockerfile COPY before this
# runs). Upstream ships NO route for these paths — they 404 into
# ErrorsController's "available in Pro Edition" message — so adding real routes
# makes that gate unreachable for exactly these two paths and cannot conflict
# with any existing route (the api templates block defines no POST at all).
#
# Anchored on the exact upstream api-templates routes block; ABORTS the build if
# it moved (upstream bump fails loudly). Also asserts every internal seam the new
# controller leans on still exists — at build time, not first request. Idempotent.
# Backend-only: no markup and no §7(b) attribution surface touched (re-asserted).

ROUTES = '/app/config/routes.rb'
CONTROLLER = '/app/app/controllers/api/templates_uploads_controller.rb'

abort 'patch-api-template-upload: ERROR controller overlay missing — COPY it first' \
  unless File.exist?(CONTROLLER)

ANCHOR =
  "    resources :templates, only: %i[update show index destroy] do\n" \
  "      resources :clone, only: %i[create], controller: 'templates_clone'\n" \
  "      resources :submissions, only: %i[index create]\n" \
  "    end\n"

ADDITION =
  "    post 'templates/pdf' => 'templates_uploads#create'\n" \
  "    post 'templates/docx' => 'templates_uploads#create'\n"

MARKER = 'templates_uploads#create'

src = File.read(ROUTES)

if src.include?(MARKER)
  warn 'patch-api-template-upload: already applied — skipping'
  exit 0
end

count = src.scan(ANCHOR).length
abort "patch-api-template-upload: ERROR routes anchor found #{count}x (expected 1; " \
      'DocuSeal routes changed?)' unless count == 1

File.write(ROUTES, src.sub(ANCHOR, ANCHOR + ADDITION))

# The controller leans on these internal seams (create_attachments.rb is our own
# overlay — the needle guards ITS signature too). Fail the BUILD if any moved.
{
  '/app/lib/templates/create_attachments.rb' => 'def call(template, params',
  '/app/lib/templates/process_document.rb' => 'def normalize_attachment_fields(template',
  '/app/lib/templates/serialize_for_api.rb' => 'def call(template, schema_documents:',
  '/app/lib/template_folders.rb' => 'def find_or_create_by_name(author, name)',
  '/app/lib/templates.rb' => 'def maybe_assign_access',
  '/app/lib/webhook_urls.rb' => 'def enqueue_events(',
  '/app/lib/search_entries.rb' => 'def enqueue_reindex(',
  '/app/app/controllers/api/api_base_controller.rb' => 'X-Auth-Token'
}.each do |file, needle|
  abort "patch-api-template-upload: ERROR seam missing: #{needle.inspect} in #{file}" \
    unless File.exist?(file) && File.read(file).include?(needle)
end

abort 'patch-api-template-upload: ERROR routes.rb failed syntax check' \
  unless system('ruby', '-c', ROUTES, out: File::NULL, err: File::NULL)

# Guard: the §7(b) "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-api-template-upload: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn 'patch-api-template-upload: OK — POST /api/templates/pdf|docx routed to the AGPL reimplementation'
