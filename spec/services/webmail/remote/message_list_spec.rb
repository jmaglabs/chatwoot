require 'rails_helper'

RSpec.describe Webmail::Remote::MessageList, :webmail do
  let(:imap) { fake_mail_server }
  let(:inbox) { create(:channel_email, :microsoft_email).inbox }
  let(:folder) { Webmail::Remote::FolderList.new(inbox).find!(Digest::SHA256.hexdigest('Projects').first(16)) }
  let(:start) { Time.zone.at(1_700_000_000) }

  before { imap.add_folder('Projects') }

  def subjects(**)
    described_class.new(inbox, folder, **).perform.rows.map { |row| row.as_json[:subject] }
  end

  it 'orders by the date the email arrived, not by its place in the folder' do
    imap.add_email('Projects', subject: 'middle', date: start + 2.days)
    imap.add_email('Projects', subject: 'newest', date: start + 3.days)
    imap.add_email('Projects', subject: 'moved here last, but old', date: start + 1.day)

    expect(subjects).to eq(['newest', 'middle', 'moved here last, but old'])
  end

  it 'splits the folder in pages and reads the dates only once' do
    30.times { |number| imap.add_email('Projects', subject: "email #{number}", date: start + number.hours) }

    first = described_class.new(inbox, folder).perform
    expect(first).to have_attributes(total: 30, approximate_order?: false)
    expect(first.rows.map { |row| row.as_json[:subject] }).to eq(29.downto(5).map { |number| "email #{number}" })
    expect(subjects(page: 2)).to eq(4.downto(0).map { |number| "email #{number}" })
    expect(subjects(page: 3)).to be_empty
    expect(imap.count(:fetch)).to eq(1)

    imap.add_email('Projects', subject: 'just arrived', date: start + 2.months)
    expect(subjects.first).to eq('just arrived')
  end

  it 'follows the order of the folder when it is too big, without leaving emails out' do
    stub_const("#{described_class}::MAX_ORDERED", 26)
    28.times { |number| imap.add_email('Projects', subject: "email #{number}") }

    expect(described_class.new(inbox, folder).perform).to have_attributes(total: 28, approximate_order?: true)
    expect(subjects.first).to eq('email 27')
    expect(subjects(page: 2)).to eq(['email 2', 'email 1', 'email 0'])
    expect(subjects(page: 3)).to be_empty
    expect(subjects(query: 'email 1').first).to eq('email 19')
  end

  it 'shows sender, subject, date, unread and attachments of each email' do
    id = imap.add_email('Projects', from: '=?UTF-8?Q?Jo=C3=A3o?= <joao@example.com>', subject: 'Orçamento 🚀', date: start)
    imap.add_email('Projects', date: start - 1.day, flags: [:Seen],
                               raw: "From: a@example.com\r\nContent-Type: multipart/mixed; boundary=x\r\n\r\n--x--\r\n")

    rows = described_class.new(inbox, folder).perform.rows.map(&:as_json)

    expect(rows.first).to eq(id: id, subject: 'Orçamento 🚀', from: { name: 'João', email: 'joao@example.com' },
                             to: [{ name: nil, email: 'support@example.com' }], date: start.to_i, unread: true, has_attachments: false)
    expect(rows.second).to include(unread: false, has_attachments: true, subject: '')
  end

  it 'survives broken headers' do
    imap.add_email('Projects', raw: "From: \xE9\xFF <<broken\r\nSubject: caf\xE9\r\n\r\nx".b)

    row = described_class.new(inbox, folder).perform.rows.first.as_json

    expect(row.to_json).to be_valid_encoding
    expect(row[:subject]).to start_with('caf')
  end

  it 'opens an empty folder' do
    expect(described_class.new(inbox, folder).perform).to have_attributes(total: 0, rows: [])
  end

  it 'says when the folder is gone' do
    folder
    imap.folders.clear

    expect(remote_error_key { described_class.new(inbox, folder).perform }).to eq(:remote_folder_missing)
  end

  it 'only reads' do
    imap.add_email('Projects')
    described_class.new(inbox, folder).perform

    reads = imap.commands.select { |command| command.first == :uid_fetch }.flat_map(&:last)
    expect(imap.count(:examine)).to eq(1)
    expect(reads.grep(/BODY/)).to all(start_with('BODY.PEEK['))
  end

  describe 'search' do
    before do
      imap.add_email('Projects', subject: 'Promoção de verão', date: start)
      imap.add_email('Projects', subject: 'Promo code', date: start + 1.day)
      imap.add_email('Projects', subject: 'Something else', from: 'promo@example.com', date: start - 1.day)
      imap.add_email('Projects', subject: 'Unrelated')
    end

    it 'finds by subject and sender, newest first' do
      expect(subjects(query: 'promo')).to eq(['Promo code', 'Promoção de verão', 'Something else'])
      expect(described_class.new(inbox, folder, query: 'promo').perform).to have_attributes(total: 3, searched_terms: nil)
    end

    it 'searches with accents when the provider accepts them' do
      imap.accepts_accents = true

      expect(subjects(query: 'promoção')).to eq(['Promoção de verão'])
    end

    it 'searches the parts without accents when the provider refuses, and tells so' do
      2.times do
        list = described_class.new(inbox, folder, query: 'promoção').perform
        expect(list.searched_terms).to eq(['promo'])
        expect(list.rows.map { |row| row.as_json[:subject] }).to include('Promoção de verão')
      end
      expect(imap.count(:uid_search)).to eq(2)
    end

    it 'refuses a search with nothing left to look for' do
      expect(remote_error_key { subjects(query: 'ção') }).to eq(:remote_search_accents)
    end

    it 'finds nothing without failing' do
      expect(described_class.new(inbox, folder, query: 'nowhere').perform).to have_attributes(total: 0, rows: [])
    end
  end
end
