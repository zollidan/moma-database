"""Build the thesis with Pandoc, then apply Word-specific page layout."""

import argparse
from copy import deepcopy
from io import BytesIO
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from docx import Document
from docx.enum.style import WD_STYLE_TYPE
from docx.enum.section import WD_ORIENT, WD_SECTION_START
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.section import Section
from docx.shared import Cm, Mm, Pt, RGBColor
from docx.table import Table
from docx.text.paragraph import Paragraph
import yaml


ROOT = Path(__file__).resolve().parent
TITLE_PAGE = ROOT / "title_page.docx"
REFERENCE = ROOT / "reference.docx"
OUTPUT = ROOT / "dist" / "Курсовая работа — Разработка базы данных музея.docx"
LANDSCAPE_START = "__THESIS_LANDSCAPE_START__"
LANDSCAPE_END = "__THESIS_LANDSCAPE_END__"
WIDE_TABLE = re.compile(r"^Таблица (25|27)\s*[—–-]")
APPENDIX_HEADING = re.compile(r"^Приложение [АБВГДЕЖ]\.")
TOKEN = re.compile(r"\{\{([a-z_]+)\}\}")


def element(tag, **attributes):
    node = OxmlElement(f"w:{tag}")
    for name, value in attributes.items():
        node.set(qn(f"w:{name}"), str(value))
    return node


def set_paper(section, landscape=False):
    section.orientation = WD_ORIENT.LANDSCAPE if landscape else WD_ORIENT.PORTRAIT
    width, height = (297, 210) if landscape else (210, 297)
    section.page_width = Mm(width)
    section.page_height = Mm(height)
    section.left_margin = Mm(30)
    section.right_margin = Mm(15)
    section.top_margin = Mm(20)
    section.bottom_margin = Mm(20)
    section.footer_distance = Mm(10)


def configure_style(doc, name, size=12, *, font="Times New Roman",
                    alignment=WD_ALIGN_PARAGRAPH.LEFT, indent=0,
                    line_spacing=1.5, before=0, after=0, bold=False, keep=False):
    styles = doc.styles
    style = styles[name] if name in styles else styles.add_style(name, WD_STYLE_TYPE.PARAGRAPH)
    if name != "Normal":
        style.base_style = styles["Normal"]
    style.font.name = font
    style.font.size = Pt(size)
    style.font.bold = bold
    style.font.italic = False
    style.font.color.rgb = RGBColor(0, 0, 0)
    props = style.element.get_or_add_rPr()
    fonts = props.get_or_add_rFonts()
    fonts.attrib.clear()
    for slot in ("ascii", "hAnsi", "eastAsia", "cs"):
        fonts.set(qn(f"w:{slot}"), font)
    formatting = style.paragraph_format
    formatting.alignment = alignment
    formatting.first_line_indent = Cm(indent)
    formatting.left_indent = Cm(0)
    formatting.right_indent = Cm(0)
    formatting.line_spacing = line_spacing
    formatting.space_before = Pt(before)
    formatting.space_after = Pt(after)
    formatting.keep_with_next = keep
    formatting.widow_control = True
    formatting.page_break_before = False
    return style


def make_reference(pandoc):
    data = subprocess.run(
        [pandoc, "--print-default-data-file=reference.docx"], check=True,
        capture_output=True,
    ).stdout
    doc = Document(BytesIO(data))
    set_paper(doc.sections[0])
    for name in ("Normal", "Body Text", "First Paragraph"):
        configure_style(doc, name, alignment=WD_ALIGN_PARAGRAPH.JUSTIFY, indent=1)
    center = WD_ALIGN_PARAGRAPH.CENTER
    configure_style(doc, "Heading 1", alignment=center, bold=True, after=12, keep=True)
    for name in ("Heading 2", "Heading 3", "Heading 4"):
        configure_style(doc, name, bold=True, before=12, after=6, keep=True)
    configure_style(doc, "TOC Heading", alignment=center, bold=True, after=12, keep=True)
    # Word's TOC is driven by actual Heading 1/2 paragraphs, not its own heading.
    toc_props = doc.styles["TOC Heading"].element.get_or_add_pPr()
    toc_props.get_or_add_outlineLvl().val = 9
    configure_style(doc, "TOC 1")
    toc2 = configure_style(doc, "TOC 2")
    toc2.paragraph_format.left_indent = Cm(0.7)
    for name in ("Caption", "Image Caption"):
        configure_style(doc, name, alignment=center, line_spacing=1, before=6, after=8)
    configure_style(doc, "Table Caption", alignment=center, line_spacing=1,
                    before=8, after=4, keep=True)
    configure_style(doc, "Table Text", size=11, line_spacing=1.15, after=3)
    configure_style(doc, "Bibliography", alignment=WD_ALIGN_PARAGRAPH.JUSTIFY, after=4)
    source_code = configure_style(doc, "Source Code", size=10, font="Consolas", line_spacing=1)
    source_code.paragraph_format.right_indent = Pt(8)
    configure_style(doc, "Thesis Figure", alignment=center, line_spacing=1, keep=True)
    configure_style(doc, "Footer", alignment=center, line_spacing=1)
    doc.save(REFERENCE)


def make_title_page():
    """Recreate the university's Appendix 2 with replaceable fields."""
    doc = Document()
    set_paper(doc.sections[0])
    configure_style(doc, "Normal", line_spacing=1)
    center = WD_ALIGN_PARAGRAPH.CENTER

    def line(text, *, alignment=center, left=0, before=0, after=0,
             bold=False, size=12, spacing=1):
        paragraph = doc.add_paragraph()
        paragraph.alignment = alignment
        layout = paragraph.paragraph_format
        layout.left_indent = Cm(left)
        layout.space_before = Pt(before)
        layout.space_after = Pt(after)
        layout.line_spacing = spacing
        run = paragraph.add_run(text)
        run.font.name = "Times New Roman"
        run.font.size = Pt(size)
        run.bold = bold
        return run

    line("Министерство науки и высшего образования Российской Федерации", bold=True, after=6)
    line("Федеральное государственное бюджетное образовательное учреждение", bold=True)
    line("высшего образования", bold=True)
    line("«{{university}}»", bold=True, after=12)
    line("{{school}}", bold=True, spacing=1.5)
    line("{{department}}", bold=True, spacing=1.5)
    line("Курсовой проект", size=16, bold=True, before=63)
    line("по дисциплине: «{{discipline}}»", before=12, spacing=1.5)
    line("на тему № 11: «{{topic}}»", bold=True, before=12, spacing=1.5)

    right_block = {"alignment": WD_ALIGN_PARAGRAPH.LEFT, "left": 7.4, "spacing": 1.3}
    line("Выполнил(а):", before=50, **right_block)
    line("обучающая(ий)ся группы {{group}}", **right_block)
    line("очной формы обучения института ВШКМиС", **right_block)
    line("Курс: {{course}}", **right_block)
    line("направление подготовки {{program}}", **right_block)
    line("{{student}}", **right_block).underline = True
    line("ФИО обучающегося", alignment=center, left=7.4, size=11)
    line("Научный руководитель:", **right_block)
    line("{{supervisor_degree}}", **right_block).underline = True
    line("учёная степень, уч. звание", alignment=center, left=7.4, size=11)
    line("{{supervisor}}", **right_block).underline = True
    line("ФИО руководителя", alignment=center, left=7.4, size=11)

    line("Дата защиты: {{defense_date}}", alignment=WD_ALIGN_PARAGRAPH.LEFT, before=12, spacing=1.3)
    line("Оценка: {{grade}}", alignment=WD_ALIGN_PARAGRAPH.LEFT, spacing=1.3)
    line("Подпись руководителя: {{signature}}", alignment=WD_ALIGN_PARAGRAPH.LEFT, spacing=1.3)
    line("{{city}} – {{year}} г.", before=94)
    doc.save(TITLE_PAGE)


def add_field(paragraph, code, cached_text):
    paragraph.add_run()._r.append(element("fldChar", fldCharType="begin", dirty="true"))
    instruction = element("instrText")
    instruction.set(qn("xml:space"), "preserve")
    instruction.text = f" {code} "
    paragraph.add_run()._r.append(instruction)
    paragraph.add_run()._r.append(element("fldChar", fldCharType="separate"))
    paragraph.add_run(cached_text)
    paragraph.add_run()._r.append(element("fldChar", fldCharType="end"))


def section_properties(doc, base, *, numbered, landscape=False):
    properties = deepcopy(base)
    for tag in ("pgNumType", "titlePg", "headerReference", "footerReference"):
        for child in properties.findall(qn(f"w:{tag}")):
            if tag != "footerReference" or not numbered:
                properties.remove(child)
    section = Section(properties, doc.part)
    section.start_type = WD_SECTION_START.NEW_PAGE
    set_paper(section, landscape)
    return properties


def section_break(properties, marker=None):
    paragraph = element("p") if marker is None else marker
    paragraph.clear()
    props = paragraph.get_or_add_pPr()
    # No extra visible line before the section break.
    props.append(element("spacing", before=0, after=0, line=20, lineRule="exact"))
    props.append(deepcopy(properties))
    return paragraph


def prepend_title_and_contents(doc, unnumbered, metadata):
    title = Document(TITLE_PAGE)
    body = doc.element.body
    first = body[0]
    for item in title.element.body:
        if item.tag == qn("w:sectPr"):
            continue
        copy = deepcopy(item)
        for text in copy.iter(qn("w:t")):
            text.text = TOKEN.sub(lambda match: str(metadata[match[1]]), text.text or "")
        first.addprevious(copy)
    first.addprevious(section_break(unnumbered))
    heading = doc.add_paragraph("Содержание", style="TOC Heading")
    first.addprevious(heading._p)
    contents = doc.add_paragraph()
    add_field(contents, r'TOC \o "1-2" \h \z', "Обновите оглавление в Word клавишей F9.")
    first.addprevious(contents._p)
    first.addprevious(section_break(unnumbered))


def set_table_layout(table, available_width):
    table.autofit = False
    properties = table._tbl.tblPr
    width = properties.find(qn("w:tblW"))
    width.set(qn("w:type"), "dxa")
    width.set(qn("w:w"), str(available_width))
    for node in properties.findall(qn("w:tblInd")):
        properties.remove(node)
    grid = table._tbl.tblGrid.gridCol_lst
    base = [max(1, col.w.twips) for col in grid]
    minimum = min(650, available_width // len(grid))
    remaining = available_width - minimum * len(grid)
    widths = [minimum + remaining * weight // sum(base) for weight in base]
    widths[-1] += available_width - sum(widths)
    for column, width in zip(table.columns, widths):
        column.width = Pt(width / 20)
    for row_index, row in enumerate(table.rows):
        if row_index == 0:
            props = row._tr.get_or_add_trPr()
            header = props.find(qn("w:tblHeader"))
            if header is None:
                props.append(element("tblHeader", val=1))
            else:
                header.set(qn("w:val"), "1")
        for cell in row.cells:
            first = cell._tc.grid_offset
            width = sum(widths[first:first + cell.grid_span])
            cell.width = Pt(width / 20)
            for paragraph in cell.paragraphs:
                paragraph.style = "Table Text"


def fit_figure(paragraph, landscape):
    max_width = Mm(252 if landscape else 165)
    max_height = Mm(150 if landscape else 185)
    for shape in paragraph._p.xpath(".//wp:inline"):
        extent = shape.find(qn("wp:extent"))
        for picture_size in shape.xpath(".//pic:spPr/a:xfrm/a:ext"):
            x, y = int(extent.get("cx")), int(extent.get("cy"))
            scale = min(max_width / x, max_height / y, 1)
            for size in (extent, picture_size):
                size.set("cx", str(round(x * scale)))
                size.set("cy", str(round(y * scale)))


def finish_docx(source, output, metadata):
    doc = Document(source)
    footer = doc.sections[-1].footer.paragraphs[0]
    footer.style = "Footer"
    add_field(footer, "PAGE", "1")
    base = deepcopy(doc.element.body.sectPr)
    plain = section_properties(doc, base, numbered=False)
    portrait = section_properties(doc, base, numbered=True)
    landscape = section_properties(doc, base, numbered=True, landscape=True)
    prepend_title_and_contents(doc, plain, metadata)

    in_landscape = False
    previous_paragraph = None
    for block in list(doc.element.body):
        if block.tag == qn("w:p"):
            paragraph = Paragraph(block, doc)
            if paragraph.text == LANDSCAPE_START:
                section_break(portrait, block)
                in_landscape = True
            elif paragraph.text == LANDSCAPE_END:
                section_break(landscape, block)
                in_landscape = False
            elif paragraph.style.name == "Thesis Figure":
                fit_figure(paragraph, in_landscape)
            elif paragraph.style.name == "Heading 1" and APPENDIX_HEADING.match(paragraph.text):
                paragraph.paragraph_format.page_break_before = True
            previous_paragraph = paragraph
        elif block.tag == qn("w:tbl"):
            wide = (previous_paragraph is not None
                    and previous_paragraph.style.name == "Table Caption"
                    and WIDE_TABLE.match(previous_paragraph.text))
            if wide:
                previous_paragraph._p.addprevious(section_break(portrait))
                block.addnext(section_break(landscape))
            set_table_layout(Table(block, doc), Mm(252 if wide or in_landscape else 165).twips)
            previous_paragraph = None
    if in_landscape:
        raise ValueError("Разрыв после альбомного рисунка отсутствует.")
    doc.element.body.replace(doc.element.body.sectPr, portrait)
    settings = doc.settings.element
    update = settings.find(qn("w:updateFields"))
    if update is None:
        settings.append(element("updateFields", val="true"))
    else:
        update.set(qn("w:val"), "true")
    doc.save(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pandoc", default="pandoc")
    parser.add_argument("--final", action="store_true")
    parser.add_argument("--make-templates", action="store_true")
    args = parser.parse_args()

    if args.make_templates:
        make_reference(args.pandoc)
        make_title_page()
        return 0

    metadata_file = ROOT / "metadata.yaml"
    metadata = yaml.safe_load(metadata_file.read_text(encoding="utf-8"))
    with tempfile.TemporaryDirectory(prefix="moma-docx-") as directory:
        intermediate = Path(directory) / "pandoc.docx"
        command = [
            args.pandoc, "--defaults=pandoc.yaml", "--metadata-file=metadata.yaml",
            "--to=docx", "--reference-doc=reference.docx", "--syntax-highlighting=none",
            "--output", str(intermediate),
        ]
        if args.final:
            command.extend(["-M", "thesis-final=true"])
        result = subprocess.run(command, cwd=ROOT, capture_output=True, encoding="utf-8")
        if result.stderr:
            print(result.stderr, file=sys.stderr, end="")
        if result.returncode:
            return result.returncode

        # Publish only after processing has completed; keep a prior draft on failure.
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=OUTPUT.parent) as staged:
            draft = Path(staged) / OUTPUT.name
            finish_docx(intermediate, draft, metadata)
            draft.replace(OUTPUT)
    print(OUTPUT)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
