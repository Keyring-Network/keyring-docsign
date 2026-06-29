#!/usr/bin/env ruby
# frozen_string_literal: true

# ATRIUM PATCH: rebrand the DocuSeal flame logo that is COMPILED INTO the Webpack
# bundle (the Vue template-builder header etc., where the logo is an inline <svg>
# render — not the shared/_logo ERB partial). We swap the flame's path data for
# the Keyring icon glyph, set the viewBox to the Keyring icon's coordinate space,
# recolour to Keyring teal, and neutralise the small DocuSeal accent dot.
#
# IMPORTANT (AGPL §7(b)): this is the header/builder logo only. It does NOT touch
# the "Powered by DocuSeal" attribution. Like patch-bundle.rb, it edits the single
# minified application-*.js and FAILS THE BUILD if its targets are missing, so an
# upstream bump can't silently ship the DocuSeal flame.

bundle = Dir.glob('/app/public/packs/js/application-*.js').first
abort 'patch-bundle-logo: application-*.js not found' unless bundle && File.exist?(bundle)
src = File.read(bundle)

# Keyring icon glyph (from brand/current keyring-icon-square, viewBox 0 0 249 249).
KEYRING_D = 'M120.8,47.8c-42.8,0-62,28.6-62.5,57.1H77c1.2-20.2,13.5-39.8,43.8-39.8' \
            'c31,0,50.9,23.2,50.9,59.2s-19.9,59.2-50.9,59.2c-30,0-41.8-17-42.2-37.7' \
            'h50.9v-17.5H59.6v11.2c0,38.1,21.7,61.4,61.8,61.4c42.2,0,69.1-30.6,69.1-76.5' \
            'C190.5,78.4,163.6,47.8,120.8,47.8z'
FLAME_D = /d:"M 178\.224 72\.09[^"]*"/

if src.include?(KEYRING_D)
  warn 'patch-bundle-logo: already applied — skipping'
else
  abort 'patch-bundle-logo: ERROR DocuSeal flame path not found in bundle' unless src =~ FLAME_D
  abort 'patch-bundle-logo: ERROR viewBox literal not found' unless src.include?('viewBox:"0 0 180 180"')
  abort 'patch-bundle-logo: ERROR flame colour literal not found' unless src.include?('"#e97a42"')
  abort 'patch-bundle-logo: ERROR accent-dot literal not found' unless src.include?('r:"2.829"')

  src = src.sub(FLAME_D, %(d:"#{KEYRING_D}"))
  src = src.sub('viewBox:"0 0 180 180"', 'viewBox:"0 0 249 249"')
  src = src.sub('"#e97a42"', '"#0F2830"')
  src = src.sub('r:"2.829"', 'r:"0"')
  File.write(bundle, src)

  abort 'patch-bundle-logo: post-check FAILED' unless File.read(bundle).include?(KEYRING_D)
  warn 'patch-bundle-logo: OK — bundle flame logo replaced with Keyring icon'
end
