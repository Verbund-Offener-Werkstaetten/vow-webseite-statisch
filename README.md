# offene-werkstaetten.org

Website of the Verbund Offener Werkstätten as a static [Jekyll](https://jekyllrb.com/) site.
All content is in this repository; changes are proposed as pull requests (see [CONTRIBUTING.md](CONTRIBUTING.md)).

It replaces the CakePHP platform (repository `vow-website`).
Every URL of the old site stays valid: content keeps its old permalink, the old redirects are in
[`nginx.conf`](nginx.conf), and the old member area URLs point to a page explaining the new workflow.

## Content

| Folder | What | URL |
|--------|------|-----|
| `_seiten/` | pages (`<slug>.html`, English translation `<slug>.en.html`) | `/de/seite/<slug>`, `/en/page/<slug>` |
| `_beitraege/` | blog posts; `blog:` is one of `_data/blogs.json`, `publish:` controls when it appears | `/de/post/<slug>`, `/en/post-english/<slug>` |
| `_werkstaetten/` | workshops | `/werkstatt/<slug>` |
| `_profile/` | public profiles | `/users/profile/<uid>` |
| `_data/` | blogs, categories, countries, tags, navigation, UI strings | |
| `files/`, `img/`, … | uploads and static assets, same paths as before | |

Generated at build time by [`_plugins/vow.rb`](_plugins/vow.rb): home pages, blog lists with pagination
(`?page=N`), `/blog/<blog>`, `/pressebereich`, `/tags`, `/tag/<name>`, the workshop search, `/feed.rss`,
`/api/workshops`, and the English fallback pages (`/en/...` for untranslated content shows the German text
with a notice, as before).

Posts with a future `publish` date are left out until a build after that date. The GitHub Actions workflow
rebuilds daily for that reason.

## Local preview

```bash
docker compose up --build      # builds with Jekyll, serves _site with nginx.conf
open http://localhost:8114
```

Without Docker: Ruby 3.x, `bundle install`, `bundle exec jekyll build`. `jekyll serve` works for content
editing, but only nginx handles the old redirects, `?page=N` and `/api/workshops`.

## Migration from the CakePHP platform

```bash
# in vow-website (needs database and Keycloak access)
docker compose exec php-fpm bin/cake jekyll_export
# here
scripts/import-from-cakephp.sh ../vow-website
scripts/check-urls.py --old http://localhost:8111 --new http://localhost:8114
```

`check-urls.py` crawls the old site and checks that every URL it finds answers the same way on the new one.

## License

Code (layouts, plugin, scripts): to be decided. Text content: to be decided (see [LICENSE.md](LICENSE.md)).
Uploaded images remain with their uploaders unless stated otherwise.
