# frozen_string_literal: true

# ATRIUM PATCH (new file → /app/app/controllers/api/templates_uploads_controller.rb):
# AGPL reimplementation of POST /api/templates/pdf and /api/templates/docx.
#
# The upstream AGPL image ships NO handler for these paths — they fall through
# routing into ErrorsController's "available in Pro Edition" 404. This is a
# clean-room implementation against AGPL internals ONLY (reference flows shipped
# in the image: TemplatesUploadsController#create and lib/mcp/tools/
# create_template.rb); no Pro code exists in the image and none was copied.
#
# Request/response match the documented DocuSeal API shape so clients speak the
# standard contract:  POST {name?, folder_name?, external_id?, documents:
# [{name, file: <base64>}]}  →  the serialized template JSON (same shape as
# GET /api/templates/:id). Base64 only — no URL fetching (SSRF-safe; the JSON
# middleware forces application/json on /api paths so multipart cannot occur).
# Positioned fields are then set via the existing free PUT /api/templates/:id.
#
# Token auth (X-Auth-Token), CanCan authorization, and JSON error rendering all
# come from ApiBaseController; `authorize!` satisfies its check_authorization.
# .docx bytes are converted by the LibreOffice branch our create_attachments.rb
# overlay adds — the API and UI ingest share one code path.
module Api
  class TemplatesUploadsController < ApiBaseController
    DOCX_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'

    InvalidDocument = Class.new(StandardError)

    def create
      authorize!(:create, Template.new(account_id: current_account.id, author: current_user))

      files = build_uploaded_files
      template = build_template(files)
      Templates.maybe_assign_access(template)
      template.save!

      documents, = Templates::CreateAttachments.call(template, { files: }, extract_fields: true)
      schema = documents.map { |doc| { attachment_uuid: doc.uuid, name: doc.filename.base } }
      if template.fields.blank?
        template.fields = Templates::ProcessDocument.normalize_attachment_fields(template, documents)
      end
      template.update!(schema:)

      WebhookUrls.enqueue_events(template, 'template.created')
      SearchEntries.enqueue_reindex(template)

      render json: Templates::SerializeForApi.call(template, schema_documents: documents)
    rescue InvalidDocument, Templates::CreateAttachments::InvalidFileType,
           Templates::CreateAttachments::PdfEncrypted => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    private

    def build_template(files)
      Template.new(
        account: current_account,
        author: current_user,
        source: :api,
        external_id: params[:external_id].presence,
        folder: TemplateFolders.find_or_create_by_name(current_user, params[:folder_name]),
        name: params[:name].presence || File.basename(files.first.original_filename.to_s, '.*')
      )
    end

    def build_uploaded_files
      docs = params[:documents]
      raise InvalidDocument, 'documents is required' if docs.blank?

      Array.wrap(docs).map { |doc| build_uploaded_file(doc) }
    end

    def build_uploaded_file(doc)
      raise InvalidDocument, 'documents[].file must be base64 content' if doc[:file].blank? ||
                                                                          doc[:file].to_s.match?(%r{\Ahttps?://})

      data = Base64.decode64(doc[:file].to_s)
      raise InvalidDocument, 'documents[].file is not valid base64' if data.empty?

      tempfile = Tempfile.new
      tempfile.binmode
      tempfile.write(data)
      tempfile.rewind

      type = Marcel::MimeType.for(tempfile, name: doc[:name].to_s)
      # docx magic bytes are zip; when posted to /api/templates/docx without a
      # .docx filename hint, pin the office type so CreateAttachments converts it
      # (LibreOffice) instead of exploding it as a zip archive.
      type = DOCX_CONTENT_TYPE if type == 'application/zip' && request.path.end_with?('/docx')

      ActionDispatch::Http::UploadedFile.new(
        tempfile:,
        filename: doc[:name].presence || 'document',
        type:
      )
    end
  end
end
