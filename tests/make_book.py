"""Makes an omnibus EPUB: a black main cover, then the covers of the books inside:
page 2 red, page 3 blue (larger than the screen), page 4 green (wrapped in SVG), then text."""
import struct
import sys
import zipfile
import zlib


def png(w, h, rgb):
    """A 4x6 checkerboard of the given color and white."""
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))

    def row(y):
        return b"\0" + b"".join(bytes(rgb) if (x * 4 // w + y * 6 // h) % 2 else b"\xff\xff\xff" for x in range(w))

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"".join(row(y) for y in range(h)))) + chunk(b"IEND", b""))


def page(body):
    return ('<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>t</title>'
            "<style>body{margin:0;padding:0} img{width:100%}</style></head><body>" + body + "</body></html>")


IMAGES = {
    "main": png(600, 900, (0, 0, 0)),
    "red": png(600, 900, (200, 30, 30)),
    "blue": png(1800, 2700, (30, 30, 200)),
    "green": png(600, 900, (30, 160, 30)),
}
PAGES = {
    "p1": page('<img src="main.png"/>'),
    "p2": page('<img src="red.png"/>'),
    "p3": page('<img src="blue.png"/>'),
    "p4": page('<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="100%" '
               'height="100%" viewBox="0 0 600 900"><image width="600" height="900" xlink:href="green.png"/></svg>'),
    "p5": page("<p>" + "Some text to press on here. " * 200 + "</p>"),
}

with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("mimetype", "application/epub+zip")
    z.writestr("META-INF/container.xml",
               '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
               '<rootfile full-path="c.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
    z.writestr("c.opf",
               '<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="i">'
               '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Omnibus</dc:title>'
               '<dc:language>en</dc:language><dc:identifier id="i">x</dc:identifier><meta name="cover" content="main"/>'
               "</metadata><manifest>"
               + "".join(f'<item id="{k}" href="{k}.png" media-type="image/png"/>' for k in IMAGES)
               + "".join(f'<item id="{k}" href="{k}.xhtml" media-type="application/xhtml+xml"/>' for k in PAGES)
               + "</manifest><spine>" + "".join(f'<itemref idref="{k}"/>' for k in PAGES) + "</spine></package>")
    for name, data in IMAGES.items():
        z.writestr(name + ".png", data)
    for name, data in PAGES.items():
        z.writestr(name + ".xhtml", data)
