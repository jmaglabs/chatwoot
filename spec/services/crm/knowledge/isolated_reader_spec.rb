# frozen_string_literal: true

require 'rails_helper'

# Reads made-up files through the real child process.
RSpec.describe Crm::Knowledge::IsolatedReader, :knowledge_files do
  def read(name, bytes)
    described_class.new(knowledge_file(name, bytes), File.extname(name).delete('.')).read
  end

  describe 'PDF' do
    it 'reads the text of every page' do
      result = read('a.pdf', pdf_bytes('Entrega em 5 dias', 'Troca em 30 dias'))

      expect(result).to include(pages: 2, image_pages: 0)
      expect(result[:text]).to eq("Entrega em 5 dias\n\nTroca em 30 dias")
    end

    it 'says when the file is only images' do
      expect(read('a.pdf', pdf_bytes(:image, :image))).to eq(error: 'scanned')
    end

    it 'counts the pages that are images next to pages with text' do
      expect(read('a.pdf', pdf_bytes('Garantia de 12 meses', :image))).to include(text: 'Garantia de 12 meses', pages: 2, image_pages: 1)
    end

    it 'says when the file has a password' do
      locked = pdf_bytes('Segredo') { |pdf| pdf.encrypt_document(user_password: 'abc', owner_password: 'def') }

      expect(read('a.pdf', locked)).to eq(error: 'password')
    end

    it 'reads a file that only forbids printing' do
      open_file = pdf_bytes('Aberto para leitura') { |pdf| pdf.encrypt_document(owner_password: 'def') }

      expect(read('a.pdf', open_file)[:text]).to eq('Aberto para leitura')
    end

    it 'refuses blank, broken and too long files' do
      expect(read('a.pdf', pdf_bytes(''))).to eq(error: 'empty')
      expect(read('a.pdf', "%PDF-1.7\nnothing here")).to eq(error: 'damaged')
      expect(read('a.pdf', pdf_bytes(*Array.new(301, 'x')))).to eq(error: 'too_many_pages')
    end

    it 'stops a page that unpacks to more memory than allowed' do
      expect(read('a.pdf', raw_pdf_bytes(Zlib.deflate('0 ' * 600_000_000, 9)))).to eq(error: 'too_heavy')
    end
  end

  describe 'Word' do
    it 'reads paragraphs, tables and notes' do
      cell = ->(text) { "<w:tc>#{docx_paragraph(text)}</w:tc>" }
      body = docx_paragraph('Política de trocas') + docx_paragraph('Até 30 &amp; sem custo') +
             "<w:tbl><w:tr>#{cell['Produto']}#{cell['Preço']}</w:tr><w:tr>#{cell['Camisa']}#{cell['49,90']}</w:tr></w:tbl>"
      notes = %(<w:footnotes xmlns:w="urn:w">#{docx_paragraph('Vale para o Brasil')}</w:footnotes>)

      expect(read('a.docx', docx_bytes(body, 'word/footnotes.xml': notes))[:text])
        .to eq("Política de trocas\n\nAté 30 & sem custo\n\nProduto | Preço\nCamisa | 49,90\n\nVale para o Brasil")
    end

    it 'does not read twice the copy of a text box for old versions' do
      body = "<w:p><mc:AlternateContent><mc:Choice>#{docx_paragraph('Aviso')}</mc:Choice>" \
             "<mc:Fallback>#{docx_paragraph('Aviso')}</mc:Fallback></mc:AlternateContent></w:p>"

      expect(read('a.docx', docx_bytes(body))[:text]).to eq('Aviso')
    end

    it 'refuses a DTD, so no entity is ever opened' do
      secret = knowledge_file('secret.txt', 'segredo do servidor')
      document = %(<!DOCTYPE x [<!ENTITY e SYSTEM "file://#{secret}">]><w:document xmlns:w="urn:w">#{docx_paragraph('&e;')}</w:document>)

      expect(read('a.docx', office_bytes('docx', 'word/document.xml' => document))).to eq(error: 'damaged')
    end

    it 'refuses a zip that unpacks to more than the limit' do
      bomb = docx_bytes(docx_paragraph('a' * 60.megabytes))

      expect(bomb.bytesize).to be < 1.megabyte
      expect(read('a.docx', bomb)).to eq(error: 'too_heavy')
    end

    it 'says when there is a password, no text or another content' do
      ole = Crm::Knowledge::OfficePackage::OLE_SIGNATURE

      expect(read('a.docx', ole + Crm::Knowledge::OfficePackage::ENCRYPTED_MARK)).to eq(error: 'password')
      expect(read('a.docx', "#{ole}old word file")).to eq(error: 'wrong_type')
      expect(read('a.docx', docx_bytes(''))).to eq(error: 'empty')
      expect(read('a.docx', zip_bytes('a.txt' => 'oi'))).to eq(error: 'wrong_type')
      expect(read('a.docx', xlsx_bytes([{ name: 'A', rows: '' }]))).to eq(error: 'wrong_type')
      expect(read('a.docx', "PK\x03\x04garbage")).to eq(error: 'damaged')
    end
  end

  describe 'Excel' do
    it 'reads text, numbers, dates and percentages of every visible sheet' do
      styles = '<numFmts><numFmt numFmtId="170" formatCode="dd/mm/yyyy"/></numFmts><cellStyleXfs><xf numFmtId="9"/></cellStyleXfs>' \
               '<cellXfs><xf numFmtId="0"/><xf numFmtId="170"/><xf numFmtId="10"/></cellXfs>'
      rows = '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="inlineStr"><is><t>Validade</t></is></c></row>' \
             '<row r="2" hidden="1"><c r="A2" t="str"><f>X()</f><v>Camisa</v></c>' \
             '<c r="B2"><v>0.30000000000000004</v></c><c r="C2" s="1"><v>46374</v></c></row>' \
             '<row r="3"><c r="A3" t="s"><v>2</v></c><c r="C3" s="2"><v>0.155</v></c></row>'
      file = xlsx_bytes([{ name: 'Preços', rows: rows }, { name: 'Custos', rows: rows, state: 'hidden' }],
                        strings: %w[Produto Preço Boné], styles: styles)

      expect(read('a.xlsx', file)[:text])
        .to eq("Aba: Preços\nProduto | Preço | Validade\nCamisa | 0.3 | 18/12/2026\nBoné |  | 15.5%")
    end

    it 'leaves out the columns someone hid' do
      rows = '<row><c r="A1"><v>1</v></c><c r="B1"><v>999</v></c><c r="C1"><v>3</v></c></row>'
      file = xlsx_bytes([{ name: 'P', rows: rows, cols: '<cols><col min="2" max="2" hidden="1"/></cols>' }])

      expect(read('a.xlsx', file)[:text]).to eq("Aba: P\n1 |  | 3")
    end

    it 'stops when a small file repeats one long text many times' do
      rows = "<row>#{'<c t="s"><v>0</v></c>' * 5_000}</row>" * 20
      expect(read('a.xlsx', xlsx_bytes([{ name: 'P', rows: rows }], strings: ['a' * 1.megabyte]))).to eq(error: 'too_long')
    end
  end

  describe 'text' do
    it 'reads UTF-8, old Windows files and UTF-16' do
      expect(read('a.txt', "\uFEFFPreço\r\nprazo")[:text]).to eq("Preço\nprazo")
      expect(read('a.md', 'Preço'.encode('Windows-1252'))[:text]).to eq('Preço')
      expect(read('a.txt', "\uFEFFPreço".encode('UTF-16LE'))[:text]).to eq('Preço')
    end

    it 'reads the rows of a CSV with any usual separator' do
      expect(read('a.csv', "Produto;Preço\nCamisa;\"49,90\"\n;;\nBoné;\n")[:text]).to eq("Produto | Preço\nCamisa | 49,90\nBoné")
      expect(read('a.csv', "a,b\n\"1,5\",2")[:text]).to eq("a | b\n1,5 | 2")
    end

    it 'refuses empty, binary and too long files' do
      expect(read('a.txt', " \n\t")).to eq(error: 'empty')
      expect(read('a.txt', "abc\0def")).to eq(error: 'wrong_type')
      expect(read('a.txt', 'palavra ' * 63_000)).to eq(error: 'too_long')
    end
  end

  it 'gives the child no secret and kills it when it takes too long' do
    allow(Process).to receive(:spawn).and_wrap_original do |original, env, *, **options|
      expect(env.keys).to all(be_in(described_class::ENV_KEYS + ['LANG']))
      expect(options).to include(unsetenv_others: true)
      original.call('sleep', '30', **options.except(:unsetenv_others))
    end
    stub_const("#{described_class}::MAX_SECONDS", 1)

    expect(read('a.txt', 'oi')).to eq(error: 'too_slow')
  end
end
