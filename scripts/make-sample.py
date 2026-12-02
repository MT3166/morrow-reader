#!/usr/bin/env python3
"""Generate the original sample PDF and its actual PDF navigation outline."""
from pathlib import Path
from textwrap import wrap

CHAPTERS = [
    ("The Art of Noticing", "Reading is a way of paying attention.", [
        "A sentence can stop you for any number of reasons. A word feels familiar but lands differently. A phrase carries more than the dictionary gives it. The first thing to do is notice where that happens.",
        "Try this with a page in front of you. Read until you reach a phrase you would like to understand better. Select the words that gave you pause, read their translation, then return to the sentence and read it again.",
        "A good translation makes the next line easier to read. The lines around the selected passage still have something to tell you.",
    ]),
    ("Words in Context", "The surrounding sentence helps a word find its meaning.", [
        "Take the word light. It can describe a room, a bag, or a feeling after a difficult conversation. The surrounding words give the translation its direction.",
        "Begin with the smallest phrase that carries the idea. If the translation feels out of place, select a little more of the sentence and compare the two results.",
    ]),
    ("Reading Across Languages", "Meaning travels with the company a word keeps.", [
        "When you read across languages, some expressions need time to settle. An idiom may sound strange when each of its words is translated on its own.",
        "Try reading the whole paragraph before interpreting an unfamiliar phrase. Then look at how the translation fits the action, the speaker and the tone.",
    ]),
    ("A Practice for Tomorrow", "Return to the page where you stopped.", [
        "Choose a short passage and read it in one sitting. Translate only what you need to keep going. At the end, choose one phrase you would like to remember.",
        "The next day, read the page again. Notice which phrases now feel natural and which ones still invite a closer look.",
    ]),
]


def literal(text):
    return "(" + text.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)") + ")"


def text(x, y, value, font="F1", size=15, color="0.16 0.17 0.19"):
    return f"BT /{font} {size} Tf {color} rg 1 0 0 1 {x} {y} Tm {literal(value)} Tj ET\n"


def page_stream(index, title, sentence, paragraphs):
    contents = text(64, 735, "MORROW READER", "F2", 10, "0.32 0.36 0.40")
    contents += text(455, 735, "Sample document", "F2", 10, "0.32 0.36 0.40")
    contents += "0.78 0.80 0.83 RG 0.7 w 64 718 m 548 718 l S\n"
    contents += text(64, 664, title, "F3", 39)
    if index == 0:
        contents += text(65, 624, "A short guide to reading in another language", "F4", 17, "0.32 0.36 0.40")
    contents += text(65, 562, sentence, size=17)
    y = 526
    for position, paragraph in enumerate(paragraphs):
        if index == 0 and position == 1:
            contents += text(65, y, "A small practice", "F3", 21)
            y -= 31
        for line in wrap(paragraph, width=76, break_long_words=False, break_on_hyphens=False):
            contents += text(65, y, line, size=15.5)
            y -= 23
        y -= 20
    contents += "0.78 0.80 0.83 RG 0.7 w 64 61 m 548 61 l S\n"
    contents += text(65, 40, "Reading Sample", "F2", 10, "0.32 0.36 0.40")
    contents += text(538, 40, str(index + 1), "F2", 10, "0.32 0.36 0.40")
    return contents.encode("ascii")


def generate():
    page_ids = [8, 10, 12, 14]
    outline_ids = [16, 17, 18, 19]
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R /Outlines 7 0 R >>",
        b"<< /Type /Pages /Kids [8 0 R 10 0 R 12 0 R 14 0 R] /Count 4 >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman /Encoding /WinAnsiEncoding >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Times-Bold /Encoding /WinAnsiEncoding >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Times-Italic /Encoding /WinAnsiEncoding >>",
        b"<< /Type /Outlines /Count 5 /First 16 0 R /Last 19 0 R >>",
    ]
    for i, chapter in enumerate(CHAPTERS):
        drawing = page_stream(i, *chapter)
        objects.append(f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R /F2 4 0 R /F3 5 0 R /F4 6 0 R >> >> /Contents {page_ids[i] + 1} 0 R >>".encode())
        objects.append(f"<< /Length {len(drawing)} >>\nstream\n".encode() + drawing + b"endstream")
    for i, (title, *_) in enumerate(CHAPTERS):
        previous = f"/Prev {outline_ids[i-1]} 0 R" if i else "/First 20 0 R /Last 20 0 R /Count 1"
        following = f"/Next {outline_ids[i+1]} 0 R" if i < 3 else ""
        objects.append(f"<< /Title {literal(title)} /Parent 7 0 R /Dest [{page_ids[i]} 0 R /Fit] {previous} {following} >>".encode())
    objects.append(b"<< /Title (A small practice) /Parent 16 0 R /Dest [8 0 R /XYZ 65 460 null] >>")
    result = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for index, obj in enumerate(objects, 1):
        offsets.append(len(result))
        result.extend(f"{index} 0 obj\n".encode() + obj + b"\nendobj\n")
    xref = len(result)
    result.extend(f"xref\n0 {len(offsets)}\n0000000000 65535 f \n".encode())
    for offset in offsets[1:]:
        result.extend(f"{offset:010d} 00000 n \n".encode())
    result.extend(f"trailer\n<< /Size {len(offsets)} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode())
    return result


if __name__ == "__main__":
    target = Path(__file__).resolve().parents[1] / "Sources/MorrowReader/Resources/Reading Sample.pdf"
    target.write_bytes(generate())
