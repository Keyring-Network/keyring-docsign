# frozen_string_literal: true

# ATRIUM PATCH (new file -> /app/lib/submitters/text_mirror_fill.rb):
# finalize per-placement TEXT formatting when a submitter completes — the
# server-side half of Atrium's mirror/caps provisioning (packages/esign:
# manifest `mirror`/`caps`, tag `format=` + repeated same-name+role text tags).
# The signer types a value ONCE and it stamps in several places, each with its
# own formatting:
#
#   * preferences.letter_case == 'upper' on an editable (non-mirror) field:
#     the stored String value is upcased (String#upcase is multibyte-safe).
#     The transform rewrites the VALUE, not the render, so result PDFs,
#     webhooks and any later re-render all agree on what was signed.
#   * preferences.text_mirror (true / 'true' through strong params): the field
#     is a readonly MIRROR of the editable text field with the same name owned
#     by the SAME submitter (its primary). Readonly keeps mirrors out of the
#     signing-form steps (upstream form.vue stepFields) and direct value POSTs
#     for them are rejected (validate_value!, 'Read-only field'), so the
#     primary is the only way a value gets in. At completion the mirror's
#     value becomes the primary's FINAL value (after the primary's own
#     letter_case), then the mirror's OWN letter_case applies.
#
# Per-placement bold/valign need no code here: they are native stamping
# preferences (font_type / valign) honored by the untouched
# Submissions::GenerateResultAttachments, which stamps the filled mirrors in
# the same completion pass. A missing/blank primary value leaves the mirror
# valueless — the stamper skips blank values, so nothing renders. Both
# transforms are idempotent (upcasing an upcased value; recomputing the copy),
# so a re-run of the completion pipeline can never double-apply or corrupt.
#
# Wired by patch-text-mirror-fill.rb into
# Submitters::SubmitValues#assign_completed_attributes at the END of the
# upstream value-finalisation chain (merge_default_values -> conditions ->
# formulas -> '{{date}}' resolution), before the submitter is saved and before
# ProcessSubmitterCompletionJob renders the result PDFs. That form-completion
# seam is the only path Atrium signs through; API-completed submitters
# (create_from_submitters / the API submitters PATCH), whose values are
# supplied wholesale by the API caller, are deliberately left untransformed.
module Submitters
  module TextMirrorFill
    module_function

    # The completing submitter's values with letter-case applied and mirrors
    # filled from their primaries. Returns a fresh hash for reassignment (the
    # serialized column's dirty tracking), never mutates the input in place.
    def call(submitter)
      fields = own_fields(submitter)

      fill_mirrors(fields, upcase_values(fields, submitter.values))
    end

    def own_fields(submitter)
      fields = submitter.submission.template_fields || submitter.submission.template.fields

      fields.to_a.select { |f| f.is_a?(Hash) && f['submitter_uuid'] == submitter.uuid }
    end

    # Editable letter_case fields first, so mirrors then copy the FINAL value.
    def upcase_values(fields, values)
      fields.each_with_object(values.dup) do |field, acc|
        next if mirror?(field) || !upper?(field)

        value = acc[field['uuid']]

        acc[field['uuid']] = value.upcase if value.is_a?(String)
      end
    end

    def fill_mirrors(fields, values)
      fields.each_with_object(values.dup) do |field, acc|
        next unless mirror?(field)

        primary = fields.find { |f| !mirror?(f) && f['type'] == 'text' && f['name'] == field['name'] }
        value = primary && acc[primary['uuid']]

        next unless value.is_a?(String) && value.present?

        acc[field['uuid']] = upper?(field) ? value.upcase : value
      end
    end

    # true / 'true' — booleans stringify through strong params. A missing or
    # scalar preferences value (possible via the API's arbitrary-keys permit)
    # must not raise, so no dig on it.
    def mirror?(field)
      preferences = field['preferences']

      preferences.is_a?(Hash) && [true, 'true'].include?(preferences['text_mirror'])
    end

    def upper?(field)
      preferences = field['preferences']

      preferences.is_a?(Hash) && preferences['letter_case'] == 'upper'
    end
  end
end
