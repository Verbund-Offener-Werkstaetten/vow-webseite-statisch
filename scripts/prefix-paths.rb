# frozen_string_literal: true

# Prefixes root-absolute URLs ("/img/...") in the built site with a base path,
# for hosting under a sub path such as https://<org>.github.io/<repo>/.
# Usage: ruby scripts/prefix-paths.rb _site /vow-webseite-statisch
# Templates and content use root-absolute URLs everywhere, so this runs after the build
# instead of using Jekyll's baseurl. Not needed when the site is served from a domain root.

dir, base = ARGV
abort "usage: prefix-paths.rb <site-dir> <base-path>" unless dir && base&.start_with?("/")
base = base.chomp("/")

# skip protocol-relative URLs and paths that already carry the base (from Jekyll's baseurl)
SKIP = "(?!/|#{Regexp.escape(base[1..])}/)"
ATTR = /\b(href|src|action|poster|data-src|data-href)=(["'])\/#{SKIP}/
SRCSET = %r{\b(srcset)=(["'])([^"']*)\2}
CSS_URL = /url\(\s*(["']?)\/#{SKIP}/

count = 0
Dir.glob(File.join(dir, "**", "*.{html,css}")).each do |file|
  text = File.read(file, encoding: "UTF-8")
  out = text.gsub(CSS_URL) { "url(#{$1}#{base}/" }
  if file.end_with?(".html")
    out = out.gsub(ATTR) { "#{$1}=#{$2}#{base}/" }
    out = out.gsub(SRCSET) do
      attr, q, val = $1, $2, $3
      "#{attr}=#{q}#{val.gsub(/(^|,\s*)\/#{SKIP}/) { "#{$1}#{base}/" }}#{q}"
    end
  end
  next if out == text
  File.write(file, out)
  count += 1
end
puts "prefixed paths in #{count} files with #{base}"
