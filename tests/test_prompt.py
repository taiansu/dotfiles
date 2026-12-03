"""Render real zsh themes without loading user rc files or starting gitstatusd."""
from datetime import datetime, timezone
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
ZSH = shutil.which("zsh")
THEMES = ("default", "pure", "bracketed", "nerd-font", "jetpack", "tokyo-night")
ANSI = re.compile(r"\x1b\[[0-9;]*m")
SCRIPT = r'''
source "$DOTFILES_ROOT/home/dot-config/zsh/prompt-engine.zsh"
PROMPT_GIT_REPO=1
PROMPT_GIT_BRANCH=main
source "$DOTFILES_ROOT/prompt-$PROMPT_THEME/dot-config/zsh/prompt.zsh"
print -Pn -- "$PROMPT"
printf '\0'
print -Pn -- "$RPROMPT"
'''


@unittest.skipUnless(ZSH, "zsh is required to render prompt themes")
class PromptRenderingTest(unittest.TestCase):
    def render(self, theme, raw=False, **settings):
        with tempfile.TemporaryDirectory(prefix="prompt-render-") as directory:
            # Keep the displayed hour below ten, independently of the machine's timezone.
            offset = datetime.now(timezone.utc).hour - 3
            env = {
                "HOME": directory, "PATH": "/usr/bin:/bin", "TERM": "xterm-256color",
                "HOMEBREW_PREFIX": directory, "DOTFILES_ROOT": str(ROOT),
                "PROMPT_THEME": theme, "TZ": f"UTC{offset:+d}", "ZSH_BG": "dark",
                **settings,
            }
            result = subprocess.run(
                [ZSH, "-dfi", "-c", SCRIPT], env=env, stdin=subprocess.DEVNULL,
                capture_output=True, text=True, timeout=10, check=True,
            )
            left, right = result.stdout.split("\0")
            if raw:
                return left, right
            return ANSI.sub("", left), ANSI.sub("", right)

    def test_default_theme_follows_background_palette(self):
        expected = {
            # mode: (path, branch/input, clock)
            "dark": ("134;184;201", "198;198;192", "5;246"),
            "light": ("31;110;134", "58;58;54", "2;107;114;128"),
        }
        for mode, (path, branch, clock) in expected.items():
            with self.subTest(mode=mode):
                left, right = self.render("default", raw=True, ZSH_BG=mode)
                self.assertTrue(left.startswith(f"\x1b[38;2;{path}m"))
                self.assertIn(f"\x1b[38;2;{branch}mmain", left)
                self.assertTrue(right.startswith(f"\x1b[38;{clock}m"))

    def test_layout_and_time_are_independent_for_every_theme(self):
        for theme in THEMES:
            for multiline in (False, True):
                for show_time in (False, True):
                    with self.subTest(theme=theme, multiline=multiline, show_time=show_time):
                        left, right = self.render(
                            theme, KAISIAN_PROMPT_MULTILINE=str(multiline).lower(),
                            KAISIAN_PROMPT_SHOW_TIME=str(show_time).lower(),
                        )
                        self.assertEqual(left.count("\n"), int(multiline))
                        self.assertIn("main", left)
                        self.assertNotRegex(left, r"\d{1,2}:\d{2}")
                        if show_time:
                            self.assertRegex(right, r"^0\d:\d{2}:\d{2}$")
                        else:
                            self.assertEqual(right, "")

    def test_native_defaults_and_ssh_indicator_survive(self):
        for theme in THEMES:
            with self.subTest(theme=theme):
                left, right = self.render(theme)
                self.assertEqual(left.count("\n"), 0 if theme == "default" else 1)
                if theme == "tokyo-night":
                    self.assertRegex(left, r" \d{1,2}:\d{2}")
                    self.assertEqual(right, "")
                elif theme in ("default", "jetpack"):
                    self.assertRegex(right, r"\d{1,2}:\d{2}")
                else:
                    self.assertEqual(right, "")
        for theme in ("tokyo-night", "jetpack"):
            with self.subTest(theme=theme, switch_to_single_line=True):
                left, right = self.render(theme, KAISIAN_PROMPT_MULTILINE="false")
                self.assertEqual(left.count("\n"), 0)
                self.assertNotRegex(left, r"\d{1,2}:\d{2}")
                self.assertRegex(right, r"^0\d:\d{2}:\d{2}$")
        _, right = self.render(
            "default", KAISIAN_PROMPT_SHOW_TIME="false", SSH_CLIENT="127.0.0.1 12345 22",
        )
        self.assertEqual(right, "⇄")


PALETTE_SCRIPT = r'''
source "$DOTFILES_ROOT/home/dot-config/zsh/palette.zsh"
print -r -- "mode=${ZSH_PALETTE[mode]}"
for reply in "$@"; do
  if zsh_palette_classify "$reply"; then print -r -- "$REPLY"; else print -r -- none; fi
done
'''


@unittest.skipUnless(ZSH, "zsh is required to load the palette")
class PaletteTest(unittest.TestCase):
    def run_palette(self, *replies, **settings):
        env = {"HOME": "/nonexistent", "PATH": "/usr/bin:/bin", "TERM": "xterm-256color",
               "DOTFILES_ROOT": str(ROOT), **settings}
        result = subprocess.run(
            [ZSH, "-dfi", "-c", PALETTE_SCRIPT, "zsh", *replies], env=env,
            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10, check=True,
        )
        return result.stdout.splitlines()

    def test_zsh_bg_wins_and_unknown_background_falls_back_to_dark(self):
        self.assertEqual(self.run_palette(ZSH_BG="light"), ["mode=light"])
        self.assertEqual(self.run_palette(ZSH_BG="dark"), ["mode=dark"])
        # No tty to query and no override: keep the original dark colors.
        self.assertEqual(self.run_palette(), ["mode=dark"])
        self.assertEqual(self.run_palette(ZSH_BG="sepia"), ["mode=dark"])

    def test_classify_osc11_replies(self):
        cases = {
            "\x1b]11;rgb:fafa/f9f9/f5f5\x1b\\": "light",  # Paseo light theme
            "\x1b]11;rgb:0b0b/0b0b/0b0b\x1b\\": "dark",
            "\x1b]11;rgb:ff/ff/ff\x07": "light",          # 2-digit channels, BEL terminator
            "\x1b]11;rgb:2/2/2\x07": "dark",               # 1-digit channels
            "\x1b]11;rgb:7f7f/7f7f/7f7f\x1b\\": "dark",    # just below mid-gray
            "\x1b]11;rgb:8181/8181/8181\x1b\\": "light",
            "": "none",
            "garbage": "none",
        }
        lines = self.run_palette(*cases, ZSH_BG="dark")
        self.assertEqual(lines[1:], list(cases.values()))


if __name__ == "__main__":
    unittest.main()
