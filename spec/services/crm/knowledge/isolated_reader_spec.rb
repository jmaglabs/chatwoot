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

    describe 'pages with a picture and little text' do
      def pages(count, width: 560)
        Prawn::Document.new(skip_page_creation: true) do |pdf|
          count.times do |index|
            pdf.start_new_page
            pdf.image(StringIO.new(KnowledgeFileHelpers::PNG), width: width, height: width)
            yield(pdf, index)
          end
        end.render
      end

      it 'does not take the stamp of a scanning app for text' do
        footer = 'Digitalizado com o aplicativo CamScanner'
        check = 'documento conferido eletronicamente em www.exemplo.com.br/validar'
        numbered = pages(12) { |pdf, index| pdf.text("#{footer}\nPágina #{index + 1} de 12, #{check}, código #{index * 7}") }

        expect(read('a.pdf', pages(1) { |pdf| pdf.text(footer) })).to eq(error: 'scanned')
        expect(read('a.pdf', pages(5) { |pdf| pdf.text(footer) })).to eq(error: 'scanned')
        expect(read('a.pdf', numbered)).to eq(error: 'scanned')
      end

      it 'counts the stamped scans next to pages with text' do
        mixed = pdf_bytes("Garantia de 12 meses. #{'Vale para todos os produtos da loja. ' * 4}") do |pdf|
          3.times do
            pdf.start_new_page
            pdf.image(StringIO.new(KnowledgeFileHelpers::PNG), width: 560)
            pdf.text('Digitalizado com CamScanner')
          end
        end

        result = read('a.pdf', mixed)
        expect(result).to include(pages: 4, image_pages: 3)
        expect(result[:text]).to start_with('Garantia de 12 meses')
        expect(result[:text]).not_to include('CamScanner')
      end

      it 'keeps a short page with a logo, and a scan that has its text' do
        logo = pages(2, width: 80) { |pdf, index| pdf.text(['Frete grátis acima de R$ 200', 'Troca em 30 dias'][index]) }
        searchable = pages(2) { |pdf, index| pdf.text("Contrato número #{index}. #{'O prazo de entrega é de cinco dias úteis. ' * 10}") }

        expect(read('a.pdf', logo)).to include(text: "Frete grátis acima de R$ 200\n\nTroca em 30 dias", image_pages: 0)
        expect(read('a.pdf', searchable)).to include(image_pages: 0, text: include('Contrato número 0', 'Contrato número 1'))
      end

      it 'keeps the short lines of a catalog and tells that its pictures were not read' do
        catalog = pages(8) { |pdf, index| pdf.text("Loja Exemplo\nCamisa modelo #{'ABCDEFGH'[index]} algodão R$ 49,90") }

        result = read('a.pdf', catalog)
        expect(result).to include(pages: 8, image_pages: 8)
        expect(result[:text]).to include('Camisa modelo A algodão R$ 49,90', 'Camisa modelo H')
      end

      it 'keeps the prices of a catalog, alike on every page once the numbers are ignored' do
        names = ['Camisa polo azul', 'Calça jeans reta', 'Tênis de corrida', 'Boné bordado', 'Jaqueta corta vento', 'Meia esportiva']
        catalog = pages(6) { |pdf, index| pdf.text("#{names[index]}\nRef. #{1001 + index}\nR$ #{49 + (index * 10)},90") }
        numbers = pages(6) { |pdf, index| pdf.text("Produto #{index + 1} em até 3 vezes no cartão\nR$ #{49 + (index * 10)},90") }

        text = read('a.pdf', catalog)[:text]
        names.each_with_index do |name, index|
          expect(text).to include("#{name}\n", "Ref. #{1001 + index}", "R$ #{49 + (index * 10)},90")
        end
        expect(read('a.pdf', numbers)[:text].to_s).to include('Produto 6 em até', 'R$ 99,90')
      end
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

  describe 'Word with hidden text' do
    it 'leaves out only what someone hid' do
      run = ->(text, mark = '') { "<w:r><w:rPr>#{mark}</w:rPr><w:t>#{text}</w:t></w:r>" }
      body = '<w:p><w:pPr><w:rPr><w:vanish/></w:rPr></w:pPr>' \
             "#{run['Preço 10']}#{run[' custo 3', '<w:vanish/>']}#{run[' à vista', '<w:vanish w:val="false"/>']}</w:p>"

      expect(read('a.docx', docx_bytes(body))[:text]).to eq('Preço 10 à vista')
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

    it 'keeps every digit of codes and writes numbers and durations in full' do
      styles = '<numFmts><numFmt numFmtId="171" formatCode="[h]:mm"/></numFmts>' \
               '<cellXfs><xf numFmtId="0"/><xf numFmtId="171"/><xf numFmtId="46"/></cellXfs>'
      values = ['7891234567890123', '7.8912345678901201E15', '1.0E-7', '-2.5000000000000001E-5', '1234567.8', '49.9']
      rows = "<row>#{values.map { |value| "<c><v>#{value}</v></c>" }.join}<c s=\"1\"><v>1.25</v></c><c s=\"2\"><v>0.5</v></c></row>"

      expect(read('a.xlsx', xlsx_bytes([{ name: 'P', rows: rows }], styles: styles))[:text])
        .to eq("Aba: P\n7891234567890123 | 7891234567890120 | 0.0000001 | -0.000025 | 1234567.8 | 49.9 | 30:00 | 12:00")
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

    it 'finds the separator below a title, and the one Excel tells' do
      title = "Preços, prazos, trocas, garantia e entrega\n"
      rows = "Produto;Preço\nCamisa;49,90\nBoné;20,00\n"

      expect(read('a.csv', title + rows)[:text]).to end_with("Produto | Preço\nCamisa | 49,90\nBoné | 20,00")
      expect(read('a.csv', "sep=;\n#{rows}")[:text]).to eq("Produto | Preço\nCamisa | 49,90\nBoné | 20,00")
    end

    it 'refuses empty, binary and too long files' do
      expect(read('a.txt', " \n\t")).to eq(error: 'empty')
      expect(read('a.txt', "abc\0def")).to eq(error: 'wrong_type')
      expect(read('a.txt', 'palavra ' * 63_000)).to eq(error: 'too_long')
    end
  end

  it 'gives the child no secret and kills it when it takes too long' do
    allow(Process).to receive(:spawn).and_wrap_original do |original, env, *, **options|
      expect(env.keys).to all(be_in(Crm::Knowledge::LimitedProcess::ENV_KEYS + ['LANG']))
      expect(options).to include(unsetenv_others: true)
      original.call('sleep', '30', **options.except(:unsetenv_others))
    end
    stub_const("#{described_class}::MAX_SECONDS", 1)

    expect(read('a.txt', 'oi')).to eq(error: 'too_slow')
  end
end
