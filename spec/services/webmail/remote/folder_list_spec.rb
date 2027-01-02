require 'rails_helper'

RSpec.describe Webmail::Remote::FolderList, :webmail do
  let(:imap) { fake_mail_server }
  let(:inbox) { create(:channel_email, :microsoft_email).inbox }
  let(:list) { described_class.new(inbox) }

  def names(folder_list = described_class.new(inbox))
    folder_list.rows.map { |row| "#{'  ' * row[:level]}#{row[:name]}" }
  end

  def row(name)
    described_class.new(inbox).rows.find { |item| item[:name] == name }
  end

  it 'shows every folder, the special ones first and the children below their parent' do
    ['Zebra', 'Projetos/Ações', 'Projetos', '🚀 Lançamentos', 'Projetos/Ações/2026', 'Projetos 2'].each { |name| imap.add_folder(name) }
    imap.add_folder('Lixo Eletrônico', attributes: [:Junk])
    imap.add_folder('Itens Enviados', attributes: [:Sent])
    imap.add_folder('Arquivo Morto')
    imap.add_folder('INBOX')

    expect(names).to eq(['INBOX', 'Itens Enviados', 'Arquivo Morto', 'Lixo Eletrônico', '🚀 Lançamentos', 'Projetos', '  Ações', '    2026',
                         'Projetos 2', 'Zebra'])
    expect(list.rows.pluck(:role).first(5)).to eq(['inbox', 'sent', 'archive', 'junk', nil])
  end

  it 'uses the separator of the provider and does not open folders that only hold others' do
    imap.add_folder('[Gmail]', attributes: [:Noselect])
    imap.add_folder('[Gmail]/Spam', attributes: [:Junk])
    imap.add_folder('Clients.North', delimiter: '.')
    imap.add_folder('Clients', delimiter: '.')

    expect(names).to eq(['[Gmail]', '  Spam', 'Clients', '  North'])
    expect(row('[Gmail]')).to include(selectable: false)
    expect(remote_error_key { list.find!(row('[Gmail]')[:id]) }).to eq(:remote_folder_missing)
  end

  it 'shows a child whose parent is not in the list with its full name' do
    imap.add_folder('Clients/North')

    expect(names).to eq(['Clients/North'])
  end

  it 'counts the folders later, without opening them' do
    imap.add_folder('INBOX')
    imap.add_email('INBOX')
    imap.add_email('INBOX', flags: [:Seen])

    expect(row('INBOX')).to include(unread_count: nil, total_count: nil)
    expect(list).to be_counts_pending
    expect(imap.count(:status)).to eq(0)

    list.refresh_counts

    expect(row('INBOX')).to include(unread_count: 1, total_count: 2)
    expect(described_class.new(inbox)).not_to be_counts_pending
    expect(imap.commands.map(&:first).uniq).to contain_exactly(:authenticate, :list, :status, :logout, :disconnect)
  end

  it 'asks the provider again only after a while' do
    imap.add_folder('INBOX')
    2.times { described_class.new(inbox).refresh_counts }
    expect([imap.count(:list), imap.count(:status)]).to eq([1, 1])

    travel_to 3.minutes.from_now do
      expect(described_class.new(inbox)).to be_counts_pending
      described_class.new(inbox).refresh_counts
    end
    expect([imap.count(:list), imap.count(:status)]).to eq([1, 2])
  end

  it 'does not count at the same time as another request' do
    imap.add_folder('INBOX')
    Webmail::Remote::Cache.new(inbox).with_lock('COUNTS', 20) { list.refresh_counts }

    expect(imap.count(:status)).to eq(0)
  end

  it 'leaves for the next request what does not fit in the time' do
    imap.add_folder('INBOX')
    imap.add_folder('Projects')
    stub_const("#{described_class}::COUNTING_TIME", -1.second)

    list.refresh_counts

    expect(list).to be_counts_pending
  end

  it 'goes on when the provider refuses to count one folder' do
    imap.add_folder('Broken')
    imap.add_folder('Projects')
    imap.broken_folders << 'Broken'

    list.refresh_counts

    expect(row('Broken')).to include(unread_count: nil, total_count: nil)
    expect(row('Projects')).to include(total_count: 0)
    expect(described_class.new(inbox)).not_to be_counts_pending
  end

  it 'shows notes and the outbox only when they have something' do
    imap.add_folder('Anotações')
    imap.add_folder('Caixa de Saída')
    imap.add_email('Anotações')
    expect(names).to be_empty

    list.refresh_counts

    expect(names).to eq(['Anotações'])
  end

  it 'finds a folder created after the list was kept' do
    imap.add_folder('INBOX')
    list.rows
    imap.add_folder('New one')

    expect(described_class.new(inbox).find!(Digest::SHA256.hexdigest('New one').first(16)).full_name).to eq('New one')
  end

  it 'does not show the folders of the previous account after a reconnection' do
    imap.add_folder('INBOX')
    list.rows
    inbox.channel.update!(imap_login: 'other@example.com')
    imap.add_folder('Projects')

    expect(names(described_class.new(Inbox.find(inbox.id)))).to eq(%w[INBOX Projects])
  end
end
