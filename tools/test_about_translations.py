"""Check product names in the About screen, including translation templates."""
import unittest
from pathlib import Path


LANGUAGES = Path(__file__).resolve().parents[1] / "game" / "languages"
PRODUCT = "UltraStar Community Edition"
KEYS = {"SING_ABOUT_DESC", "ABOUT_MAIN_DESC", "ABOUT_OVERVIEW"}


def about_entries(path):
    for number, line in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), 1):
        key, _, value = line.strip().partition("=")
        todo = key.startswith(";TODO:")
        key = key.removeprefix(";TODO:").strip().upper()
        if key in KEYS:
            yield number, key, value.strip(), todo


class AboutTranslationTests(unittest.TestCase):
    def test_portuguese_about_is_complete(self):
        active = {key for _, key, value, todo in about_entries(LANGUAGES / "Portuguese.ini")
                  if value and not todo}
        self.assertEqual(active, KEYS)

    def test_product_name(self):
        english = {key: value for _, key, value, todo in about_entries(LANGUAGES / "English.ini")
                   if not todo}
        self.assertEqual(english.keys(), KEYS)
        for path in LANGUAGES.glob("*.ini"):
            for number, key, value, todo in about_entries(path):
                with self.subTest(file=path.name, line=number, key=key):
                    if todo:
                        self.assertEqual(value, english[key])
                    elif key == "ABOUT_MAIN_DESC":
                        self.assertEqual(value, PRODUCT)
                    else:
                        self.assertIn(PRODUCT, value)


if __name__ == "__main__":
    unittest.main()
