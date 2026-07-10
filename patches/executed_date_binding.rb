# frozen_string_literal: true

# ATRIUM PATCH (new file -> /app/lib/templates/executed_date_binding.rb):
# SELF-HEAL "Executed Date" fields on every template save. The
# preferences.executed_date marker is the field's durable identity — set by the
# builder tile (patch-executed-date.rb) and by Atrium's API provisioner — and is
# the ONLY thing matched. Matching the full field shape instead (the previous
# behaviour) meant one lost flag (builder settings toggle, stringified booleans
# through strong params) stopped the hook normalizing, and upstream form.vue —
# which excludes only readonly-truthy fields from the signing steps — PROMPTED
# the signer with a date picker. Observed in production.
#
# For every marked field the save FORCES the full system-field invariant:
#   type 'date', readonly true (never a signing-form step), required false
#   (never blocks completion), default_value '{{date}}', and
#   submitter_uuid = the CURRENT last submitter (builder display/ownership).
# The stamped VALUE is no longer tied to that binding: the field is rendered at
# FULL EXECUTION (all parties completed) by Submissions::ExecutedDateStamp —
# see patch-executed-date-stamp.rb.
#
# Selector is the marker — NOT name matching and NOT shape matching: per-signer
# "Date Signed" (datenow) fields are ALSO readonly {{date}} dates, never carry
# the marker, and must stay bound to their own signer.
#
# Loaded via Rails' config.autoload_lib as Templates::ExecutedDateBinding; wired
# into the Template model by patch-executed-date-binding.rb (before_save), which
# is the one choke point every save path crosses — the builder's whole-template
# PUT, the API PUT (including its roles-append shortcut, which mutates submitters
# outside strong params), clone, uploads and MCP.
module Templates
  module ExecutedDateBinding
    # The shape every marked field must hold; the submitter binding is enforced
    # separately because it depends on the template's current submitter list.
    INVARIANT = {
      'type' => 'date',
      'readonly' => true,
      'required' => false,
      'default_value' => '{{date}}'
    }.freeze

    module_function

    # Marker-only: preferences.executed_date is true (or 'true' after a trip
    # through strong params). A missing / scalar preferences value (possible via
    # the API's arbitrary-keys permit) must not raise, so no dig on it.
    def executed_date_field?(field)
      return false unless field.is_a?(Hash)

      preferences = field['preferences']

      preferences.is_a?(Hash) && [true, 'true'].include?(preferences['executed_date'])
    end

    def conforming?(field, last_uuid)
      field['submitter_uuid'] == last_uuid && INVARIANT.all? { |key, value| field[key] == value }
    end

    def normalize!(template)
      last_uuid = template.submitters.to_a.last&.[]('uuid')
      return if last_uuid.blank?

      stale = template.fields.to_a.any? { |f| executed_date_field?(f) && !conforming?(f, last_uuid) }
      return unless stale

      # Wholesale reassignment (not in-place mutation) so the serialized column's
      # dirty tracking reliably persists the change.
      template.fields = template.fields.map do |f|
        next f unless executed_date_field?(f) && !conforming?(f, last_uuid)

        f.merge(INVARIANT).merge('submitter_uuid' => last_uuid)
      end
    end
  end
end
