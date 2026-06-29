#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: replace the remaining off-brand Tabler icons that DocuSeal renders
# as INLINE SVG ERB partials (app/views/icons/_*.html.erb) with Keyring brand
# glyphs. Two surfaces are covered:
#
#   1. The markdown / email-template editor toolbar (template Preferences page,
#      app/views/personalization_settings/_markdown_editor.html.erb), whose
#      buttons render svg_icon(...) -> these partials: bold, italic, underline,
#      link, arrow_back_up (undo), arrow_forward_up (redo).
#   2. The "Sign Yourself" button (app/views/templates/_submission.html.erb), whose
#      icon is svg_icon('writing_sign') -> _writing_sign.html.erb — a SEPARATE
#      inline SVG (the Tabler "writing-sign" pen, path "M3 19c3.333…"). The Tabler
#      writing-sign FACTORY component used in the JS builder chunks was already
#      swapped to the Keyring quill by patch-field-icons.rb; this ERB partial was
#      NOT, so we swap it here to the SAME quill glyph for a consistent mark.
#
# Technique mirrors patch-field-icons.rb: each Keyring path (extracted from the
# normalised "Simple Line Icons Pro" brand set) is dropped into the partial's
# 0 0 24 24 viewBox via transform="translate(tx ty) scale(s)" (computed from the
# source viewBox so the glyph is centred), with fill:currentColor; stroke:none and
# fill-rule:evenodd (the source set is fill-rule:evenodd). The outer <svg> wrapper
# — including class="<%= local_assigns[:class] %>" — is preserved so callers' sizing
# classes still apply.
#
# Self-contained (embeds the glyph paths). IDEMPOTENT: skips a partial already
# carrying the Keyring marker. ABORTS THE BUILD if a partial's upstream Tabler
# anchor path-d is missing and it is not already keyringised, so an upstream bump
# fails loudly rather than silently shipping the wrong icon. These are ERB source
# files, NOT compiled packs, so there is no .gz/.br to regenerate. Touches no
# product name, the §7(b) "Powered by DocuSeal" partial, or the §13 source link;
# a guard below re-asserts the §7(b) attribution.

DIR = '/app/app/views/icons'

# Marker proving a partial is already Keyring-branded (so re-runs are no-ops).
KEYRING_MARKER = 'data-keyring-icon'

# Per-icon spec: the ERB partial basename, the upstream Tabler path-d literal we
# anchor on (must be present pre-patch), and the Keyring glyph (d + transform).
ICONS = {
  # --- editor toolbar ---------------------------------------------------------
  'bold' => {
    anchor: 'M7 5h6a3.5 3.5 0 0 1 0 7h-6l0 -7',
    transform: 'translate(4.25 0.0) scale(0.5)',
    d: 'M22.864,22.790 C27.871,24.518 31.000,28.991 31.000,34.999 C31.000,42.775 25.776,47.999 18.000,47.999 L1.000,47.999 C0.448,47.999 -0.000,47.553 -0.000,47.000 L-0.000,0.999 C-0.000,0.447 0.448,-0.001 1.000,-0.001 L17.867,-0.001 C24.110,-0.001 29.000,5.271 29.000,12.000 C29.000,16.809 26.525,20.862 22.864,22.790 ZM29.000,34.999 C29.000,28.317 24.682,24.000 18.000,24.000 L2.000,24.000 L2.000,45.999 L18.000,45.999 C24.682,45.999 29.000,41.682 29.000,34.999 ZM17.867,2.000 L2.000,2.000 L2.000,21.999 L18.000,21.999 C23.131,21.999 27.000,17.701 27.000,12.000 C27.000,6.392 22.988,2.000 17.867,2.000 Z',
  },
  'italic' => {
    anchor: 'M14 5l-4 14',
    transform: 'translate(5.996 0.0) scale(0.5003)',
    d: 'M23.000,2.000 L18.789,2.000 L7.294,45.971 L11.000,45.971 C11.552,45.971 12.000,46.418 12.000,46.969 C12.000,47.521 11.552,47.967 11.000,47.967 L1.000,47.967 C0.448,47.967 -0.000,47.521 -0.000,46.969 C-0.000,46.418 0.448,45.971 1.000,45.971 L5.227,45.971 L16.722,2.000 L13.000,2.000 C12.448,2.000 12.000,1.617 12.000,1.066 C12.000,0.514 12.448,0.000 13.000,0.000 L23.000,0.000 C23.552,0.000 24.000,0.514 24.000,1.066 C24.000,1.617 23.552,2.000 23.000,2.000 Z',
  },
  'underline' => {
    anchor: 'M7 5v5a5 5 0 0 0 10 0v-5',
    transform: 'translate(3.0 0.0) scale(0.5)',
    d: 'M35.000,47.999 L1.000,47.999 C0.448,47.999 -0.000,47.553 -0.000,47.000 C-0.000,46.447 0.448,45.999 1.000,45.999 L35.000,45.999 C35.552,45.999 36.000,46.447 36.000,47.000 C36.000,47.553 35.552,47.999 35.000,47.999 ZM18.000,40.999 C9.869,40.999 3.000,34.131 3.000,26.000 L3.000,0.999 C3.000,0.447 3.448,-0.001 4.000,-0.001 C4.552,-0.001 5.000,0.447 5.000,0.999 L5.000,26.000 C5.000,33.047 10.953,38.999 18.000,38.999 C25.047,38.999 31.000,33.047 31.000,26.000 L31.000,0.999 C31.000,0.447 31.448,-0.001 32.000,-0.001 C32.552,-0.001 33.000,0.447 33.000,0.999 L33.000,26.000 C33.000,34.131 26.131,40.999 18.000,40.999 Z',
  },
  'link' => {
    anchor: 'M11 6l.463 -.536a5 5 0 0 1 7.071 7.072l-.534 .464',
    transform: 'translate(0.0 0.0) scale(0.5)',
    d: 'M45.003,17.464 L40.465,22.003 C38.533,23.935 35.964,24.999 33.230,24.999 L31.000,24.999 C30.448,24.999 30.000,24.552 30.000,24.000 C30.000,23.447 30.448,23.000 31.000,23.000 L33.230,23.000 C35.430,23.000 37.497,22.143 39.050,20.589 L43.589,16.050 C45.143,14.496 46.000,12.429 46.000,10.231 C46.000,8.032 45.143,5.965 43.589,4.411 C42.034,2.856 39.967,2.000 37.769,2.000 C35.571,2.000 33.504,2.856 31.949,4.411 L27.411,8.949 C25.856,10.504 25.000,12.571 25.000,14.769 L25.000,17.000 C25.000,17.552 24.552,18.000 24.000,18.000 C23.448,18.000 23.000,17.552 23.000,17.000 L23.000,14.769 C23.000,12.036 24.064,9.468 25.997,7.535 L30.535,2.997 C32.467,1.064 35.036,-0.001 37.769,-0.001 C40.502,-0.001 43.071,1.064 45.003,2.997 C46.935,4.929 48.000,7.498 48.000,10.231 C48.000,12.964 46.935,15.533 45.003,17.464 ZM16.000,33.000 C15.744,33.000 15.488,32.902 15.293,32.707 C14.902,32.316 14.902,31.683 15.293,31.293 L32.293,14.292 C32.684,13.902 33.316,13.902 33.707,14.292 C34.097,14.683 34.097,15.316 33.707,15.706 L16.707,32.707 C16.512,32.902 16.256,33.000 16.000,33.000 ZM17.000,24.999 L14.768,24.999 C12.570,24.999 10.503,25.856 8.950,27.410 L4.411,31.949 C2.856,33.503 2.000,35.571 2.000,37.769 C2.000,39.967 2.856,42.034 4.411,43.588 C5.966,45.143 8.033,45.999 10.231,45.999 C12.429,45.999 14.496,45.143 16.051,43.588 L20.589,39.050 C22.143,37.495 23.000,35.429 23.000,33.230 L23.000,31.000 C23.000,30.447 23.448,30.000 24.000,30.000 C24.552,30.000 25.000,30.447 25.000,31.000 L25.000,33.230 C25.000,35.962 23.935,38.532 22.003,40.464 L17.465,45.002 C15.533,46.935 12.964,47.999 10.231,47.999 C7.498,47.999 4.929,46.935 2.997,45.002 C1.064,43.071 -0.000,40.502 -0.000,37.769 C-0.000,35.036 1.064,32.467 2.997,30.534 L7.535,25.996 C9.467,24.065 12.036,23.000 14.768,23.000 L17.000,23.000 C17.552,23.000 18.000,23.447 18.000,24.000 C18.000,24.552 17.552,24.999 17.000,24.999 Z',
  },
  'arrow_back_up' => { # undo
    anchor: 'M9 14l-4 -4l4 -4',
    transform: 'translate(0.0 3.483) scale(0.501)',
    d: 'M35.929,24.000 L3.407,24.000 L11.683,32.293 C12.073,32.683 12.073,33.316 11.683,33.707 C11.488,33.902 11.233,33.999 10.978,33.999 C10.722,33.999 10.467,33.902 10.272,33.707 L0.292,23.707 C0.291,23.706 0.290,23.705 0.289,23.704 C0.199,23.612 0.126,23.503 0.076,23.382 C0.026,23.260 -0.001,23.130 -0.001,23.000 C-0.001,23.000 -0.001,23.000 -0.001,22.999 C-0.001,22.992 0.003,22.985 0.003,22.978 C0.006,22.855 0.028,22.733 0.076,22.618 C0.127,22.495 0.201,22.383 0.294,22.290 L10.272,12.293 C10.662,11.902 11.293,11.902 11.683,12.293 C12.073,12.684 12.073,13.316 11.683,13.707 L3.407,21.999 L35.929,21.999 C41.432,21.999 45.909,17.513 45.909,12.000 L45.909,1.000 C45.909,0.448 46.356,-0.000 46.907,-0.000 C47.459,-0.000 47.905,0.448 47.905,1.000 L47.905,12.000 C47.905,18.616 42.533,24.000 35.929,24.000 Z',
  },
  'arrow_forward_up' => { # redo
    anchor: 'M15 14l4 -4l-4 -4',
    transform: 'translate(0.0 3.483) scale(0.501)',
    d: 'M47.896,23.029 C47.893,23.149 47.872,23.268 47.825,23.381 C47.774,23.504 47.701,23.616 47.608,23.708 L37.629,33.707 C37.434,33.902 37.179,34.000 36.923,34.000 C36.668,34.000 36.413,33.902 36.218,33.707 C35.828,33.316 35.828,32.684 36.218,32.293 L44.495,24.000 L11.972,24.000 C5.368,24.000 -0.004,18.617 -0.004,11.999 L-0.004,0.999 C-0.004,0.447 0.443,-0.000 0.994,-0.000 C1.545,-0.000 1.992,0.447 1.992,0.999 L1.992,11.999 C1.992,17.514 6.469,21.999 11.972,21.999 L44.494,21.999 L36.218,13.706 C35.828,13.315 35.828,12.683 36.218,12.292 C36.608,11.901 37.239,11.901 37.629,12.292 L47.608,22.291 C47.701,22.384 47.774,22.495 47.825,22.618 C47.876,22.740 47.902,22.870 47.902,23.000 C47.902,23.000 47.902,23.000 47.902,23.000 C47.902,23.010 47.897,23.019 47.896,23.029 Z',
  },
  # --- "Sign Yourself" button (ERB partial; the JS factory was done elsewhere) -
  'writing_sign' => {
    anchor: 'M3 19c3.333 -2 5 -4 5 -6c0 -3 -1 -3 -2 -3s-2.032 1.085 -2 3c.034 2.048 1.658 2.877 2.5 4c1.5 2 2.5 2.5 3.5 1c.667 -1 1.167 -1.833 1.5 -2.5c1 2.333 2.333 3.5 4 3.5h2.5',
    transform: 'translate(0.924 0.0) scale(0.5009)',
    d: 'M44.196,0.871 C44.208,0.957 44.213,1.041 44.202,1.125 C44.197,1.170 44.186,1.211 44.175,1.254 C44.155,1.328 44.128,1.397 44.092,1.465 C44.072,1.504 44.052,1.540 44.026,1.576 C43.981,1.641 43.925,1.695 43.864,1.748 C43.833,1.775 43.806,1.805 43.771,1.828 C43.760,1.836 43.753,1.847 43.741,1.854 C38.784,4.889 34.695,12.039 30.740,18.953 L30.689,19.042 C30.576,19.240 30.398,19.393 30.186,19.477 L22.495,22.511 L26.263,24.502 C26.509,24.632 26.689,24.857 26.762,25.124 C26.833,25.390 26.791,25.675 26.645,25.910 C20.945,35.030 16.037,36.254 5.739,37.812 C4.255,43.112 4.034,46.843 4.029,46.958 C4.005,47.493 3.560,47.911 3.026,47.911 C3.011,47.911 2.995,47.911 2.979,47.909 C2.425,47.884 1.996,47.417 2.022,46.867 C2.027,46.745 2.267,42.746 3.870,37.100 C0.314,32.948 -1.544,25.190 1.662,17.767 C4.526,11.134 13.717,0.006 43.096,0.006 L43.215,0.006 C43.249,0.006 43.280,0.019 43.313,0.022 C43.363,0.027 43.411,0.034 43.460,0.046 C43.532,0.064 43.598,0.092 43.663,0.125 C43.704,0.145 43.744,0.162 43.782,0.188 C43.857,0.239 43.920,0.303 43.979,0.373 C43.997,0.394 44.020,0.409 44.036,0.432 C44.099,0.521 44.149,0.622 44.181,0.732 C44.183,0.741 44.181,0.750 44.184,0.759 C44.186,0.768 44.192,0.774 44.194,0.783 C44.201,0.813 44.192,0.841 44.196,0.871 ZM24.361,25.758 L19.634,23.261 C19.288,23.078 19.080,22.713 19.103,22.324 C19.124,21.936 19.371,21.596 19.735,21.452 L29.116,17.751 C32.184,12.387 35.342,6.931 39.019,3.172 C18.338,9.536 9.840,24.955 6.382,35.690 C15.812,34.211 19.740,32.790 24.361,25.758 ZM3.509,18.555 C0.885,24.631 1.998,30.910 4.592,34.748 C8.088,24.127 16.292,9.335 35.386,2.286 C13.235,3.987 5.918,12.975 3.509,18.555 Z',
  },
}.freeze

abort "patch-editor-icons: ERROR icons dir missing: #{DIR}" unless Dir.exist?(DIR)

def keyring_partial(icon)
  <<~ERB
    <svg #{KEYRING_MARKER} aria-hidden="true" xmlns="http://www.w3.org/2000/svg" class="<%= local_assigns[:class] %>" width="24" height="24" viewBox="0 0 24 24" fill="currentColor" stroke="none">
      <path d="#{icon[:d]}" transform="#{icon[:transform]}" fill="currentColor" stroke="none" fill-rule="evenodd"></path>
    </svg>
  ERB
end

swapped = []
already = []

ICONS.each do |name, icon|
  file = File.join(DIR, "_#{name}.html.erb")
  abort "patch-editor-icons: ERROR partial missing: #{file}" unless File.exist?(file)
  src = File.read(file)

  if src.include?(KEYRING_MARKER)
    already << name
    next
  end

  abort "patch-editor-icons: ERROR upstream tabler anchor gone for '#{name}' " \
        "(#{file}); refusing to ship an unbranded icon" unless src.include?(icon[:anchor])

  File.write(file, keyring_partial(icon))
  swapped << name
end

abort 'patch-editor-icons: ERROR nothing swapped and nothing already-branded' \
  if swapped.empty? && already.empty?

# Guard (§7(b)): the "Powered by DocuSeal" attribution must remain intact.
pb = '/app/app/views/shared/_powered_by.html.erb'
abort 'patch-editor-icons: §7(b) attribution unexpectedly altered' \
  unless File.exist?(pb) && File.read(pb).include?('Docuseal.product_name')

warn "patch-editor-icons: OK — swapped: #{swapped.empty? ? '(none)' : swapped.join(', ')}" \
     "#{already.empty? ? '' : "; already branded: #{already.join(', ')}"} (§7(b) intact)"
