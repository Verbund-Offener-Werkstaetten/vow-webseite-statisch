# frozen_string_literal: true

# Writes meta-refresh pages for the exact-match redirects in nginx.conf
# ("location = /x { return 301 /y; }"), for hosts without server-side redirects
# such as GitHub Pages. Existing files are never overwritten.
# Usage: ruby scripts/nginx-redirects.rb nginx.conf _site [/base-path]

require "cgi"
require "fileutils"

conf, dir, base = ARGV
abort "usage: nginx-redirects.rb <nginx.conf> <site-dir> [base-path]" unless conf && dir
base = base.to_s.chomp("/")

count = 0
File.read(conf).scan(%r{^\s*location\s*=\s*(/\S*)\s*\{\s*return\s+30[12]\s+(/\S*?);}) do |from, to|
  next if from == "/" # index.html covers the root
  target = CGI.escapeHTML(base + to)
  file = File.join(dir, from.sub(%r{/\z}, "") + ".html")
  next if File.exist?(file) || File.exist?(File.join(dir, from, "index.html"))
  FileUtils.mkdir_p(File.dirname(file))
  File.write(file, <<~HTML)
    <!DOCTYPE html>
    <html lang="de"><head><meta charset="utf-8"><title>Weiterleitung</title>
    <link rel="canonical" href="#{target}"><meta http-equiv="refresh" content="0; url=#{target}">
    </head><body><a href="#{target}">#{target}</a></body></html>
  HTML
  count += 1
end
puts "wrote #{count} redirect pages"
