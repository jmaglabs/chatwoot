# frozen_string_literal: true

require 'zip'
require 'prawn'

# Builds small made-up files for the knowledge base specs.
module KnowledgeFileHelpers
  REL = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
  MAIN = { 'docx' => 'word/document.xml', 'xlsx' => 'xl/workbook.xml' }.freeze
  # 1x1 PNG.
  PNG = Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')

  def knowledge_file(name, bytes)
    path = File.join(Dir.mktmpdir, name)
    File.binwrite(path, bytes)
    path
  end

  # Each page is a text, or :image for a scanned one.
  def pdf_bytes(*pages, **)
    Prawn::Document.new(skip_page_creation: true, **) do |pdf|
      pages.each do |page|
        pdf.start_new_page
        page == :image ? pdf.image(StringIO.new(PNG), width: 400) : pdf.text(page)
      end
      yield pdf if block_given?
    end.render
  end

  # A one-page PDF around a ready made content stream.
  def raw_pdf_bytes(stream, filter: '/FlateDecode') # rubocop:disable Metrics/AbcSize
    objects = ['<< /Type /Catalog /Pages 2 0 R >>', '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
               '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 800] /Resources << >> /Contents 4 0 R >>',
               "<< /Filter #{filter} /Length #{stream.bytesize} >>\nstream\n".b + stream + "\nendstream".b]
    pdf = +"%PDF-1.4\n".b
    offsets = objects.each_with_index.map do |object, index|
      pdf.bytesize.tap { pdf << "#{index + 1} 0 obj\n".b << object.b << "\nendobj\n".b }
    end
    xref = pdf.bytesize
    pdf << "xref\n0 5\n0000000000 65535 f \n" << offsets.map { |offset| format("%010d 00000 n \n", offset) }.join
    pdf << "trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n#{xref}\n%%EOF"
  end

  def zip_bytes(parts)
    Zip::OutputStream.write_buffer do |zip|
      parts.each do |name, content|
        zip.put_next_entry(name)
        zip.write(content)
      end
    end.string
  end

  def office_bytes(kind, parts)
    rels = %(<Relationships><Relationship Id="rId1" Type="#{REL}/officeDocument" Target="#{MAIN[kind]}"/></Relationships>)
    zip_bytes({ '[Content_Types].xml' => '<Types/>', '_rels/.rels' => rels }.merge(parts))
  end

  def docx_bytes(body, **parts)
    document = %(<?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="urn:w" xmlns:mc="urn:mc"><w:body>#{body}</w:body></w:document>)
    office_bytes('docx', { 'word/document.xml' => document }.merge(parts.transform_keys(&:to_s)))
  end

  def docx_paragraph(text)
    "<w:p><w:r><w:t>#{text}</w:t></w:r></w:p>"
  end

  # sheets: [{ name:, rows: xml, state:, cols: }]
  def xlsx_bytes(sheets, strings: [], styles: '', workbook: '')
    tags = sheets.each_with_index.map do |sheet, index|
      %(<sheet name="#{sheet[:name]}" sheetId="#{index}" state="#{sheet[:state] || 'visible'}" r:id="rId#{index}"/>)
    end
    rels = sheets.each_index.map { |index| %(<Relationship Id="rId#{index}" Type="#{REL}/worksheet" Target="worksheets/sheet#{index}.xml"/>) }
    rels << %(<Relationship Id="s1" Type="#{REL}/sharedStrings" Target="sharedStrings.xml"/>)
    rels << %(<Relationship Id="s2" Type="#{REL}/styles" Target="/xl/styles.xml"/>)
    parts = {
      'xl/workbook.xml' => %(<workbook xmlns:r="#{REL}">#{workbook}<sheets>#{tags.join}</sheets></workbook>),
      'xl/_rels/workbook.xml.rels' => "<Relationships>#{rels.join}</Relationships>",
      'xl/sharedStrings.xml' => "<sst>#{strings.map { |text| "<si><t>#{text}</t></si>" }.join}</sst>",
      'xl/styles.xml' => "<styleSheet>#{styles}</styleSheet>"
    }
    sheets.each_with_index do |sheet, index|
      parts["xl/worksheets/sheet#{index}.xml"] = "<worksheet>#{sheet[:cols]}<sheetData>#{sheet[:rows]}</sheetData></worksheet>"
    end
    office_bytes('xlsx', parts)
  end
end

RSpec.configure { |config| config.include KnowledgeFileHelpers, :knowledge_files }
