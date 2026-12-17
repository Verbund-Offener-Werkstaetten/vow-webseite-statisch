# frozen_string_literal: true

# Build-time logic that the CakePHP site did per request:
# - hides posts scheduled for the future (rebuild daily, see .github/workflows)
# - language toggle links and English fallback pages ("not translated yet")
# - blog lists with pagination (?page=N is mapped by nginx.conf), blog pages, press area
# - home page, workshop search, tags, RSS feed and /api/workshops
#
# URLs are exactly the ones the old routes produced, see the export command
# src/Command/JekyllExportCommand.php in the vow-website repository.

require "json"
require "time"
require "cgi"
require "uri"

module Vow
  PER_PAGE = 30
  BLOG_DETAIL_PER_PAGE = 150
  # BLOGS_MEDIENECHO, BLOGS_PRESSESERVICE (getBlogIdsForPressebereichBlog)
  PRESS_BLOGS = %w[medienecho presseservice].freeze
  # plus BLOGS_PUBLIKATIONEN (getBlogIdsWithOwnDetailPage): not in the main blog list
  OWN_PAGE_BLOGS = %w[medienecho presseservice publikationen].freeze
  # config/routes.php: /blog/{blogUrl}
  BLOG_DETAIL_URLS = %w[medienecho presseservice publikationen dingdesmonats explore cowiki neues explore-update].freeze
  MONTHS = {
    "de" => %w[Januar Februar März April Mai Juni Juli August September Oktober November Dezember],
    "en" => %w[January February March April May June July August September October November December],
  }.freeze
  FALLBACK_NOTICE = {
    "seiten" => "The english translation of this page is not available yet.",
    "beitraege" => "The english translation of this post is not available yet.",
  }.freeze
  EN_PREFIX = { "seiten" => "/en/page/", "beitraege" => "/en/post-english/" }.freeze
  DEFAULT_WORKSHOP_IMAGE = "/img/redesign/avatar/workshop-default.png"

  def self.time(value)
    return nil if value.nil? || value.to_s.strip.empty?
    return value if value.is_a?(Time)
    return value.to_time if value.respond_to?(:to_time)
    Time.parse(value.to_s)
  rescue ArgumentError
    nil
  end

  # MyTimeHelper::formatToDateLong ("dd. MMMM y")
  def self.date_long(value, lang)
    t = time(value)
    return "" unless t
    format("%02d. %s %d", t.day, MONTHS.fetch(lang, MONTHS["de"])[t.month - 1], t.year)
  end

  # PHP strip_tags (approximation) + Cake Text::truncate($text, 160) as in element/post.php
  def self.excerpt(html, length = 160, ellipsis = "...")
    text = html.to_s.gsub(/<[^>]*>/m, "")
    return text if text.length <= length
    text[0, length - ellipsis.length] + ellipsis
  end

  # templates/element/post/meta.php
  def self.post_meta(doc_data, lang)
    parts = [date_long(doc_data["publish"], lang)]
    parts << "von #{doc_data['author'].to_s.strip}" unless doc_data["author"].to_s.empty?
    parts << doc_data["city"] unless doc_data["city"].to_s.empty?
    parts.join(" | ")
  end

  def self.urlencode(value)
    URI.encode_www_form_component(value.to_s)
  end

  class Generator < Jekyll::Generator
    safe true
    priority :high

    def generate(site)
      @site = site
      @blogs = (site.data["blogs"] || []).to_h { |b| [b["url"], b] }
      @countries = (site.data["countries"] || []).to_h { |c| [c["code"], c] }
      @categories = site.data["categories"] || []

      drop_scheduled_posts
      link_translations("seiten")
      link_translations("beitraege")
      set_defaults

      lists
      tags
      workshop_search
      api_workshops
      feed
    end

    private

    def docs(label)
      @site.collections[label].docs
    end

    def now
      @site.time
    end

    def page(permalink, layout, data = {}, content = "", name = "index.html")
      p = Jekyll::PageWithoutAFile.new(@site, @site.source, "", name)
      p.data.merge!(data)
      p.data["layout"] = layout
      p.data["permalink"] = permalink
      p.data["current_url"] ||= permalink
      p.content = content
      @site.pages << p
      p
    end

    # PostsController::detail shows posts with DATE(publish) <= today;
    # lists additionally need publish < NOW() (see #published?)
    def drop_scheduled_posts
      docs("beitraege").reject! do |d|
        t = Vow.time(d.data["publish"])
        t.nil? || t.to_date > now.to_date
      end
    end

    def published?(doc)
      t = Vow.time(doc.data["publish"])
      t && t < now
    end

    def default_en_url(label, doc)
      Vow::EN_PREFIX[label] + doc.data["slug"].to_s
    end

    # language toggle (AppController::setLanguageToggleLinksWithEntity) and the English
    # fallback URLs that show the German text with a notice and a canonical link
    def link_translations(label)
      by_uid = Hash.new { |h, k| h[k] = {} }
      docs(label).each { |d| by_uid[d.data["uid"]][d.data["lang"] || "de"] = d }

      by_uid.each_value do |versions|
        de = versions["de"]
        en = versions["en"]
        next unless de

        fallbacks = Array(de.data["en_fallback_permalinks"])
        fallbacks = [default_en_url(label, de)] if fallbacks.empty?
        fallbacks -= [en.url] if en

        de.data["alt_urls"] = { "de" => de.url, "en" => en ? en.url : fallbacks.last }
        de.data["en_url_for_lists"] = en ? en.url : fallbacks.first
        if en
          en.data["alt_urls"] = { "de" => de.url, "en" => en.url }
          en.data["source_doc"] = de
        end

        fallbacks.each do |url|
          data = de.data.reject { |k, _| %w[permalink alt_urls en_fallback_permalinks layout collection categories tags date excerpt draft ext lang slug].include?(k) }
          page(url, de.data["layout"], data.merge(
            "lang" => "en",
            "canonical" => de.url,
            "flash" => Vow::FALLBACK_NOTICE[label],
            "alt_urls" => { "de" => de.url, "en" => url },
            "edit_path" => de.relative_path,
            "render_with_liquid" => false,
            "body_class" => body_class_for(label, de),
            "collection_label" => label,
          ), de.content)
        end
      end
    end

    def body_class_for(label, doc)
      case label
      when "seiten" then "pages detail #{doc.data['slug']}"
      when "beitraege" then "posts detail"
      when "werkstaetten" then "workshops detail"
      when "profile" then "users public-profile"
      end
    end

    def set_defaults
      %w[seiten beitraege werkstaetten profile].each do |label|
        docs(label).each do |d|
          d.data["lang"] ||= "de"
          d.data["alt_urls"] ||= { "de" => "/de", "en" => "/en" }
          d.data["body_class"] ||= body_class_for(label, d)
          d.data["edit_path"] ||= d.relative_path
          d.data["collection_label"] = label
          d.data["current_url"] = d.url
        end
      end
    end

    # ---------------------------------------------------------------- post lists

    def blog(url)
      @blogs[url] || { "url" => url, "name" => url }
    end

    # a post as it appears in a list for the given language: the English translation
    # if there is one, otherwise the German post linked via its English fallback URL
    def card(de_doc, lang)
      doc = de_doc
      url = de_doc.url
      if lang == "en"
        en = docs("beitraege").find { |d| d.data["lang"] == "en" && d.data["uid"] == de_doc.data["uid"] }
        doc = en || de_doc
        url = en ? en.url : de_doc.data["en_url_for_lists"]
      end
      b = blog(de_doc.data["blog"])
      {
        "url" => url,
        "title" => doc.data["title"],
        "blog_url" => b["url"],
        "blog_name" => b["name"],
        "image_thumb" => de_doc.data["image_thumb"],
        "image_alt_text" => de_doc.data["image_alt_text"].to_s,
        "meta" => Vow.post_meta(de_doc.data, lang),
        "excerpt" => Vow.excerpt(doc.content),
      }
    end

    def german_posts
      @german_posts ||= docs("beitraege")
        .select { |d| d.data["lang"] == "de" && published?(d) }
        .sort_by { |d| Vow.time(d.data["publish"]) }
        .reverse
    end

    # Cake's paginator: page 1 has no ?page, other pages use ?page=N; nginx maps
    # ?page=N to /_paged<base>/N so the old URLs keep working
    def paginated(base, layout, posts, per_page, lang, data)
      pages = [(posts.size.to_f / per_page).ceil, 1].max
      (1..pages).each do |n|
        slice = posts[(n - 1) * per_page, per_page] || []
        cards = slice.map { |d| card(d, lang) }
        filter = { "all" => "Alle" }
        cards.each { |c| filter[c["blog_url"]] = c["blog_name"] }
        current = n == 1 ? base : "#{base}?page=#{n}"
        page_data = data.merge(
          "lang" => lang,
          "cards" => cards,
          "blog_filter" => filter.sort.to_h,
          "pagination" => pagination(base, n, pages),
          "current_url" => current,
          "alt_urls" => data.fetch("alt_urls", {}).merge(lang => current),
        )
        page(base, layout, page_data) if n == 1
        page("/_paged#{base}/#{n}", layout, page_data)
      end
    end

    def pagination(base, current, pages)
      return nil if pages <= 1
      url = ->(n) { n == 1 ? base : "#{base}?page=#{n}" }
      first = [current - 3, 1].max
      last = [first + 6, pages].min
      first = [last - 6, 1].max
      {
        "first" => current > 1 ? url.call(1) : nil,
        "prev" => current > 1 ? url.call(current - 1) : nil,
        "next" => current < pages ? url.call(current + 1) : nil,
        "last" => current < pages ? url.call(pages) : nil,
        "numbers" => (first..last).map { |n| { "n" => n, "url" => url.call(n), "current" => n == current } },
      }
    end

    def lists
      main_blog = german_posts.reject { |d| Vow::OWN_PAGE_BLOGS.include?(d.data["blog"]) }

      { "de" => "/de", "en" => "/en" }.each do |lang, home|
        page(home, "home", {
          "lang" => lang,
          "title" => @site.data.dig("strings", lang, "Freiraum zum Selbermachen"),
          "body_class" => "pages home",
          "show_slider" => true,
          "cards" => main_blog.first(3).map { |d| card(d, lang) },
        })
        if main_blog.any?
          paginated("/#{lang}/blog", "beitragsliste", main_blog, Vow::PER_PAGE, lang, {
            "title" => "Blog",
            "body_class" => "posts blog",
            "show_filter" => true,
            "alt_urls" => { "de" => "/de/blog", "en" => "/en/blog" },
          })
        end
      end

      press = german_posts.select { |d| Vow::PRESS_BLOGS.include?(d.data["blog"]) }
      if press.any?
        paginated("/pressebereich", "beitragsliste", press, Vow::PER_PAGE, "de", {
          "title" => "Pressebereich",
          "body_class" => "posts pressebereich",
          "show_filter" => true,
          "alt_urls" => { "de" => "/pressebereich", "en" => "/en/blog" },
        })
      end

      Vow::BLOG_DETAIL_URLS.each do |blog_url|
        next unless @blogs.key?(blog_url)
        posts = german_posts.select { |d| d.data["blog"] == blog_url }
        paginated("/blog/#{blog_url}", "beitragsliste", posts, Vow::BLOG_DETAIL_PER_PAGE, "de", {
          "title" => blog(blog_url)["name"],
          "body_class" => "blogs detail",
          "show_filter" => false,
          "main_blog_url" => Vow::PRESS_BLOGS.include?(blog_url) ? "/pressebereich" : "/blog",
          "alt_urls" => { "de" => "/blog/#{blog_url}", "en" => "/en/blog" },
        })
      end
    end

    # ---------------------------------------------------------------- tags

    def tags
      counts = Hash.new { |h, k| h[k] = { "workshops" => [], "users" => [] } }
      (@site.data["tags"] || []).each { |t| counts[t["name"]] }
      docs("werkstaetten").each do |d|
        Array(d.data["tag_list"]).each { |t| counts[t["name"]]["workshops"] << d if t["active"] }
      end
      docs("profile").each do |d|
        Array(d.data["tag_list"]).each { |t| counts[t["name"]]["users"] << d if t["active"] }
      end

      letters = Hash.new { |h, k| h[k] = [] }
      counts.keys.sort.each do |name|
        page("/tag/#{Vow.urlencode(name)}", "tag", {
          "title" => name, "tag" => name, "body_class" => "tags detail",
        })
        count = counts[name]["workshops"].size + counts[name]["users"].size
        next if count.zero?
        css = if count > 20 then "tag-50" elsif count > 10 then "tag-40" elsif count > 5 then "tag-30"
              elsif count > 2 then "tag-20" else "tag-10" end
        letters[name[0].upcase] << { "name" => name, "url" => "/tag/#{Vow.urlencode(name)}", "class" => css }
      end
      page("/tags", "tags", {
        "title" => "Tags", "body_class" => "tags all",
        "letters" => letters.map { |l, t| { "letter" => l, "tags" => t } },
        "tag_count" => letters.values.sum(&:size),
      })
    end

    # ---------------------------------------------------------------- workshops

    def workshop_categories(doc)
      ids = Array(doc.data["category_ids"])
      @categories.select { |c| c["type"] == "workshops" && ids.include?(c["id"]) }
    end

    # WorkshopsTable::prepareWorkshopForMap
    def map_entry(doc)
      d = doc.data
      {
        "name" => d["title"], "img" => d["image"] || Vow::DEFAULT_WORKSHOP_IMAGE, "uid" => d["uid"],
        "url" => d["slug"], "lat" => d["lat"], "lng" => d["lng"], "street" => d["street"],
        "zip" => d["zip"], "city" => d["city"], "web" => d["website"],
        "country" => @countries.dig(d["country"], "name_de") || "",
        "cats" => workshop_categories(doc).map { |c| c["id"] },
        "aai" => d["additional_address_info"].to_s, "icm" => d["is_club_member"] ? 1 : 0,
        "street_nr" => d["street_number"].to_s,
      }
    end

    def workshop_search
      workshops = docs("werkstaetten").sort_by { |d| d.data["title"].to_s }
      map = workshops.map { |d| map_entry(d) }
      categories = @categories.select { |c| c["type"] == "workshops" }
        .sort_by { |c| c["name"].downcase }
      dropdown = categories.to_h { |c| [c["id"].to_s, c["name"]] }

      workshops.each do |d|
        d.data["map_json"] = JSON.generate([map_entry(d)])
        d.data["workshop_categories"] = workshop_categories(d)
        d.data["country_name"] = @countries.dig(d.data["country"], "name_de")
        d.data["crew_profiles"] = Array(d.data["crew"]).filter_map { |uid| docs("profile").find { |p| p.data["uid"] == uid } }
      end
      docs("profile").each do |p|
        p.data["country_name"] = @countries.dig(p.data["country"], "name_de")
        p.data["user_categories"] = @categories.select { |c| Array(p.data["category_ids"]).include?(c["id"]) }
        p.data["active_workshops"] = Array(p.data["workshops"])
          .filter_map { |uid| workshops.find { |w| w.data["uid"] == uid } }
          .sort_by { |w| w.data["title"].to_s }
          .map { |w| { "url" => w.url, "title" => w.data["title"], "image" => w.data["image_thumb_128"],
                       "image_alt_text" => w.data["image_alt_text"], "street" => w.data["street"],
                       "street_number" => w.data["street_number"], "zip" => w.data["zip"], "city" => w.data["city"],
                       "categories" => workshop_categories(w).first(5) } }
      end

      { "de" => "/de/werkstatt-suche", "en" => "/en/workshop-search" }.each do |lang, url|
        page(url, "werkstatt_suche", {
          "lang" => lang, "title" => "Werkstatt-Suche", "body_class" => "workshops search",
          "map_json" => JSON.generate(map), "categories_json" => JSON.generate(dropdown),
          "categories" => categories,
          "alt_urls" => { "de" => "/de/werkstatt-suche", "en" => "/en/workshop-search" },
        })
      end
    end

    # WorkshopsController::getWorkshopsForHyperModeWebsite
    def api_workshops
      base = @site.config["url"]
      list = docs("werkstaetten").sort_by { |d| Vow.time(d.data["created"]) || Time.at(0) }.reverse.map do |d|
        {
          "name" => d.data["title"], "city" => d.data["city"], "url" => base + d.url,
          "image" => base + (d.data["image"] || Vow::DEFAULT_WORKSHOP_IMAGE),
          "hasOwnLogo" => !d.data["image"].nil?,
          "categories" => workshop_categories(d).map { |c| c["name"] }.sort,
        }
      end
      page("/api/workshops", nil, {}, JSON.generate({ "workshops" => list }), "workshops.json")
    end

    # BlogsController::feed + templates/Blogs/rss/feed.php
    def feed
      base = @site.config["url"]
      items = german_posts.first(30).map do |d|
        link = base + d.url
        text = d.content.to_s.gsub(/<[^>]*>/m, "")
        text = text.length > 400 ? text[0, 399] + "…" : text
        created = Vow.time(d.data["created"]) || Vow.time(d.data["publish"])
        enclosure = ""
        if d.data["image"]
          file = File.join(@site.source, d.data["image"])
          if File.file?(file)
            type = { ".png" => "image/png", ".gif" => "image/gif", ".webp" => "image/webp" }.fetch(File.extname(file).downcase, "image/jpeg")
            enclosure = %(\n      <enclosure url="#{CGI.escapeHTML(base + d.data['image'])}" length="#{File.size(file)}" type="#{type}"/>)
          end
        end
        <<~XML.chomp
              <item>
                <title>#{CGI.escapeHTML(d.data['title'].to_s)}</title>
                <link>#{CGI.escapeHTML(link)}</link>
                <guid>#{CGI.escapeHTML(link)}</guid>
                <description>#{CGI.escapeHTML(text)}</description>
                <pubDate>#{created ? created.rfc2822 : ''}</pubDate>#{enclosure}
              </item>
        XML
      end
      xml = <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <link>#{base}/</link>
            <title/>
            <description/>
        #{items.join("\n")}
          </channel>
        </rss>
      XML
      page("/feed.rss", nil, {}, xml, "feed.rss")
    end
  end

  module Filters
    # StringComponent::hide_email: the address is only assembled by JavaScript
    def vow_hide_email(email, as_link = true)
      email = email.to_s
      return "" if email.empty?
      charset = "+-.0123456789@ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz"
      key = charset.chars.shuffle.join
      cipher = email.chars.map { |c| (i = charset.index(c)) ? key[i] : c }.join
      id = "e#{rand(1..999_999_999)}"
      tag = as_link ? '<a href=\\"mailto:"+d+"\\">"+d+"</a>' : '<span>"+d+"</span>'
      script = %(var a="#{key}";var b=a.split("").sort().join("");var c="#{cipher}";var d="";) +
               %(for(var e=0;e<c.length;e++)d+=b.charAt(a.indexOf(c.charAt(e)));) +
               %(document.getElementById("#{id}").innerHTML="#{tag}";)
      %(<span id="#{id}">[javascript protected email address]</span><script type="text/javascript">/*<![CDATA[*/eval(#{script.to_json})/*]]>*/</script>)
    end

    # icon for a social media entry, if the old site has one
    def vow_social_icon(name, suffix = "")
      key = name.to_s.downcase.gsub(/[^a-z]/, "")
      path = "/img/redesign/social-media/#{key}#{suffix}.png"
      site = @context.registers[:site]
      File.file?(File.join(site.source, path)) ? path : nil
    end

    # cache busting like AssetCompress/Html helper timestamps
    def vow_asset(path)
      site = @context.registers[:site]
      file = File.join(site.source, path.to_s.split("?").first)
      url = File.file?(file) ? "#{path}?#{File.mtime(file).to_i}" : path.to_s
      # baseurl is set when the site is served from a sub path (GitHub Pages project site);
      # these URLs end up in JavaScript strings that scripts/prefix-paths.rb cannot see
      url.start_with?("/") && !url.start_with?("//") ? "#{site.baseurl.to_s.chomp("/")}#{url}" : url
    end

    def vow_urlencode(value)
      Vow.urlencode(value)
    end

    def vow_date_long(value, lang = "de")
      Vow.date_long(value, lang)
    end

    def vow_post_meta(data, lang = "de")
      Vow.post_meta(data, lang)
    end

    # templates/element/userSlider.php / public_profile.php name format
    def vow_username(p)
      first = p["firstname"].to_s
      last = p["lastname"].to_s
      nick = p["nick"].to_s
      name = [first, last].reject(&:empty?).join(" ")
      name += ", " if !nick.empty? && !name.empty?
      name + nick
    end
  end
end

Liquid::Template.register_filter(Vow::Filters)
