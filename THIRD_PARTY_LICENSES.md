# Third-party assets

The interface icons and brand marks are bundled as unmodified SVG sources in `Resources/IconSources`
and converted to Swift paths by `scripts/svg_to_swift.py`.

| Asset | Source | License |
| :--- | :--- | :--- |
| UI icons (`lucide/`) | Lucide, lucide-static 0.468.0 | ISC (see `Resources/IconSources/lucide/LICENSE`) |
| USB icon (`tabler/usb.svg`) | Tabler Icons 3.26.0 | MIT (see `Resources/IconSources/tabler/LICENSE`) |
| Nikon, Sony, Fujifilm marks (`brands/`) | Simple Icons 13.15.0 | CC0 1.0 |
| Canon, Pentax, Ricoh wordmarks (`brands/`) | Wikimedia Commons (`Canon wordmark.svg`, `Pentax wordmark.svg`, `Ricoh logo.svg`) | Marked public domain on Commons |

Brand names and logos are trademarks of their respective owners. They are used only to identify the
camera brands this tool can read; this project is not affiliated with or endorsed by them.

## exiftool (not bundled)

Reading photo files relies on [exiftool](https://exiftool.org) by Phil Harvey, which the user installs separately
(it is licensed under the same terms as Perl). This project does not redistribute or copy exiftool; it only runs the
user's installed copy as an external program.
