# frozen_string_literal: true

# ATRIUM PATCH (new file -> /app/lib/templates/date_signed_binding.rb):
# SELF-HEAL per-signer "Date Signed" fields on every template save. These are
# the auto-stamped signing dates: readonly `date` fields defaulting to
# '{{date}}', which upstream resolves at the OWNING signer's completion
# (Submitters::SubmitValues#replace_current_date_placeholders) and which the
# signing form never presents (form.vue keeps readonly fields out of the
# steps). If `readonly` is ever lost — builder field-settings toggle,
# stringified booleans through strong params, a hand-edited API PUT — the field
# silently becomes an editable date-picker prompt: the exact tamper-fragility
# the executed-date hook (executed_date_binding.rb) already closes for ITS
# class, now closed for this one.
#
# Selector — two ways in, executed-date fields always excluded:
#   * the durable preferences.date_signed marker (true / 'true' after strong
#     params), set by Atrium's API provisioner (packages/esign `date_signed`
#     manifest/tag type);
#   * the builder's "Date Signed" (datenow) shape: type 'date' with the
#     '{{date}}' default_value. The datenow tile is upstream's only builder
#     source of a '{{date}}' default (builder.vue / dynamic_section.vue convert
#     the synthetic type on add; the field-settings and context-menu "set
#     signing date" toggles pair it with readonly), so for marker-less
#     builder-created fields the shape IS the identity.
#
# For every matched field the save FORCES: type 'date', readonly true,
# required false, default_value '{{date}}'. The submitter binding is NOT
# touched — a signing date belongs to its own signer. That is the difference
# from executed-date, which re-points to the last submitter and stamps at FULL
# execution (executed_date_stamp.rb); the marker exclusion below keeps the two
# hooks' field sets disjoint, so they compose without fighting.
#
# Loaded via Rails' config.autoload_lib as Templates::DateSignedBinding; wired
# into the Template model by patch-date-signed-binding.rb as a second
# before_save, registered right after the executed-date hook at the same choke
# point every save path crosses.
module Templates
  module DateSignedBinding
    # The same system-auto-date shape the executed-date hook enforces — one
    # definition of "a readonly '{{date}}' date field" for both classes.
    INVARIANT = Templates::ExecutedDateBinding::INVARIANT

    module_function

    # Marker OR datenow shape — never an executed-date field (its own hook
    # owns those, including the submitter re-point this one must not do).
    def date_signed_field?(field)
      return false unless field.is_a?(Hash)
      return false if Templates::ExecutedDateBinding.executed_date_field?(field)

      marker?(field) || datenow_shape?(field)
    end

    # preferences.date_signed is true (or 'true' after a trip through strong
    # params). A missing / scalar preferences value (possible via the API's
    # arbitrary-keys permit) must not raise, so no dig on it.
    def marker?(field)
      preferences = field['preferences']

      preferences.is_a?(Hash) && [true, 'true'].include?(preferences['date_signed'])
    end

    # The builder's datenow output — the identity for marker-less builder
    # fields. default_value keys the match, so a plain signer-entered date
    # field (which never carries '{{date}}') is never captured, even after a
    # readonly tamper wipes that flag.
    def datenow_shape?(field)
      field['type'] == 'date' && field['default_value'] == '{{date}}'
    end

    def conforming?(field)
      INVARIANT.all? { |key, value| field[key] == value }
    end

    def normalize!(template)
      stale = template.fields.to_a.any? { |f| date_signed_field?(f) && !conforming?(f) }
      return unless stale

      # Wholesale reassignment (not in-place mutation) so the serialized
      # column's dirty tracking reliably persists the change; zero-cost no-op
      # when every matched field already conforms.
      template.fields = template.fields.map do |f|
        next f unless date_signed_field?(f) && !conforming?(f)

        f.merge(INVARIANT)
      end
    end
  end
end
