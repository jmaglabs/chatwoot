require 'rails_helper'

RSpec.describe Crm::Ai::ContactMemoryChanges do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:contact) { conversation.contact }

  def note(content, *traits, **)
    create(:crm_contact_memory, *traits, account: account, contact: contact, content: content, **)
  end

  def apply(*changes)
    described_class.new(conversation, changes).apply!
  end

  def notes
    CrmContactMemory.where(contact: contact).order(:id).pluck(:content)
  end

  it 'adds, changes and removes its own notes', :aggregate_failures do
    old = note('Quer trocar de plano.', :of_ai, kind: 'request')
    gone = note('Visita dia 10.', :of_ai)

    apply({ op: 'add', kind: 'preference', note: 'Prefere e-mail.' }, { op: 'update', id: old.id, note: 'Trocou de plano.' },
          { op: 'remove', id: gone.id })

    expect(notes).to eq(['Trocou de plano.', 'Prefere e-mail.'])
    expect(old.reload).to have_attributes(kind: 'request', source: 'ai', source_conversation: conversation)
  end

  it 'never touches a note of the team or of another contact', :aggregate_failures do
    team = note('Cliente VIP.')
    other = create(:crm_contact_memory, :of_ai, account: account, content: 'Outro.')

    [team, other].each { |item| apply({ op: 'remove', id: item.id }, { op: 'update', id: item.id, note: 'Trocada.' }) }

    expect([team.reload.content, other.reload.content]).to eq(['Cliente VIP.', 'Outro.'])
  end

  it 'does not repeat a note, of the AI or of the team', :aggregate_failures do
    note('Cliente VIP.')
    first = note('Prefere e-mail.', :of_ai)
    second = note('Gosta de e-mail.', :of_ai)

    apply({ op: 'add', kind: 'fact', note: 'cliente  vip.' }, { op: 'update', id: second.id, note: 'PREFERE e-mail.' })

    expect(notes).to eq(['Cliente VIP.', 'Prefere e-mail.'])
    expect(CrmContactMemory.exists?(first.id)).to be(true)
  end

  it 'makes room with the note it touched the longest ago, never with one of the team', :aggregate_failures do
    stub_const('CrmContactMemory::MAX_AI_PER_CONTACT', 2)
    note('Da equipe.', updated_at: 1.year.ago)
    note('Velha, mas mexida.', :of_ai, created_at: 1.year.ago, updated_at: 1.day.ago)
    note('Esquecida.', :of_ai, updated_at: 2.days.ago)

    apply({ op: 'add', kind: 'fact', note: 'Nova.' })

    expect(notes).to eq(['Da equipe.', 'Velha, mas mexida.', 'Nova.'])
  end

  it 'saves the others when one cannot be saved' do
    apply({ op: 'add', kind: 'fact', note: 'Primeira.' }, { op: 'add', kind: 'fact', note: 'a' * (CrmContactMemory::MAX_CONTENT + 1) },
          { op: 'add', kind: 'fact', note: 'Terceira.' })

    expect(notes).to eq(['Primeira.', 'Terceira.'])
  end
end
