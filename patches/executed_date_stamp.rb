# frozen_string_literal: true

# ATRIUM PATCH (new file -> /app/lib/submissions/executed_date_stamp.rb):
# stamp "Executed Date" fields (preferences.executed_date marker) with the date
# the contract became FULLY EXECUTED — the latest completed_at across ALL
# parties — instead of upstream's '{{date}}' resolution at the BOUND submitter's
# completion. Binding is irrelevant to the stamp: if the template-order-last
# signer completes first chronologically (unordered submissions), upstream would
# stamp too early; this stamps when, and only when, the last party finishes.
#
# Wired by patch-executed-date-stamp.rb into the two seams that decide when the
# field gets a value:
#   * Submitters::SubmitValues#merge_default_values skips marked fields
#     (system_field?) so no early '{{date}}' resolution ever happens;
#   * Submissions::GenerateResultAttachments#fill_submitter_fields consults
#     stamp_value once per field: earlier layers skip marked fields entirely,
#     and only the FINAL completer's layer renders them — submitter-agnostic,
#     exactly once — with the execution date. The value is shaped exactly like
#     upstream's '{{date}}' resolution (TimeUtils.current_date_value), so the
#     untouched downstream TimeUtils.format_date_string call renders it in the
#     account timezone honoring preferences.format.
#
# Marker detection is shared with Templates::ExecutedDateBinding (marker-only;
# the readonly/'{{date}}' shape is enforced on template save, so detection here
# must not depend on it). Per-signer "Date Signed" (datenow) fields never carry
# the marker and keep upstream behaviour untouched.
module Submissions
  module ExecutedDateStamp
    module_function

    def system_field?(field)
      Templates::ExecutedDateBinding.executed_date_field?(field)
    end

    # nil    -> not an executed-date field: caller follows the upstream path.
    # :skip  -> executed-date field, but this layer must not render it.
    # String -> the value to stamp; the caller's downstream date formatting
    #           renders it (format/locale/timezone), like any date field value.
    def stamp_value(field, submitter)
      return nil unless system_field?(field)
      return :skip unless final_layer?(submitter)

      executed_at = submitter.submission.submitters.map(&:completed_at).max

      format_value(executed_at, field.dig('preferences', 'format'), submitter.account.timezone)
    end

    # True only while generating the layer of the LAST party to complete, with
    # every party completed — the same gate upstream uses for the combined
    # attachment and audit trail (ProcessSubmitterCompletionJob). Earlier layers
    # (and preview generation for pending submitters) return false, and a
    # not-yet-completed straggler layer generated late in a job race is not the
    # max completer, so the stamp renders exactly once across layers.
    def final_layer?(submitter)
      submitters = submitter.submission.submitters.to_a

      submitters.all?(&:completed_at?) &&
        submitter.completed_at == submitters.map(&:completed_at).max
    end

    # Mirrors TimeUtils.current_date_value (upstream's '{{date}}' resolution)
    # for the execution time instead of Time.current.
    def format_value(time, format, timezone)
      tz = timezone.presence || Time.zone.name

      if TimeUtils.format_with_time?(format)
        time.utc.iso8601
      elsif TimeUtils.month_only_format?(format)
        time.in_time_zone(tz).strftime('%Y-%m')
      else
        time.in_time_zone(tz).to_date.to_s
      end
    end
  end
end
