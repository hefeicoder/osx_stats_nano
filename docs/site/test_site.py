"""Check the generated site as served under the GitHub Pages project path."""
import json
import re
import unittest
from html.parser import HTMLParser
from urllib.parse import urljoin, urlparse
from xml.etree import ElementTree

from build import BASE, OUT, RAW, ROOT

HOME_LANGUAGES = {"en": BASE, "zh-CN": BASE + "zh/", "ja": BASE + "ja/"}


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.ids = set()
        self.links = []
        self.canonicals = []
        self.lang = None
        self.alternates = {}
        self.languages = {}
        self.meta = {}
        self.tags = []
        self.source = path.read_text()
        self.feed(self.source)
        self.close()

    def handle_starttag(self, tag, attrs):
        self.tags.append(tag)
        attrs = dict(attrs)
        if 'id' in attrs:
            self.ids.add(attrs['id'])
        if tag == "html":
            self.lang = attrs["lang"]
        if tag == "link" and attrs.get("rel") == "alternate":
            self.alternates[attrs["hreflang"]] = attrs["href"]
        if tag == "a" and "hreflang" in attrs:
            self.languages[attrs["hreflang"]] = attrs["href"]
        if tag == "link" and attrs.get("rel") == "canonical":
            self.canonicals.append(attrs["href"])
        if tag == "meta":
            self.meta[attrs.get("name") or attrs.get("property")] = attrs.get("content")
        if tag in ("a", "link", "img", "script", "use"):
            link = attrs.get("src") or attrs.get("href")
            if link:
                self.links.append(link)


class SiteTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pages = {BASE + path: Page(OUT / path / "index.html")
                     for path in ("", "zh/", "ja/", "compare/stats/", "benchmarks/", "install/")}

    def test_search_metadata(self):
        sitemap = ElementTree.parse(OUT / "sitemap.xml")
        self.assertCountEqual([loc.text for loc in sitemap.findall(".//{*}loc")], self.pages)
        titles, descriptions = set(), set()
        for url, page in self.pages.items():
            self.assertEqual(page.canonicals, [url])
            self.assertEqual(page.tags.count("h1"), 1)
            self.assertEqual(page.meta["og:url"], url)
            self.assertIn("<title>" + page.meta["og:title"] + "</title>", page.source)
            self.assertTrue(page.meta["description"])
            self.assertEqual(page.meta["description"], page.meta["og:description"])
            titles.add(page.meta["og:title"])
            descriptions.add(page.meta["description"])
        self.assertEqual(len(titles), len(self.pages))
        self.assertEqual(len(descriptions), len(self.pages))

    def test_homepage_languages(self):
        for url, page in self.pages.items():
            with self.subTest(url=url):
                if url not in HOME_LANGUAGES.values():
                    self.assertEqual(page.lang, "en")
                    self.assertFalse(page.alternates)
                    self.assertFalse(page.languages)
                    continue
                self.assertEqual(HOME_LANGUAGES[page.lang], url)
                self.assertEqual(page.alternates, {**HOME_LANGUAGES, "x-default": BASE})
                self.assertEqual({code: urljoin(url, href) for code, href in page.languages.items()},
                                 HOME_LANGUAGES)
                app = page.source.split('<script type="application/ld+json">')[1].split('</script>')[0]
                self.assertEqual(json.loads(app)["url"], url)
                self.assertNotRegex(page.source, r"\$[a-z_]+|\*\*|\]\([a-z_]+\)")
                self.assertTrue(page.meta["google-site-verification"])
                self.assertTrue(page.meta["msvalidate.01"])

    def test_translated_content(self):
        for lang, phrase in (("zh-CN", "超轻量级"), ("ja", "超軽量")):
            url = HOME_LANGUAGES[lang]
            page = self.pages[url]
            with self.subTest(lang=lang):
                self.assertIn(phrase, page.source.split("<h1>")[1].split("</h1>")[0])
                self.assertEqual(page.tags.count("summary"), 7)
                links = [urljoin(url, ref) for ref in page.links]
                for target in ("install/#homebrew", "install/#dmg", "compare/stats/", "benchmarks/", RAW.name):
                    self.assertIn(BASE + target, links)
                self.assertIn(url + "#layouts", links)

    def test_links_and_assets(self):
        for url, page in self.pages.items():
            for ref in page.links + [page.meta["og:image"]]:
                target = urlparse(urljoin(url, ref))
                if target.netloc != urlparse(BASE).netloc:
                    self.assertTrue(ref.startswith("https://"), ref)
                    continue
                self.assertTrue(target.path.startswith(urlparse(BASE).path), ref)
                address = target._replace(fragment="").geturl()
                if address in self.pages:
                    if target.fragment:
                        self.assertIn(target.fragment, self.pages[address].ids, ref)
                else:
                    self.assertTrue((OUT / address[len(BASE):]).is_file(), ref)

    def test_homebrew_install(self):
        readme = (ROOT / "README.md").read_text()
        install = self.pages[BASE + "install/"].source
        command = "brew install hefeicoder/tap/osx-stats-nano"
        self.assertIn("```bash\n" + command + "\n```", readme)
        self.assertIn("<pre><code>" + command + "</code></pre>", install)
        for doc in (readme, install):
            self.assertNotIn("hefeicoder/nano", doc)
            self.assertIn("brew upgrade hefeicoder/tap/osx-stats-nano", doc)
            self.assertIn("brew uninstall hefeicoder/tap/osx-stats-nano", doc)

    def test_layout_preview_and_guide(self):
        guide = self.pages[BASE + "install/"].source
        readme = (ROOT / "README.md").read_text()
        layouts = [("Compact rings", 106), ("Mini bars", 74), ("One icon", 24), ("Classic", 189)]
        for url in HOME_LANGUAGES.values():
            home = self.pages[url]
            self.assertEqual(home.tags.count("option"), len(layouts))
            self.assertIn("selected>Compact rings · 106 pt</option>", home.source)
            for name, width in layouts:
                self.assertIn(f">{name} · {width} pt</option>", home.source)
        for name, _ in layouts:
            self.assertIn(name, guide)
            self.assertIn(name, readme)
        self.assertNotIn("#configuration", guide)

    def test_layout_comparison_follows_benchmarks(self):
        home = self.pages[BASE].source
        readme = (ROOT / "README.md").read_text()
        headings = ["How lightweight is Nano?", "Four menu bar layouts"]
        self.assertEqual(re.findall(r"^## (.+)$", readme, re.MULTILINE)[:2], headings)
        self.assertEqual(re.findall(r"<h2>(.*?)</h2>", home)[:2], headings)
        self.assertIn('src="docs/screenshots/layouts.png"', readme)
        self.assertIn('src="./layouts.png"', home)
        self.assertEqual((OUT / "layouts.png").read_bytes(),
                         (ROOT / "docs/screenshots/layouts.png").read_bytes())

    def test_published_benchmark(self):
        self.assertEqual((OUT / RAW.name).read_bytes(), RAW.read_bytes())
        for url in HOME_LANGUAGES.values():
            home = self.pages[url]
            body = home.source.split("<body>", 1)[1]
            for claim in ("79%", "60%", "81%", "0.41%", "13.7 MiB", "Nano 1.0.12", "Stats 3.1.4"):
                self.assertIn(claim, body)
            for claim in ("0.41%", "13.7 MiB", "M1 Max"):
                self.assertIn(claim, home.meta["description"])
        self.assertEqual(self.pages[BASE + "benchmarks/"].tags.count("tr"), 7)


if __name__ == "__main__":
    unittest.main()
