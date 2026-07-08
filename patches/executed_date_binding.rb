# frozen_string_literal: true

# ATRIUM PATCH (new file -> /app/lib/templates/executed_date_binding.rb):
# re-point "Executed Date" fields to the LAST submitter on every template save,
# so the stamp is signer-AGNOSTIC by construction — adding/reordering signers
# after the field was placed can never leave it bound to a stale "last" signer.
#
# Selector is the explicit preferences.executed_date marker (set by the builder
# tile via patch-executed-date.rb, and by Atrium's API provisioner) — NOT name
# matching and NOT shape matching: per-signer "Date Signed" (datenow) fields are
# ALSO readonly {{date}} dates and must stay bound to their own signer.
#
# Loaded via Rails' config.autoload_lib as Templates::ExecutedDateBinding; wired
# into the Template model by patch-executed-date-binding.rb (before_save), which
# is the one choke point every save path crosses — the builder's whole-template
# PUT, the API PUT (including its roles-append shortcut, which mutates submitters
# outside strong params), clone, uploads and MCP.
module Templates
  module ExecutedDateBinding
    module_function

    def executed_date_field?(field)
      field.is_a?(Hash) &&
        field['type'] == 'date' &&
        [true, 'true'].include?(field['readonly']) &&
        field['default_value'] == '{{date}}' &&
        [true, 'true'].include?(field.dig('preferences', 'executed_date'))
    end

    def normalize!(template)
      last_uuid = template.submitters.to_a.last&.[]('uuid')
      return if last_uuid.blank?

      stale = template.fields.to_a.any? do |f|
        executed_date_field?(f) && f['submitter_uuid'] != last_uuid
      end
      return unless stale

      # Wholesale reassignment (not in-place mutation) so the serialized column's
      # dirty tracking reliably persists the change.
      template.fields = template.fields.map do |f|
        next f unless executed_date_field?(f) && f['submitter_uuid'] != last_uuid

        f.merge('submitter_uuid' => last_uuid)
      end
    end
  end
end
