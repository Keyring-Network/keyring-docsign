# frozen_string_literal: true

# ATRIUM PATCH (see apps/esign/README.md): adds office-document upload support to
# the DocuSeal template builder by converting .docx/.doc/.xlsx/.xls/.odt/.rtf to
# PDF with headless LibreOffice, then reusing DocuSeal's existing PDF ingest path.
#
# Only `handle_file_types` is changed (a new document branch before the existing
# `raise InvalidFileType`) plus two added module functions (`convert_to_pdf` and
# `soffice_convert`). Every existing path — image, PDF, zip, json — is untouched.
# This is the ONLY DocuSeal source file Atrium modifies; the "Powered by DocuSeal"
# attribution is intentionally left exactly as upstream ships it.

require 'open3'
require 'tempfile'
require 'tmpdir'
require 'timeout'

module Templates
  module CreateAttachments
    PDF_CONTENT_TYPE = 'application/pdf'
    ZIP_CONTENT_TYPE = 'application/zip'
    X_ZIP_CONTENT_TYPE = 'application/x-zip-compressed'
    JSON_CONTENT_TYPE = 'application/json'
    DOCUMENT_EXTENSIONS = %w[.docx .doc .xlsx .xls .odt .rtf].freeze

    DOCUMENT_CONTENT_TYPES = %w[
      application/vnd.openxmlformats-officedocument.wordprocessingml.document
      application/msword
      application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
      application/vnd.ms-excel
      application/vnd.oasis.opendocument.text
      application/rtf
    ].freeze

    ANNOTATIONS_SIZE_LIMIT = 6.megabytes
    MAX_ZIP_SIZE = 100.megabytes
    SOFFICE_TIMEOUT = 120 # seconds
    InvalidFileType = Class.new(StandardError)
    PdfEncrypted = Class.new(StandardError)
    DocumentConversionError = Class.new(StandardError)

    module_function

    def call(template, params, extract_fields: false, dynamic: false)
      documents = []
      dynamic_documents = []

      extract_zip_files(params[:files].presence || params[:file]).each do |file|
        docs, dynamic_docs = handle_file_types(template, file, params, extract_fields:, dynamic:)

        documents.push(*docs)
        dynamic_documents.push(*dynamic_docs)
      end

      [documents, dynamic_documents]
    end

    def handle_pdf_or_image(template, file, document_data = nil, params = {}, extract_fields: false, metadata: {})
      document_data ||= file.read

      if file.content_type == PDF_CONTENT_TYPE
        document_data = maybe_decrypt_pdf_or_raise(document_data, params)

        annotations =
          document_data.size < ANNOTATIONS_SIZE_LIMIT ? Templates::BuildAnnotations.call(document_data) : []
      end

      sha256 = Base64.urlsafe_encode64(Digest::SHA256.digest(document_data))

      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new(document_data),
        filename: file.original_filename,
        metadata: {
          **metadata,
          identified: file.content_type == PDF_CONTENT_TYPE,
          analyzed: file.content_type == PDF_CONTENT_TYPE,
          pdf: { annotations: }.compact_blank, sha256:
        }.compact_blank,
        content_type: file.content_type
      )

      document = template.documents.create!(blob:)

      Templates::ProcessDocument.call(document, document_data, extract_fields:)
    end

    def maybe_decrypt_pdf_or_raise(data, params)
      if data.size < ANNOTATIONS_SIZE_LIMIT && PdfUtils.encrypted?(data)
        PdfUtils.decrypt(data, params[:password])
      else
        data
      end
    rescue HexaPDF::EncryptionError
      raise PdfEncrypted
    end

    def extract_zip_files(files)
      extracted_files = []

      Array.wrap(files).each do |file|
        if file.content_type == ZIP_CONTENT_TYPE || file.content_type == X_ZIP_CONTENT_TYPE
          total_size = 0

          Zip::File.open(file.tempfile).each do |entry|
            next if entry.directory?

            total_size += entry.size

            raise InvalidFileType, 'zip_too_large' if total_size > MAX_ZIP_SIZE

            tempfile = Tempfile.new(entry.name)
            tempfile.binmode
            entry.get_input_stream { |in_stream| IO.copy_stream(in_stream, tempfile) }
            tempfile.rewind

            type = Marcel::MimeType.for(tempfile, name: entry.name)

            next if type.exclude?('image') &&
                    type != PDF_CONTENT_TYPE &&
                    type != JSON_CONTENT_TYPE &&
                    DOCUMENT_CONTENT_TYPES.exclude?(type)

            extracted_files << ActionDispatch::Http::UploadedFile.new(
              filename: File.basename(entry.name),
              type:,
              tempfile:
            )
          end
        else
          extracted_files << file
        end
      end

      extracted_files
    end

    def handle_file_types(template, file, params, extract_fields:, dynamic: false)
      if file.content_type.include?('image') || file.content_type == PDF_CONTENT_TYPE
        return [handle_pdf_or_image(template, file, file.read, params, extract_fields:), []]
      end

      if document_file?(file)
        pdf_file = convert_to_pdf(file)

        return [handle_pdf_or_image(template, pdf_file, pdf_file.read, params, extract_fields:), []]
      end

      raise InvalidFileType, "#{file.content_type}/#{dynamic}"
    end

    # ATRIUM: a file is an office document if its MIME type OR its filename
    # extension is in the document allow-lists. Extension is the fallback because
    # browsers/clients frequently send `application/octet-stream` for .docx.
    def document_file?(file)
      return true if DOCUMENT_CONTENT_TYPES.include?(file.content_type)

      ext = File.extname(file.original_filename.to_s).downcase

      DOCUMENT_EXTENSIONS.include?(ext)
    end

    # ATRIUM: convert an uploaded office document to PDF via headless LibreOffice
    # and return an UploadedFile that masquerades as the resulting PDF, so the
    # rest of the pipeline (blob storage, annotations, field extraction) treats it
    # exactly like a natively uploaded PDF.
    def convert_to_pdf(file)
      ext = File.extname(file.original_filename.to_s).downcase
      ext = '.docx' if ext.empty?

      Dir.mktmpdir('atrium-soffice') do |dir|
        input = File.join(dir, "input#{ext}")
        File.binwrite(input, file.read)

        pdf_path = soffice_convert(input, dir)

        tempfile = Tempfile.new(['atrium-converted', '.pdf'])
        tempfile.binmode
        IO.copy_stream(pdf_path, tempfile)
        tempfile.rewind

        ActionDispatch::Http::UploadedFile.new(
          filename: "#{File.basename(file.original_filename.to_s, '.*')}.pdf",
          type: PDF_CONTENT_TYPE,
          tempfile:
        )
      end
    end

    # ATRIUM: run `soffice --headless --convert-to pdf` against `input`, writing
    # output into `dir`. A per-invocation UserInstallation profile and HOME are
    # forced into `dir` so conversion works for ANY runtime user (root or the
    # non-root `docuseal` uid) without needing a writable shared profile.
    def soffice_convert(input, dir)
      profile = "file://#{File.join(dir, 'lo-profile')}"
      env = { 'HOME' => dir }
      cmd = [
        'soffice', '--headless', '--norestore', '--nologo', '--nofirststartwizard',
        "-env:UserInstallation=#{profile}",
        '--convert-to', 'pdf', '--outdir', dir, input
      ]

      out, status = Timeout.timeout(SOFFICE_TIMEOUT) { Open3.capture2e(env, *cmd) }

      pdf_path = File.join(dir, "#{File.basename(input, '.*')}.pdf")

      unless status.success? && File.exist?(pdf_path) && File.size(pdf_path).positive?
        raise DocumentConversionError, "libreoffice conversion failed: #{out}"
      end

      pdf_path
    end
  end
end
